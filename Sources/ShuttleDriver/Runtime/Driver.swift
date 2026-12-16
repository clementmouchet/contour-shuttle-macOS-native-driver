import AppKit
import ApplicationServices
import Combine
import CoreGraphics

final class Driver: ObservableObject {
    @Published private(set) var devices: [ShuttleDevice] = []
    private(set) var activity: [UInt64: DeviceActivity] = [:]
    private let updates = DriverStatusPublisher()
    private var mappings: RuntimeMappings
    private var settings: MappingSettings { mappings.settings }
    private(set) var detectedApp: NSRunningApplication?
    private(set) var accessibilityGranted = false
    private(set) var hidError: String?
    private(set) var deviceErrors: [UInt64: DeviceOpenError] = [:]
    private(set) var recordedCombination: RecordedShuttleCombination?

    private let hid = ShuttleHID()
    private let output = ActionOutput()
    private lazy var profileSwitchOverlay = MainActor.assumeIsolated { ProfileSwitchOverlay() }
    private var showsProfileSwitchOverlay: Bool
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appActivationObserver: NSObjectProtocol?
    private var accessibilityRefreshTimer: Timer?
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

    private enum ProfileOverride: Equatable {
        case manual(profileID: String)
        case application(profileID: String, targetPID: pid_t)

        var profileID: String {
            switch self {
            case .manual(let id), .application(let id, _): id
            }
        }

        func applies(to targetPID: pid_t?) -> Bool {
            switch self {
            case .manual: true
            case .application(_, let pid): pid == targetPID
            }
        }
    }

    private struct ShuttleScrollRun {
        let timer: Timer
        let direction: ScrollDirection
        let modifiers: CGEventFlags
        let targetPID: pid_t
        var motion: ShuttleScrollMotion
    }

    private struct CombinationSession {
        let id = UUID()
        let targetPID: pid_t
        let profileID: String?
        let actions: [ShuttleCombination: BindingAction]
        let triggers: Set<ShuttleCombination>
        var recognizer = ShuttleCombinationRecognizer()
        var timer: Timer?
        var deadline: ContinuousClock.Instant?
    }

    private var repeats: [ActiveControl: Timer] = [:]
    private var shuttleScrolls: [UInt64: ShuttleScrollRun] = [:]
    private var heldKeys: [ActiveControl: HeldKey] = [:] { didSet { monitorHeldOutput() } }
    private var heldModifiers: [ActiveControl: CGEventFlags] = [:] { didSet { monitorHeldOutput() } }
    private var lockedMouseButtons: [Int64: LockedMouse] = [:] { didSet { monitorHeldOutput() } }
    private var profileOverrides: [UInt64: ProfileOverride] = [:]
    private let macroRunner = ShuttleMacroRunner()
    private enum Pulse: Hashable {
        case jog(UInt64), transition(UInt64)
    }
    private var pulses = ActivityPulses<Pulse>()
    private var combinationSessions: [UInt64: CombinationSession] = [:]
    private var combinationCaptureRequest: (token: UUID, model: ShuttleModel)?
    private var combinationCaptures: [UInt64: ShuttleCombinationCapture] = [:]
    init(defaults: UserDefaults = SharedDriverSettings.defaults) {
        mappings = RuntimeMappings(SharedDriverSettings.mappings(in: defaults))
        showsProfileSwitchOverlay = defaults.bool(forKey: SharedDriverSettings.profileSwitchOverlayKey)
    }

    func start() {
        let workspace = NSWorkspace.shared
        frontmostApp = workspace.frontmostApplication
        let activation = workspace.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self else { return }
            MainActor.assumeIsolated { self.profileSwitchOverlay.hide() }
            let application = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if application?.processIdentifier != frontmostApp?.processIdentifier {
                // The status menu can briefly activate the driver. Keep the choice for the app it targets.
                if application?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    profileOverrides = profileOverrides.filter { $0.value.applies(to: application?.processIdentifier) }
                }
                cancelOutput()
            }
            frontmostApp = application
            refreshAccessibility()
            updates.changed()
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
            refreshAccessibility()
            devices.append(device)
            updates.changed()
            activity[device.id] = DeviceActivity()
            deviceErrors.removeValue(forKey: device.id)
        }
        hid.onDisconnect = { [weak self] device in
            guard let self else { return }
            devices.removeAll { $0.id == device.id }
            activity.removeValue(forKey: device.id)
            deviceErrors.removeValue(forKey: device.id)
            cancelOutput(for: device.id)
            combinationCaptures.removeValue(forKey: device.id)
            profileOverrides.removeValue(forKey: device.id)
            macroRunner.resetGroups(on: device.id)
            pulses.cancel(.jog(device.id))
            pulses.cancel(.transition(device.id))
            updates.changed()
        }
        hid.onOpenError = { [weak self] device, result in
            let code = String(format: "0x%08X", UInt32(bitPattern: result))
            let message = String(localized: "Couldn’t open \(device.model.name) (\(code)).")
            self?.deviceErrors[device.id] = DeviceOpenError(model: device.model, message: message)
            self?.updates.changed()
        }
        hid.onReport = { [weak self] device, report in self?.receive(report, from: device) }
        refreshAccessibility()
        reconnect()
    }

    func reconnect() {
        hid.stop()
        cancelOutput()
        pulses = ActivityPulses()
        updates.changed()
        devices.removeAll()
        activity.removeAll()
        deviceErrors.removeAll()
        let result = hid.start()
        let code = String(format: "0x%08X", UInt32(bitPattern: result))
        hidError = result == 0 ? nil : String(localized: "Couldn’t open USB HID devices (\(code)).")
    }

    func setProfileSwitchOverlay(_ enabled: Bool) {
        showsProfileSwitchOverlay = enabled
        if !enabled { MainActor.assumeIsolated { profileSwitchOverlay.hide() } }
    }

    func setCombinationCapture(_ token: UUID?, model: ShuttleModel?) {
        if let token, let model {
            guard combinationCaptureRequest?.token != token || combinationCaptureRequest?.model != model else { return }
            combinationCaptureRequest = (token, model)
        } else {
            combinationCaptureRequest = nil
        }
        recordedCombination = nil
        combinationCaptures.removeAll()
    }

    func stop() {
        MainActor.assumeIsolated { profileSwitchOverlay.hide() }
        accessibilityRefreshTimer?.invalidate()
        accessibilityRefreshTimer = nil
        cancelOutput()
        pulses = ActivityPulses()
        hid.stop()
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers.removeAll()
        if let appActivationObserver { NotificationCenter.default.removeObserver(appActivationObserver) }
    }

    func prepareSnapshot() -> TimeInterval {
        let now = ProcessInfo.processInfo.systemUptime
        updates.acknowledge(now: now) { refreshAccessibility() }
        expireHighlights(at: now)
        return pulses.nextCheck(at: now)
    }

    private func expireHighlights(at now: TimeInterval) {
        for pulse in pulses.expire(at: now) {
            switch pulse {
            case .jog(let id):
                activity[id]?.jogDirection = 0
            case .transition(let id):
                activity[id]?.shuttleMovement = nil
                activity[id]?.shuttleTransitions.removeAll()
            }
        }
    }

    private var hasHeldOutput: Bool {
        !heldKeys.isEmpty || !heldModifiers.isEmpty || !lockedMouseButtons.isEmpty
    }

    // Repeating actions check permission at dispatch, but held keys and locked
    // mouse buttons can remain down without any new input from the device.
    private func monitorHeldOutput() {
        guard hasHeldOutput else {
            accessibilityRefreshTimer?.invalidate()
            accessibilityRefreshTimer = nil
            return
        }
        guard accessibilityRefreshTimer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.refreshAccessibility()
        }
        timer.tolerance = 0.25
        accessibilityRefreshTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @discardableResult
    func refreshAccessibility() -> Bool {
        let granted = AXIsProcessTrusted()
        if !granted, hasHeldOutput { cancelOutput() }
        if accessibilityGranted != granted {
            accessibilityGranted = granted
            updates.changed()
        }
        return granted
    }

    func requestAccessibilityAccess() {
        guard !refreshAccessibility() else { return }
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([promptKey: true] as CFDictionary),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        refreshAccessibility()
    }

    func replaceMappings(with settings: MappingSettings) {
        guard self.settings != settings else { return }
        cancelOutput()
        macroRunner.resetGroups()
        mappings = RuntimeMappings(settings)
        var retainedOverrides: [UInt64: ProfileOverride] = [:]
        for device in devices {
            if case .manual(let id) = profileOverrides[device.id],
               let profile = manualProfile(withID: id, for: device) {
                retainedOverrides[device.id] = .manual(profileID: profile.id)
            }
        }
        profileOverrides = retainedOverrides
        updates.changed()
    }

    private func receive(_ report: ShuttleInputReport, from device: ShuttleDevice) {
        // The decoder already advanced its baseline. Pending chords have an
        // independent deadline and do not need duplicate idle USB reports.
        guard !report.inputs.isEmpty || activity[device.id]?.buttons != report.buttons else { return }
        updates.changed()
        let ringPosition = activity[device.id]?.shuttlePosition ?? 0
        recordCombination(from: report, device: device, ringPosition: ringPosition)
        guard let target = outputTarget() else {
            for input in report.inputs { receive(input, from: device) }
            return
        }

        var session = combinationSession(for: device, target: target)
        guard !session.triggers.isEmpty else {
            combinationSessions[device.id] = session
            for input in report.inputs { receive(input, from: device) }
            return
        }

        if activity[device.id]?.buttons != report.buttons { activity[device.id]?.buttons = report.buttons }
        for input in report.inputs {
            switch input {
            case .jog(let delta): recordJog(delta, on: device)
            case .shuttle(let position): _ = recordShuttleMovement(to: position, deviceID: device.id)
            case .button: break
            }
        }

        let outputs = session.recognizer.receive(report, ringPosition: ringPosition, configured: session.triggers,
                                                 at: ContinuousClock().now)
        combinationSessions[device.id] = session
        perform(outputs, from: device, target: target, session: session)
        scheduleCombinationDeadline(for: device, target: target)
    }

    private func recordCombination(from report: ShuttleInputReport, device: ShuttleDevice, ringPosition: Int) {
        guard let request = combinationCaptureRequest, device.model == request.model, recordedCombination == nil,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == SharedDriverSettings.appIdentifier else { return }
        var capture = combinationCaptures[device.id] ?? ShuttleCombinationCapture()
        capture.receive(report, ringPosition: ringPosition)
        if let combination = capture.combination {
            recordedCombination = RecordedShuttleCombination(token: request.token, combination: combination, model: device.model)
            combinationCaptures.removeAll()
        } else {
            combinationCaptures[device.id] = capture
        }
    }

    private func combinationSession(for device: ShuttleDevice, target: NSRunningApplication) -> CombinationSession {
        let resolved = activeMappings(for: device, target: target)
        let profile = resolved.profileID
        let pid = target.processIdentifier
        if let session = combinationSessions[device.id], session.profileID == profile, session.targetPID == pid {
            return session
        }
        cancelCombinationSession(for: device.id)
        let actions = resolved.combinations
        return CombinationSession(targetPID: pid, profileID: profile, actions: actions, triggers: Set(actions.keys))
    }

    private func currentCombinationContext(_ session: CombinationSession, device: ShuttleDevice) -> Bool {
        combinationSessions[device.id]?.id == session.id && outputTarget()?.processIdentifier == session.targetPID
    }

    private func perform(_ outputs: [ShuttleCombinationRecognizer.Output], from device: ShuttleDevice,
                         target: NSRunningApplication, session: CombinationSession) {
        for output in outputs {
            guard currentCombinationContext(session, device: device) else { return }
            switch output {
            case .button(let number, let pressed):
                if pressed { performWhileHeld(.button(number), from: device, target: target) }
                else { endOutput(.button(number), on: device) }
            case .tap(let number):
                let control = ShuttleControl.button(number)
                perform(control, from: device, target: target)
                endOutput(control, on: device)
            case .combination(let match):
                if let action = session.actions[match], canPerform(action) { post(action, from: device, target: target) }
            case .jog(let delta, let match):
                perform(.jog(delta.signum()), from: device, count: abs(delta), target: target,
                        action: match.flatMap { session.actions[$0] })
            case .ring(let position, let movement, let transitions, let zone):
                performCombinationRing(position, movement: movement, transitions: transitions, zone: zone,
                                       device: device, target: target, session: session)
            }
        }
    }

    private func performCombinationRing(_ position: Int, movement: ShuttleMovement?, transitions: [ShuttleCombination],
                                        zone: ShuttleCombination?, device: ShuttleDevice, target: NSRunningApplication,
                                        session: CombinationSession) {
        let control = ShuttleControl.shuttle(position)
        if let movement {
            endShuttleMovement(movement, on: device)
            if transitions.isEmpty {
                performTransitions(movement, device: device, target: target)
            } else {
                for match in transitions {
                    guard currentCombinationContext(session, device: device) else { return }
                    if let wheel = match.wheel, let action = session.actions[match] {
                        perform(wheel, from: device, target: target, action: action)
                    }
                }
            }
        } else {
            endOutput(control, on: device)
        }

        guard currentCombinationContext(session, device: device) else { return }
        let combined = zone.flatMap { session.actions[$0] }
        let action = combined ?? activeBindings(for: device, target: target)[control]
        if movement == nil, combined == nil, !action.holdsShortcut, action.kind != .modifier,
           action.repeatInterval(for: control) == nil, action.shuttleScrollSpeed(for: control) == nil {
            stopShuttleScroll(for: device.id)
            return
        }
        if !updateShuttleScroll(control, device: device, target: target, action: action) {
            performWhileHeld(control, from: device, target: target, action: action)
        }
    }

    private func scheduleCombinationDeadline(for device: ShuttleDevice, target: NSRunningApplication) {
        guard var session = combinationSessions[device.id] else { return }
        let deadline = session.recognizer.nextDeadline
        guard session.deadline != deadline else { return }
        session.timer?.invalidate()
        session.timer = nil
        session.deadline = deadline
        if let deadline {
            let remaining = ContinuousClock().now.duration(to: deadline).components
            let delay = max(0.001, Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18)
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] timer in
                guard let self, var current = combinationSessions[device.id], current.timer === timer else { return }
                current.timer = nil
                current.deadline = nil
                guard currentCombinationContext(current, device: device) else {
                    cancelCombinationSession(for: device.id)
                    return
                }
                let outputs = current.recognizer.advance(to: ContinuousClock().now)
                combinationSessions[device.id] = current
                perform(outputs, from: device, target: target, session: current)
                scheduleCombinationDeadline(for: device, target: target)
            }
            RunLoop.main.add(timer, forMode: .common)
            session.timer = timer
        }
        combinationSessions[device.id] = session
    }

    private func cancelCombinationSession(for deviceID: UInt64) {
        combinationSessions.removeValue(forKey: deviceID)?.timer?.invalidate()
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
            recordJog(delta, on: device)
            perform(.jog(delta.signum()), from: device, count: abs(delta))
        case .shuttle(let position):
            guard let movement = recordShuttleMovement(to: position, deviceID: device.id) else { return }
            endShuttleMovement(movement, on: device)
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

    private func recordJog(_ delta: Int, on device: ShuttleDevice) {
        activity[device.id]?.jogDirection = delta.signum()
        pulses.flash(.jog(device.id), for: 0.16)
    }

    private func endShuttleMovement(_ movement: ShuttleMovement, on device: ShuttleDevice) {
        endOutput(.shuttle(movement.from), on: device)
        if movement.to.signum() != movement.from.signum() { stopShuttleScroll(for: device.id) }
    }

    private func recordShuttleMovement(to position: Int, deviceID: UInt64) -> ShuttleMovement? {
        let now = ProcessInfo.processInfo.systemUptime
        expireHighlights(at: now)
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

        pulses.flash(.transition(deviceID), now: now)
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

    var activeProfileIDsByDevice: [UInt64: String] {
        guard !devices.isEmpty else { return [:] }
        let target = profileMenuTarget
        return devices.reduce(into: [:]) { profiles, device in
            profiles[device.id] = activeMappings(for: device, target: target).profile?.id
        }
    }

    func activeProfileName(for device: ShuttleDevice, target: NSRunningApplication?) -> String {
        activeMappings(for: device, target: target).profile?.name ?? MappingSettings.defaultProfileDisplayName
    }

    private func activeMappings(for device: ShuttleDevice, target: NSRunningApplication?) -> RuntimeMappings.Resolution {
        // Always evaluate the PID-bound override before consulting the mapping cache.
        mappings.resolve(for: device.model, bundleID: target?.bundleIdentifier,
                         overrideID: profileOverride(for: device, target: target)?.profileID)
    }

    private func profileOverride(for device: ShuttleDevice, target: NSRunningApplication?) -> ProfileOverride? {
        guard let override = profileOverrides[device.id], override.applies(to: target?.processIdentifier) else {
            return nil
        }
        return override
    }

    func activeProfileID(for device: ShuttleDevice, target: NSRunningApplication?) -> String? {
        activeMappings(for: device, target: target).profileID
    }

    func followsAutomaticProfiles(for device: ShuttleDevice, target: NSRunningApplication?) -> Bool {
        profileOverride(for: device, target: target) == nil
    }

    func selectedManualProfileID(for device: ShuttleDevice) -> String? {
        if case .manual(let id) = profileOverrides[device.id] { return id }
        return nil
    }

    func manualProfiles(for device: ShuttleDevice) -> [AppProfile] {
        settings.profiles.filter { $0.bundleID.isEmpty && $0.devices[device.model.rawValue] != nil }
            .sorted { lhs, rhs in
                let comparison = lhs.name.localizedStandardCompare(rhs.name)
                return comparison == .orderedSame ? lhs.id < rhs.id : comparison == .orderedAscending
            }
    }

    private func manualProfile(withID id: String, for device: ShuttleDevice) -> AppProfile? {
        guard let profile = settings.profile(withID: id), profile.bundleID.isEmpty,
              profile.devices[device.model.rawValue] != nil else { return nil }
        return profile
    }

    func profiles(for device: ShuttleDevice, target: NSRunningApplication) -> [AppProfile] {
        settings.profiles(for: target.bundleIdentifier).filter { $0.devices[device.model.rawValue] != nil }
    }

    var profileMenuTarget: NSRunningApplication? {
        let target = NSWorkspace.shared.frontmostApplication.flatMap {
            SharedDriverSettings.owns($0) ? detectedApp : $0
        }
        guard let target, !target.isTerminated else { return nil }
        return target
    }

    func selectProfileFromMenu(_ id: String, for device: ShuttleDevice, target: NSRunningApplication) {
        guard devices.contains(device), let current = profileMenuTarget,
              current.processIdentifier == target.processIdentifier, current.bundleIdentifier == target.bundleIdentifier,
              profiles(for: device, target: current).contains(where: { $0.id == id }) else { return }
        switchProfile(BindingAction(kind: .switchProfile, profileTarget: id), device: device, target: current)
    }

    func selectManualProfileFromMenu(_ id: String, for device: ShuttleDevice) {
        guard devices.contains(device), let profile = manualProfile(withID: id, for: device) else { return }
        setProfileOverride(.manual(profileID: profile.id), for: device, target: profileMenuTarget, cancelMacros: true)
    }

    func resumeAutomaticProfilesFromMenu(for device: ShuttleDevice) {
        guard devices.contains(device) else { return }
        setProfileOverride(nil, for: device, target: profileMenuTarget, cancelMacros: true)
    }

    private func activeBindings(for device: ShuttleDevice, target: NSRunningApplication) -> DeviceBindings {
        activeMappings(for: device, target: target).bindings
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
        target: NSRunningApplication? = nil, action supplied: BindingAction? = nil
    ) -> BindingAction? {
        guard let current = outputTarget() else { return nil }
        if let target, target.processIdentifier != current.processIdentifier { return nil }
        let action = supplied ?? activeBindings(for: device, target: current)[control]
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
        case .openApplication, .openWebsite, .switchProfile, .macro: true
        case .system where action.systemAction?.adjustsOutputVolume == true: true
        case .system where action.systemAction == .energyMode: true
        default: CGPreflightPostEventAccess()
        }
    }

    private func performWhileHeld(_ control: ShuttleControl, from device: ShuttleDevice, target: NSRunningApplication,
                                  action supplied: BindingAction? = nil) {
        guard let action = perform(control, from: device, target: target, action: supplied),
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

    private func updateShuttleScroll(_ control: ShuttleControl, device: ShuttleDevice, target: NSRunningApplication,
                                     action supplied: BindingAction? = nil) -> Bool {
        let action = supplied ?? activeBindings(for: device, target: target)[control]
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
        guard outputTarget()?.processIdentifier == run.targetPID, CGPreflightPostEventAccess() else {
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
        cancelCombinationSession(for: deviceID)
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
        if cancelMacros { macroRunner.cancel(on: deviceID) }
    }

    private func cancelOutput() {
        for session in combinationSessions.values { session.timer?.invalidate() }
        combinationSessions.removeAll()
        combinationCaptures.removeAll()
        shuttleScrolls.values.forEach { $0.timer.invalidate() }
        shuttleScrolls.removeAll()
        repeats.values.forEach { $0.invalidate() }
        repeats.removeAll()
        for key in Array(heldKeys.keys) { releaseHeldKey(for: key) }
        for button in Array(lockedMouseButtons.keys) { releaseMouseButton(button) }
        releaseModifiers(for: Array(heldModifiers.keys))
        macroRunner.cancelAll()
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
        let previous = activeProfileID(for: device, target: target)
        let profileID: String
        if let requested = action.profileTarget {
            if requested.isEmpty {
                setProfileOverride(nil, for: device, target: target, cancelMacros: false)
                return
            }
            guard let profile = settings.profiles.first(where: { $0.id == requested }) else { return }
            profileID = profile.id
        } else {
            let candidates = profiles(for: device, target: target)
            guard !candidates.isEmpty else { return }
            let direction = (action.profileSwitchDirection ?? 1) < 0 ? -1 : 1
            let index = candidates.firstIndex { $0.id == previous }
            let next = index.map { ($0 + direction + candidates.count) % candidates.count }
                ?? (direction > 0 ? 0 : candidates.count - 1)
            profileID = candidates[next].id
        }
        guard previous != profileID else { return }
        setProfileOverride(.application(profileID: profileID, targetPID: target.processIdentifier),
                           for: device, target: target, cancelMacros: false)
    }

    private func setProfileOverride(_ override: ProfileOverride?, for device: ShuttleDevice,
                                    target: NSRunningApplication?, cancelMacros: Bool) {
        guard profileOverrides[device.id] != override else { return }
        let previous = activeProfileID(for: device, target: target)
        cancelOutput(for: device.id, cancelMacros: cancelMacros)
        profileOverrides[device.id] = override
        updates.changed()
        if let target { showProfileSwitch(from: previous, device: device, target: target) }
    }

    private func showProfileSwitch(from previous: String?, device: ShuttleDevice, target: NSRunningApplication) {
        guard showsProfileSwitchOverlay, let bundleID = target.bundleIdentifier else { return }
        let current = activeProfileID(for: device, target: target)
        let candidates = profiles(for: device, target: target)
        guard current != previous, candidates.contains(where: { $0.id == previous }),
              let profile = candidates.first(where: { $0.id == current }) else { return }
        MainActor.assumeIsolated {
            profileSwitchOverlay.show(profile: profile.name, application: target.localizedName ?? bundleID)
        }
    }

    private func startMacro(_ id: String, device: ShuttleDevice, target: NSRunningApplication) {
        guard let macro = settings.macros?.first(where: { $0.id == id }) else { return }
        let targetPID = target.processIdentifier
        macroRunner.run(macro, on: device.id, canPerform: canPerform) { [weak self] action in
            guard let self, let current = outputTarget(), current.processIdentifier == targetPID else { return false }
            if action.isAssigned {
                guard canPerform(action) else { return false }
                post(action, from: device, target: current, inMacro: true)
            }
            return true
        }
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
        case .openWebsite:
            if let url = action.websiteURL { output.openWebsite(url) }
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
