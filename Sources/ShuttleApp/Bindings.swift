import AppKit
import Carbon.HIToolbox
import CoreGraphics

enum ShuttleControl: Hashable, Codable {
    case button(Int)
    case jog(Int)
    case shuttle(Int)
    case shuttleTransition(from: Int, to: Int)

    var key: String {
        switch self {
        case .button(let number): "button-\(number)"
        case .jog(let direction): direction < 0 ? "jog-left" : "jog-right"
        case .shuttle(let position): "shuttle-\(position)"
        case .shuttleTransition(let from, let to): "shuttle-transition:\(from):\(to)"
        }
    }

    var title: String {
        switch self {
        case .button(let number): "Button \(number)"
        case .jog(let direction): direction < 0 ? "Jog Counterclockwise" : "Jog Clockwise"
        case .shuttle(let position): "Shuttle \(Self.positionLabel(position))"
        case .shuttleTransition(let from, let to): "Shuttle \(Self.detentLabel(from)) → \(Self.detentLabel(to))"
        }
    }

    var defaultRepeatMilliseconds: Int? {
        guard case .shuttle(let position) = self, position != 0, (-7...7).contains(position) else { return nil }
        return [550, 380, 260, 170, 110, 75, 45][abs(position) - 1]
    }

    var supportsHold: Bool {
        switch self {
        case .button: true
        case .shuttle(let position): position != 0
        default: false
        }
    }

    static func standard(for model: ShuttleModel) -> [Self] {
        (1...model.buttonCount).map(Self.button) + [.jog(-1), .jog(1)] + (-7...7).map(Self.shuttle)
    }

    static func detentLabel(_ position: Int) -> String {
        if position == 0 { return "Center" }
        return position < 0 ? "L\(-position)" : "R\(position)"
    }

    static func positionLabel(_ position: Int) -> String {
        if position == 0 { return "Center" }
        return position < 0 ? "Left \(-position)" : "Right \(position)"
    }

    fileprivate init?(transitionKey key: String) {
        let parts = key.split(separator: ":")
        guard parts.count == 3, parts[0] == "shuttle-transition",
              let from = Int(parts[1]), let to = Int(parts[2]),
              (-7...7).contains(from), (-7...7).contains(to), from != to else { return nil }
        self = .shuttleTransition(from: from, to: to)
    }
}

struct Shortcut: Codable, Equatable {
    let keyCode: UInt16
    let modifiers: UInt64
    let keyLabel: String

    private static let modifierMask: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    init(keyCode: UInt16, modifiers: UInt64 = 0, keyLabel: String? = nil) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel ?? Self.fallbackLabel(for: keyCode)
    }

    init(event: NSEvent) {
        keyCode = event.keyCode
        modifiers = UInt64(event.modifierFlags.intersection(Self.modifierMask).rawValue)
        let characters = event.charactersIgnoringModifiers?.uppercased() ?? ""
        let printable = !characters.isEmpty && characters.unicodeScalars.allSatisfy {
            !CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .privateUse
        }
        keyLabel = Self.specialKeys[Int(keyCode)] ?? (printable ? characters : Self.fallbackLabel(for: keyCode))
    }

    private static let specialKeys: [Int: String] = [
            kVK_Escape: "Esc", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Space: "Space",
            kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Home: "Home", kVK_End: "End",
            kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_LeftArrow: "←", kVK_RightArrow: "→",
            kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_ANSI_KeypadEnter: "Enter",
            kVK_Help: "Help", kVK_ANSI_KeypadClear: "Clear",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5",
            kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
            kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
            kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    private static func fallbackLabel(for keyCode: UInt16) -> String {
        if let label = specialKeys[Int(keyCode)] { return label }
        if let layout = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
           let property = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) {
            let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
            if let bytes = CFDataGetBytePtr(data) {
                let keyboard = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
                var deadKey: UInt32 = 0
                var length = 0
                var buffer = [UniChar](repeating: 0, count: 8)
                let result = UCKeyTranslate(keyboard, keyCode, UInt16(kUCKeyActionDisplay), 0,
                                            UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                            &deadKey, buffer.count, &length, &buffer)
                if result == noErr, length > 0 {
                    return String(decoding: buffer.prefix(length), as: UTF16.self).uppercased()
                }
            }
        }
        return "Key \(keyCode)"
    }

    var label: String {
        let flags = NSEvent.ModifierFlags(rawValue: UInt(modifiers))
        let symbols: [(NSEvent.ModifierFlags, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + keyLabel
    }

    static func arrow(_ direction: Int) -> Self {
        direction < 0
            ? Self(keyCode: UInt16(kVK_LeftArrow), keyLabel: "←")
            : Self(keyCode: UInt16(kVK_RightArrow), keyLabel: "→")
    }
}

enum ActionKind: String, Codable, CaseIterable, Identifiable {
    case none, shortcut, scroll
    case openApplication, mouse, system, typeText, modifier, switchProfile, macro

    var id: Self { self }

    var title: String {
        switch self {
        case .none: "Unassigned"
        case .shortcut: "Keyboard Shortcut"
        case .scroll: "Scroll"
        case .openApplication: "Open Application"
        case .mouse: "Mouse Click"
        case .system: "System Control"
        case .typeText: "Type Text"
        case .modifier: "Modifier Keys"
        case .switchProfile: "Switch Profile"
        case .macro: "Run Macro"
        }
    }
}

enum MouseAction: String, Codable, CaseIterable, Identifiable {
    case leftClick, rightClick, middleClick, fourthClick, fifthClick
    case doubleClick, tripleClick, rightDoubleClick, clickLock, rightClickLock

    var id: Self { self }
    var title: String {
        switch self {
        case .leftClick: "Left Click"
        case .rightClick: "Right Click"
        case .middleClick: "Middle Click"
        case .fourthClick: "Button 4 Click"
        case .fifthClick: "Button 5 Click"
        case .doubleClick: "Double Click"
        case .tripleClick: "Triple Click"
        case .rightDoubleClick: "Right Double Click"
        case .clickLock: "Toggle Left Button Hold"
        case .rightClickLock: "Toggle Right Button Hold"
        }
    }
}

enum SystemAction: String, Codable, CaseIterable, Identifiable {
    case volumeUp, volumeDown, mute, brightnessUp, brightnessDown
    case playPause, nextTrack, previousTrack, eject
    case appExpose, showDesktop, missionControl, notificationCenter, stageManager
    case lockComputer, logOut, switchUser
    case sleep, restart, shutDown, energyMode

    enum Category: String, CaseIterable, Identifiable {
        case audio = "Audio"
        case media = "Media"
        case display = "Display"
        case desktop = "Windows and Desktop"
        case session = "Session"
        case power = "Power"

        var id: Self { self }
    }

    var id: Self { self }
    var adjustsOutputVolume: Bool { category == .audio }

    var category: Category {
        switch self {
        case .volumeUp, .volumeDown, .mute: .audio
        case .playPause, .nextTrack, .previousTrack, .eject: .media
        case .brightnessUp, .brightnessDown: .display
        case .appExpose, .showDesktop, .missionControl, .notificationCenter, .stageManager: .desktop
        case .lockComputer, .logOut, .switchUser: .session
        case .sleep, .restart, .shutDown, .energyMode: .power
        }
    }

    var canRepeat: Bool {
        switch category {
        case .audio, .display: true
        case .media: self != .eject
        case .desktop, .session, .power: false
        }
    }

    var title: String {
        switch self {
        case .volumeUp: "Volume Up"
        case .volumeDown: "Volume Down"
        case .mute: "Mute"
        case .brightnessUp: "Brightness Up"
        case .brightnessDown: "Brightness Down"
        case .playPause: "Play / Pause"
        case .nextTrack: "Next Track"
        case .previousTrack: "Previous Track"
        case .eject: "Eject"
        case .appExpose: "App Exposé"
        case .showDesktop: "Show Desktop"
        case .missionControl: "Mission Control"
        case .notificationCenter: "Notification Center"
        case .stageManager: "Toggle Stage Manager"
        case .lockComputer: "Lock Computer"
        case .logOut: "Log Out"
        case .switchUser: "Switch User"
        case .sleep: "Sleep"
        case .restart: "Restart"
        case .shutDown: "Shut Down"
        case .energyMode: "Energy Mode Settings…"
        }
    }
}

enum ModifierKey: String, CaseIterable, Identifiable {
    case control, option, shift, command

    var id: Self { self }
    var title: String { rawValue.capitalized }
    var flag: CGEventFlags {
        switch self {
        case .control: .maskControl
        case .option: .maskAlternate
        case .shift: .maskShift
        case .command: .maskCommand
        }
    }
}

enum ScrollDirection: String, Codable, CaseIterable, Identifiable {
    case up, down, left, right

    var id: Self { self }
    var title: String { rawValue.capitalized }

    var axes: (vertical: Int32, horizontal: Int32) {
        switch self {
        case .up: (1, 0)
        case .down: (-1, 0)
        case .left: (0, 1)
        case .right: (0, -1)
        }
    }
}

struct BindingAction: Codable, Equatable {
    var kind: ActionKind = .none
    var shortcut: Shortcut?
    var scrollDirection: ScrollDirection = .down
    var scrollLines: Int = 3
    var repeatsWhileHeld = true
    var note: String?
    var repeatIntervalMilliseconds: Int?
    var smoothShuttleScroll: Bool?
    var legacyRepeatCount: Int?
    var legacyRepeatDelay: Int?
    var legacyStartDelay: Int?
    var applicationPath: String?
    var mouseAction: MouseAction?
    var systemAction: SystemAction?
    var text: String?
    var modifierFlags: UInt64?
    var profileTarget: String?
    var profileSwitchDirection: Int?
    var macroID: String?

    var summary: String {
        switch kind {
        case .none: "Unassigned"
        case .shortcut: shortcut?.label ?? "No shortcut recorded"
        case .scroll: "Scroll \(scrollDirection.rawValue)"
        case .openApplication: applicationURL?.deletingPathExtension().lastPathComponent ?? "Choose an application"
        case .mouse: mouseAction?.title ?? "Choose a click"
        case .system: systemAction?.title ?? "Choose a system control"
        case .typeText: "Type Text"
        case .modifier: "Modifier Keys"
        case .switchProfile: "Switch Profile"
        case .macro: "Run Macro"
        }
    }

    var isAssigned: Bool {
        switch kind {
        case .none: false
        case .shortcut: shortcut != nil
        case .scroll, .switchProfile: true
        case .openApplication: applicationURL != nil
        case .mouse: mouseAction != nil
        case .system: systemAction != nil
        case .typeText: text?.isEmpty == false
        case .modifier: modifierFlags.map { $0 != 0 } ?? false
        case .macro: macroID?.isEmpty == false
        }
    }

    var applicationURL: URL? {
        guard let applicationPath, applicationPath.hasPrefix("/") else { return nil }
        let url = URL(fileURLWithPath: applicationPath)
        return url.pathExtension.caseInsensitiveCompare("app") == .orderedSame ? url : nil
    }

    var canRepeat: Bool {
        switch kind {
        case .shortcut, .scroll, .typeText: true
        case .mouse: mouseAction != .clickLock && mouseAction != .rightClickLock
        case .system: systemAction?.canRepeat ?? false
        default: false
        }
    }

    var holdsShortcut: Bool {
        kind == .shortcut && repeatsWhileHeld && legacyRepeatCount == -1
    }

    var usesSmoothShuttleScroll: Bool {
        kind == .scroll && smoothShuttleScroll == true && repeatsWhileHeld && repeatIntervalMilliseconds == nil
    }

    func shuttleScrollSpeed(for control: ShuttleControl) -> Double? {
        guard usesSmoothShuttleScroll, case let .shuttle(position) = control,
              (-7...7).contains(position), position != 0 else { return nil }
        return Self.shuttleScrollSpeeds[abs(position) - 1]
    }

    static func shuttleScroll(direction: ScrollDirection) -> Self {
        BindingAction(kind: .scroll, scrollDirection: direction, smoothShuttleScroll: true)
    }

    private static let shuttleScrollSpeeds: [Double] = [80, 160, 300, 520, 820, 1_250, 1_850]

    func repeatInterval(for control: ShuttleControl) -> Int? {
        guard control.supportsHold, repeatsWhileHeld, canRepeat, !holdsShortcut else { return nil }
        return repeatIntervalMilliseconds ?? control.defaultRepeatMilliseconds
    }
}

struct ShuttleScrollMotion {
    static let tickInterval: TimeInterval = 1 / 60

    var targetSpeed: Double
    private var speed = 0.0
    private var remainder = 0.0
    private var lastTick: TimeInterval

    init(targetSpeed: Double, now: TimeInterval) {
        self.targetSpeed = targetSpeed
        lastTick = now
    }

    mutating func advance(to now: TimeInterval) -> Int {
        // Avoid a catch-up jump when the main run loop stalls. Fractional pixels
        // carry over so the innermost zone scrolls evenly at low speeds.
        let elapsed = min(max(now - lastTick, 0), Self.tickInterval * 3)
        lastTick = now
        let previous = speed
        speed += (targetSpeed - speed) * (1 - exp(-elapsed / 0.065))
        remainder += (previous + speed) / 2 * elapsed
        let pixels = Int(remainder)
        remainder -= Double(pixels)
        return pixels
    }
}

struct MacroStep: Codable, Equatable {
    var action: BindingAction
    var delayMilliseconds: Int?
}

struct VendorMacro: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var groups: [[MacroStep]]
}

struct DeviceBindings: Codable, Equatable {
    private var actions: [String: BindingAction] = [:]

    subscript(control: ShuttleControl) -> BindingAction {
        get { actions[control.key] ?? BindingAction() }
        set { actions[control.key] = newValue }
    }

    var assignedTransitions: [ShuttleControl] {
        actions.keys.sorted().compactMap { key in
            guard actions[key]?.isAssigned == true else { return nil }
            return ShuttleControl(transitionKey: key)
        }
    }

    var referencedMacroIDs: Set<String> {
        Set(actions.values.compactMap { $0.kind == .macro ? $0.macroID : nil })
    }

    static var editingDefaults: Self {
        var bindings = Self()
        for direction in [-1, 1] {
            let scrollDirection: ScrollDirection = direction < 0 ? .up : .down
            bindings[.jog(direction)] = BindingAction(
                kind: .scroll, scrollDirection: scrollDirection, scrollLines: 1, repeatsWhileHeld: false
            )
            let shuttle = BindingAction.shuttleScroll(direction: scrollDirection)
            for speed in 1...7 {
                bindings[.shuttle(direction * speed)] = shuttle
            }
        }
        return bindings
    }
}

struct AppProfile: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var devices: [ShuttleModel.RawValue: DeviceBindings]
    var targetBundleID: String?

    var bundleID: String { targetBundleID ?? id }
}

struct MappingSettings: Codable, Equatable {
    static let fallbackProfileName = "All Applications"

    var defaults: [ShuttleModel.RawValue: DeviceBindings] = [:]
    var profiles: [AppProfile] = []
    var macros: [VendorMacro]?

    func profiles(for bundleID: String?) -> [AppProfile] {
        guard let bundleID, !bundleID.isEmpty else { return [] }
        let matches = profiles.filter { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
        return matches.filter { $0.targetBundleID == nil } + matches.filter { $0.targetBundleID != nil }
    }

    func profile(withID id: String?) -> AppProfile? {
        guard let id else { return nil }
        return profiles.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }

    func bindings(for model: ShuttleModel, profileID: String?) -> DeviceBindings {
        profile(withID: profileID)?.devices[model.rawValue]
            ?? defaults[model.rawValue] ?? .editingDefaults
    }

    var referencedMacroIDs: Set<String> {
        (Array(defaults.values) + profiles.flatMap { $0.devices.values })
            .reduce(into: []) { $0.formUnion($1.referencedMacroIDs) }
    }

    mutating func set(_ action: BindingAction, for control: ShuttleControl, model: ShuttleModel, profileID: String?) {
        var bindings = bindings(for: model, profileID: profileID)
        bindings[control] = action
        if let profileID {
            if let index = profiles.firstIndex(where: { $0.id == profileID }) {
                profiles[index].devices[model.rawValue] = bindings
            }
        } else {
            defaults[model.rawValue] = bindings
        }
    }
}

final class ShortcutRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    private var monitor: Any?

    func start(onCapture: @escaping (Shortcut) -> Void) {
        stop()
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.stop()
            onCapture(Shortcut(event: event))
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
    }

    deinit {
        if let monitor { NSEvent.removeMonitor(monitor) }
    }
}
