import AppKit
import ApplicationServices
import Combine
import CoreGraphics

final class Driver: ObservableObject {
    @Published private(set) var devices: [ShuttleDevice] = []
    @Published private(set) var activity: [UInt64: DeviceActivity] = [:]
    @Published private(set) var settings: MappingSettings
    @Published private(set) var detectedApp: NSRunningApplication?
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var hidError: String?
    @Published private(set) var deviceErrors: [UInt64: DeviceOpenError] = [:]

    private let hid = ShuttleHID()
    private let output = ActionOutput()
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appActivationObserver: NSObjectProtocol?
    private var accessibilityRefreshTimer: Timer?
    private static let systemSettingsID = "com.apple.systempreferences"
    private var frontmostApp: NSRunningApplication? {
        didSet {
            if let frontmostApp, !SharedDriverSettings.owns(frontmostApp),
               frontmostApp.processIdentifier != detectedApp?.processIdentifier {
                detectedApp = frontmostApp
            }
        }
    }
    private struct ActiveControl: Hashable {
        let deviceID: UInt64
        let control: ShuttleControl
    }

    private struct HeldKey: Equatable {
        let keyCode: UInt16
        let modifiers: UInt64
        let targetPID: pid_t
    }

    private struct LockedMouse {
        let deviceID: UInt64
        let action: MouseAction
        let modifiers: CGEventFlags
    }

    private struct ProfileOverride {
        let targetPID: pid_t
        let profileID: String
    }

    private struct MacroRun {
        let token: UUID
        var pendingStep: DispatchWorkItem?
    }

    private struct ShuttleScrollRun {
        let timer: Timer
        let direction: ScrollDirection
        let modifiers: CGEventFlags
        let targetPID: pid_t
        var motion: ShuttleScrollMotion
    }

    private var repeats: [ActiveControl: Timer] = [:]
    private var shuttleScrolls: [UInt64: ShuttleScrollRun] = [:]
    private var heldKeys: [ActiveControl: HeldKey] = [:]
    private var heldModifiers: [ActiveControl: CGEventFlags] = [:]
    private var lockedMouseButtons: [Int64: LockedMouse] = [:]
    private var profileOverrides: [UInt64: ProfileOverride] = [:]
    private var macroRuns: [UInt64: MacroRun] = [:]
    private var nextMacroGroups: [UInt64: [String: Int]] = [:]
    private var jogResets: [UInt64: DispatchWorkItem] = [:]
    private var shuttleResets: [UInt64: DispatchWorkItem] = [:]
    init(defaults: UserDefaults = SharedDriverSettings.defaults) {
        settings = SharedDriverSettings.mappings(in: defaults)
    }

    func start() {
        let workspace = NSWorkspace.shared
        frontmostApp = workspace.frontmostApplication
        let activation = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let application = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let wasInSystemSettings = frontmostApp?.bundleIdentifier == Self.systemSettingsID
            if application?.processIdentifier != frontmostApp?.processIdentifier {
                profileOverrides.removeAll()
                cancelOutput()
            }
            frontmostApp = application
            if application?.bundleIdentifier == Self.systemSettingsID {
                watchForAccessibilityGrant()
            } else if wasInSystemSettings {
                refreshAccessibility()
            }
        }
        workspaceObservers.append(activation)
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            let observer = workspace.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.cancelOutput()
            }
            workspaceObservers.append(observer)
        }
        appActivationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refreshAccessibility()
            self?.cancelOutput()
        }

        hid.onConnect = { [weak self] device in
            guard let self, !devices.contains(device) else { return }
            devices.append(device)
            activity[device.id] = DeviceActivity()
            deviceErrors.removeValue(forKey: device.id)
        }
        hid.onDisconnect = { [weak self] device in
            guard let self else { return }
            devices.removeAll { $0.id == device.id }
            activity.removeValue(forKey: device.id)
            deviceErrors.removeValue(forKey: device.id)
            cancelOutput(for: device.id)
            profileOverrides.removeValue(forKey: device.id)
            nextMacroGroups.removeValue(forKey: device.id)
            jogResets.removeValue(forKey: device.id)?.cancel()
            shuttleResets.removeValue(forKey: device.id)?.cancel()
        }
        hid.onOpenError = { [weak self] device, result in
            let code = String(format: "0x%08X", UInt32(bitPattern: result))
            let message = String(localized: "Couldn’t open \(device.model.name) (\(code)).")
            self?.deviceErrors[device.id] = DeviceOpenError(model: device.model, message: message)
        }
        hid.onInput = { [weak self] device, input in self?.receive(input, from: device) }
        refreshAccessibility()
        if frontmostApp?.bundleIdentifier == Self.systemSettingsID { watchForAccessibilityGrant() }
        reconnect()
    }

    func reconnect() {
        hid.stop()
        cancelOutput()
        cancelActivityResets()
        devices.removeAll()
        activity.removeAll()
        deviceErrors.removeAll()
        let result = hid.start()
        let code = String(format: "0x%08X", UInt32(bitPattern: result))
        hidError = result == 0 ? nil : String(localized: "Couldn’t open USB HID devices (\(code)).")
    }

    func stop() {
        stopAccessibilityRefresh()
        cancelOutput()
        cancelActivityResets()
        hid.stop()
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers.removeAll()
        if let appActivationObserver { NotificationCenter.default.removeObserver(appActivationObserver) }
    }

    private func cancelActivityResets() {
        jogResets.values.forEach { $0.cancel() }
        jogResets.removeAll()
        shuttleResets.values.forEach { $0.cancel() }
        shuttleResets.removeAll()
    }

    @discardableResult
    func refreshAccessibility() -> Bool {
        let granted = CGPreflightPostEventAccess()
        if accessibilityGranted != granted { accessibilityGranted = granted }
        if granted { stopAccessibilityRefresh() }
        return granted
    }

    func requestAccessibilityAccess() {
        guard !refreshAccessibility() else { return }
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary) {
            // Request event posting separately if Accessibility is already granted.
            _ = CGRequestPostEventAccess()
        }
        watchForAccessibilityGrant()
    }

    func watchForAccessibilityGrant() {
        guard !refreshAccessibility() else { return }
        stopAccessibilityRefresh()
        let deadline = ProcessInfo.processInfo.systemUptime + 120
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            if !self.refreshAccessibility(), ProcessInfo.processInfo.systemUptime >= deadline {
                self.stopAccessibilityRefresh()
            }
        }
        timer.tolerance = 0.1
        accessibilityRefreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopAccessibilityRefresh() {
        accessibilityRefreshTimer?.invalidate()
        accessibilityRefreshTimer = nil
    }

    func replaceMappings(with settings: MappingSettings) {
        guard self.settings != settings else { return }
        cancelOutput()
        profileOverrides.removeAll()
        nextMacroGroups.removeAll()
        self.settings = settings
    }

    private func receive(_ input: ShuttleInput, from device: ShuttleDevice) {
        switch input {
        case .button(let number, let pressed):
            let control = ShuttleControl.button(number)
            if pressed {
                activity[device.id]?.buttons.insert(number)
                if let target = outputTarget() { performWhileHeld(control, from: device, target: target) }
            } else {
                activity[device.id]?.buttons.remove(number)
                endOutput(control, on: device)
            }
        case .jog(let delta):
            let direction = delta < 0 ? -1 : 1
            activity[device.id]?.jogDirection = direction
            jogResets.removeValue(forKey: device.id)?.cancel()
            let reset = DispatchWorkItem { [weak self] in
                self?.activity[device.id]?.jogDirection = 0
                self?.jogResets.removeValue(forKey: device.id)
            }
            jogResets[device.id] = reset
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: reset)
            perform(.jog(direction), from: device, count: abs(delta))
        case .shuttle(let position):
            guard let movement = recordShuttleMovement(to: position, deviceID: device.id) else { return }
            endOutput(.shuttle(movement.from), on: device)
            if position.signum() != movement.from.signum() { stopShuttleScroll(for: device.id) }
            guard let target = outputTarget() else {
                stopShuttleScroll(for: device.id)
                return
            }
            performTransitions(movement, device: device, target: target)
            let control = ShuttleControl.shuttle(position)
            if !updateShuttleScroll(control, device: device, target: target) {
                performWhileHeld(control, from: device, target: target)
            }
        }
    }

    private func recordShuttleMovement(to position: Int, deviceID: UInt64) -> ShuttleMovement? {
        guard var state = activity[deviceID], state.shuttlePosition != position else { return nil }
        let movement = ShuttleMovement(from: state.shuttlePosition, to: position)
        if state.shuttleMovement?.direction != movement.direction {
            state.shuttleTransitions.removeAll()
        }
        state.shuttlePosition = position
        state.shuttleMovement = movement
        state.shuttleTransitions.formUnion(movement.crossedControls)
        state.shuttleTransitions.insert(movement.control)
        activity[deviceID] = state

        shuttleResets.removeValue(forKey: deviceID)?.cancel()
        let reset = DispatchWorkItem { [weak self] in
            guard let self, var state = activity[deviceID] else { return }
            state.shuttleMovement = nil
            state.shuttleTransitions.removeAll()
            activity[deviceID] = state
            shuttleResets.removeValue(forKey: deviceID)
        }
        shuttleResets[deviceID] = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.24, execute: reset)
        return movement
    }

    private func performTransitions(_ movement: ShuttleMovement, device: ShuttleDevice, target: NSRunningApplication) {
        let bindings = activeBindings(for: device, target: target)
        if bindings[movement.control].isAssigned {
            perform(movement.control, from: device, target: target)
        } else if abs(movement.to - movement.from) > 1 {
            for control in movement.crossedControls {
                perform(control, from: device, target: target)
            }
        }
    }

    func activeProfileName(for device: ShuttleDevice, target: NSRunningApplication?) -> String {
        if let target, let profile = settings.profile(withID: activeProfileID(for: device, target: target)),
           profile.devices[device.model.rawValue] != nil {
            return profile.name
        }
        return MappingSettings.defaultProfileDisplayName
    }

    private func activeProfileID(for device: ShuttleDevice, target: NSRunningApplication) -> String? {
        if let override = profileOverrides[device.id], override.targetPID == target.processIdentifier {
            return override.profileID
        }
        return profiles(for: device, target: target).first?.id
    }

    private func profiles(for device: ShuttleDevice, target: NSRunningApplication) -> [AppProfile] {
        settings.profiles(for: target.bundleIdentifier).filter { $0.devices[device.model.rawValue] != nil }
    }

    private func activeBindings(for device: ShuttleDevice, target: NSRunningApplication) -> DeviceBindings {
        settings.bindings(for: device.model, profileID: activeProfileID(for: device, target: target))
    }

    private func outputTarget() -> NSRunningApplication? {
        guard !NSApp.isActive,
              let active = NSWorkspace.shared.frontmostApplication,
              !SharedDriverSettings.owns(active) else { return nil }
        return active
    }

    @discardableResult
    private func perform(
        _ control: ShuttleControl, from device: ShuttleDevice, count: Int = 1,
        target: NSRunningApplication? = nil
    ) -> BindingAction? {
        guard let current = outputTarget() else { return nil }
        if let target, target.processIdentifier != current.processIdentifier { return nil }
        let action = activeBindings(for: device, target: current)[control]
        guard action.isAssigned, canPerform(action) else { return nil }
        if control.supportsHold, action.holdsShortcut, let shortcut = action.shortcut {
            pressAndHold(shortcut, control: control, device: device, target: current)
            return nil
        }
        if control.supportsHold, action.kind == .modifier {
            holdModifiers(action, control: control, device: device)
            return nil
        }
        for _ in 0..<(action.canRepeat ? count : 1) { post(action, from: device, target: current) }
        return action
    }

    private func canPerform(_ action: BindingAction) -> Bool {
        switch action.kind {
        case .openApplication, .switchProfile, .macro: true
        case .system where action.systemAction?.adjustsOutputVolume == true: true
        case .system where action.systemAction == .energyMode: true
        default: refreshAccessibility()
        }
    }

    private func performWhileHeld(_ control: ShuttleControl, from device: ShuttleDevice, target: NSRunningApplication) {
        guard let action = perform(control, from: device, target: target),
              let interval = action.repeatInterval(for: control) else { return }
        let key = ActiveControl(deviceID: device.id, control: control)
        let milliseconds = max(interval, 8)
        let timer = Timer(timeInterval: Double(milliseconds) / 1000, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            guard self.outputTarget()?.processIdentifier == target.processIdentifier,
                  self.canPerform(action) else {
                self.repeats.removeValue(forKey: key)?.invalidate()
                return
            }
            self.post(action, from: device, target: target)
        }
        timer.tolerance = timer.timeInterval * 0.08
        repeats[key]?.invalidate()
        repeats[key] = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func updateShuttleScroll(_ control: ShuttleControl, device: ShuttleDevice, target: NSRunningApplication) -> Bool {
        let action = activeBindings(for: device, target: target)[control]
        guard let speed = action.shuttleScrollSpeed(for: control) else {
            stopShuttleScroll(for: device.id)
            return false
        }
        let targetPID = target.processIdentifier
        guard outputTarget()?.processIdentifier == targetPID, canPerform(action) else {
            stopShuttleScroll(for: device.id)
            return true
        }

        let modifiers = modifierFlags(in: action)
        if var run = shuttleScrolls[device.id], run.direction == action.scrollDirection,
           run.modifiers == modifiers, run.targetPID == targetPID {
            // Keep the current velocity and fractional pixels when the ring
            // moves to another zone with the same scrolling assignment.
            run.motion.targetSpeed = speed
            shuttleScrolls[device.id] = run
        } else {
            stopShuttleScroll(for: device.id)
            let timer = Timer(timeInterval: ShuttleScrollMotion.tickInterval, repeats: true) { [weak self] timer in
                guard let self else {
                    timer.invalidate()
                    return
                }
                self.advanceShuttleScroll(for: device.id, timer: timer)
            }
            timer.tolerance = ShuttleScrollMotion.tickInterval * 0.08
            shuttleScrolls[device.id] = ShuttleScrollRun(
                timer: timer, direction: action.scrollDirection, modifiers: modifiers, targetPID: targetPID,
                motion: ShuttleScrollMotion(targetSpeed: speed, now: ProcessInfo.processInfo.systemUptime)
            )
            RunLoop.main.add(timer, forMode: .common)
        }
        return true
    }

    private func advanceShuttleScroll(for deviceID: UInt64, timer: Timer) {
        guard var run = shuttleScrolls[deviceID], run.timer === timer else {
            timer.invalidate()
            return
        }
        guard outputTarget()?.processIdentifier == run.targetPID, refreshAccessibility() else {
            stopShuttleScroll(for: deviceID)
            return
        }
        let pixels = run.motion.advance(to: ProcessInfo.processInfo.systemUptime)
        shuttleScrolls[deviceID] = run
        output.scrollPixels(run.direction, pixels: pixels, flags: run.modifiers.union(activeModifierFlags))
    }

    private func stopShuttleScroll(for deviceID: UInt64) {
        shuttleScrolls.removeValue(forKey: deviceID)?.timer.invalidate()
    }

    private func endOutput(_ control: ShuttleControl, on device: ShuttleDevice) {
        let key = ActiveControl(deviceID: device.id, control: control)
        repeats.removeValue(forKey: key)?.invalidate()
        releaseHeldKey(for: key)
        releaseModifiers(for: [key])
    }

    private func cancelOutput(for deviceID: UInt64, cancelMacros: Bool = true) {
        stopShuttleScroll(for: deviceID)
        for key in repeats.keys.filter({ $0.deviceID == deviceID }) {
            repeats.removeValue(forKey: key)?.invalidate()
        }
        for key in heldKeys.keys.filter({ $0.deviceID == deviceID }) {
            releaseHeldKey(for: key)
        }
        for button in lockedMouseButtons.filter({ $0.value.deviceID == deviceID }).keys {
            releaseMouseButton(button)
        }
        releaseModifiers(for: heldModifiers.keys.filter { $0.deviceID == deviceID })
        if cancelMacros { stopMacro(on: deviceID) }
    }

    private func cancelOutput() {
        shuttleScrolls.values.forEach { $0.timer.invalidate() }
        shuttleScrolls.removeAll()
        repeats.values.forEach { $0.invalidate() }
        repeats.removeAll()
        for key in Array(heldKeys.keys) { releaseHeldKey(for: key) }
        for button in Array(lockedMouseButtons.keys) { releaseMouseButton(button) }
        releaseModifiers(for: Array(heldModifiers.keys))
        for device in Array(macroRuns.keys) { stopMacro(on: device) }
    }

    private func pressAndHold(_ shortcut: Shortcut, control: ShuttleControl,
                              device: ShuttleDevice, target: NSRunningApplication) {
        let key = ActiveControl(deviceID: device.id, control: control)
        guard heldKeys[key] == nil else { return }
        let held = HeldKey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers, targetPID: target.processIdentifier)
        if !heldKeys.values.contains(held) {
            let alreadyHeld = isHeld(held.keyCode, targetPID: held.targetPID)
            output.key(held.keyCode, pressed: true, flags: CGEventFlags(rawValue: held.modifiers).union(activeModifierFlags),
                       autorepeat: alreadyHeld)
        }
        heldKeys[key] = held
    }

    private func releaseHeldKey(for key: ActiveControl) {
        guard let held = heldKeys.removeValue(forKey: key), !isHeld(held.keyCode, targetPID: held.targetPID) else { return }
        let target = NSWorkspace.shared.frontmostApplication?.processIdentifier == held.targetPID ? nil : held.targetPID
        output.key(held.keyCode, pressed: false,
                   flags: CGEventFlags(rawValue: held.modifiers).union(activeModifierFlags), targetPID: target)
    }

    private func isHeld(_ keyCode: UInt16, targetPID: pid_t) -> Bool {
        heldKeys.values.contains { $0.keyCode == keyCode && $0.targetPID == targetPID }
    }

    private var activeModifierFlags: CGEventFlags {
        heldModifiers.values.reduce(into: []) { $0.formUnion($1) }
    }

    private func modifierFlags(in action: BindingAction) -> CGEventFlags {
        CGEventFlags(rawValue: action.modifierFlags ?? 0).intersection(ActionOutput.supportedModifiers)
    }

    private func holdModifiers(_ action: BindingAction, control: ShuttleControl, device: ShuttleDevice) {
        let key = ActiveControl(deviceID: device.id, control: control)
        let flags = modifierFlags(in: action)
        guard !flags.isEmpty else { return }
        let previous = activeModifierFlags
        heldModifiers[key] = flags
        output.modifierChanges(from: previous, to: activeModifierFlags)
    }

    private func releaseModifiers(for keys: [ActiveControl]) {
        guard !keys.isEmpty else { return }
        let previous = activeModifierFlags
        for key in keys { heldModifiers.removeValue(forKey: key) }
        output.modifierChanges(from: previous, to: activeModifierFlags)
    }

    private func click(_ action: MouseAction, modifiers: CGEventFlags, device: ShuttleDevice) {
        let button = action.buttonNumber
        if action.locksButton {
            if lockedMouseButtons[button] != nil {
                releaseMouseButton(button)
            } else {
                output.mouse(action, pressed: true, flags: modifiers.union(activeModifierFlags))
                lockedMouseButtons[button] = LockedMouse(deviceID: device.id, action: action, modifiers: modifiers)
            }
        } else if lockedMouseButtons[button] == nil {
            output.mouse(action, flags: modifiers.union(activeModifierFlags))
        }
    }

    private func releaseMouseButton(_ button: Int64) {
        guard let locked = lockedMouseButtons.removeValue(forKey: button) else { return }
        output.mouse(locked.action, pressed: false, flags: locked.modifiers.union(activeModifierFlags))
    }

    private func switchProfile(_ action: BindingAction, device: ShuttleDevice, target: NSRunningApplication) {
        let profileID: String
        if let requested = action.profileTarget {
            if requested.isEmpty {
                if profileOverrides.removeValue(forKey: device.id) != nil {
                    cancelOutput(for: device.id, cancelMacros: false)
                }
                return
            }
            guard let profile = settings.profiles.first(where: { $0.id == requested }) else { return }
            profileID = profile.id
        } else {
            let candidates = profiles(for: device, target: target)
            guard !candidates.isEmpty else { return }
            let direction = (action.profileSwitchDirection ?? 1) < 0 ? -1 : 1
            let current = activeProfileID(for: device, target: target)
            let index = candidates.firstIndex { $0.id == current }
            let next = index.map { ($0 + direction + candidates.count) % candidates.count }
                ?? (direction > 0 ? 0 : candidates.count - 1)
            profileID = candidates[next].id
        }
        guard activeProfileID(for: device, target: target) != profileID else { return }
        cancelOutput(for: device.id, cancelMacros: false)
        profileOverrides[device.id] = ProfileOverride(targetPID: target.processIdentifier, profileID: profileID)
    }

    private func startMacro(_ id: String, device: ShuttleDevice, target: NSRunningApplication) {
        guard let macro = settings.macros?.first(where: { $0.id == id }), !macro.groups.isEmpty else { return }
        let index = (nextMacroGroups[device.id]?[id] ?? 0) % macro.groups.count
        let steps = macro.groups[index]
        guard steps.allSatisfy({ step in
            !step.action.isAssigned || (step.action.kind != .macro && canPerform(step.action))
        }) else { return }
        nextMacroGroups[device.id, default: [:]][id] = (index + 1) % macro.groups.count
        stopMacro(on: device.id)
        let token = UUID()
        macroRuns[device.id] = MacroRun(token: token)
        scheduleMacroStep(steps, index: 0, iteration: 0, device: device,
                          targetPID: target.processIdentifier, token: token)
    }

    private func scheduleMacroStep(_ steps: [MacroStep], index: Int, iteration: Int,
                                   device: ShuttleDevice, targetPID: pid_t, token: UUID) {
        guard index < steps.count else {
            stopMacro(on: device.id)
            return
        }
        let step = steps[index]
        let actions = step.action.canRepeat ? max(step.action.legacyRepeatCount ?? 1, 1) : 1
        let delay = iteration == 0 ? step.delayMilliseconds ?? 0 : (step.action.legacyRepeatDelay ?? 0) / actions
        let boundedDelay = min(max(delay, 0), Int(Int32.max))
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.macroRuns[device.id]?.token == token else { return }
            guard let target = self.outputTarget(), target.processIdentifier == targetPID else {
                self.stopMacro(on: device.id)
                return
            }
            if step.action.isAssigned {
                guard self.canPerform(step.action) else {
                    self.stopMacro(on: device.id)
                    return
                }
                self.post(step.action, from: device, target: target, inMacro: true)
            }
            if iteration + 1 < actions {
                self.scheduleMacroStep(steps, index: index, iteration: iteration + 1, device: device,
                                       targetPID: targetPID, token: token)
            } else {
                self.scheduleMacroStep(steps, index: index + 1, iteration: 0, device: device,
                                       targetPID: targetPID, token: token)
            }
        }
        macroRuns[device.id]?.pendingStep = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(boundedDelay), execute: work)
    }

    private func stopMacro(on deviceID: UInt64) {
        macroRuns.removeValue(forKey: deviceID)?.pendingStep?.cancel()
    }

    private func post(_ action: BindingAction, from device: ShuttleDevice, target: NSRunningApplication,
                      inMacro: Bool = false) {
        switch action.kind {
        case .none:
            break
        case .shortcut:
            guard let shortcut = action.shortcut else { return }
            let flags = CGEventFlags(rawValue: shortcut.modifiers).union(activeModifierFlags)
            let held = isHeld(shortcut.keyCode, targetPID: target.processIdentifier)
            let pid = inMacro ? target.processIdentifier : nil
            output.key(shortcut.keyCode, pressed: true, flags: flags, targetPID: pid, autorepeat: held)
            if !held { output.key(shortcut.keyCode, pressed: false, flags: flags, targetPID: pid) }
        case .scroll:
            output.scroll(action.scrollDirection, lines: action.scrollLines,
                          flags: modifierFlags(in: action).union(activeModifierFlags))
        case .openApplication:
            if let url = action.applicationURL { output.openApplication(url) }
        case .mouse:
            if let mouse = action.mouseAction { click(mouse, modifiers: modifierFlags(in: action), device: device) }
        case .system:
            if let system = action.systemAction { output.system(system) }
        case .typeText:
            if let text = action.text { output.typeText(text, targetPID: target.processIdentifier) }
        case .modifier:
            let previous = activeModifierFlags
            let next = previous.union(modifierFlags(in: action))
            output.modifierChanges(from: previous, to: next)
            output.modifierChanges(from: next, to: previous)
        case .switchProfile:
            switchProfile(action, device: device, target: target)
        case .macro:
            if let id = action.macroID { startMacro(id, device: device, target: target) }
        }
    }
}
