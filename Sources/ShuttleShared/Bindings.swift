import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Synchronization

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
        case .button(let number):
            String(localized: "Button \(number)")
        case .jog(let direction):
            direction < 0 ? String(localized: "Jog Counterclockwise") : String(localized: "Jog Clockwise")
        case .shuttle(let position):
            String(localized: "Shuttle \(Self.positionLabel(position))")
        case .shuttleTransition(let from, let to):
            String(localized: "Shuttle \(Self.detentLabel(from)) → \(Self.detentLabel(to))")
        }
    }

    // English names generated from legacy v4 settings become stored macro names.
    var legacyTitle: String {
        switch self {
        case .button(let number): "Button \(number)"
        case .jog(let direction): direction < 0 ? "Jog Counterclockwise" : "Jog Clockwise"
        case .shuttle(let position):
            if position < 0 { "Shuttle Left \(-position)" }
            else if position > 0 { "Shuttle Right \(position)" }
            else { "Shuttle Center" }
        case .shuttleTransition(let from, let to):
            "Shuttle \(Self.legacyDetentLabel(from)) → \(Self.legacyDetentLabel(to))"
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
        if position == 0 { return String(localized: "Center") }
        return position < 0
            ? String(localized: "L\(-position)", comment: "Abbreviated left shuttle-ring position.")
            : String(localized: "R\(position)", comment: "Abbreviated right shuttle-ring position.")
    }

    private static func legacyDetentLabel(_ position: Int) -> String {
        if position == 0 { return "Center" }
        return position < 0 ? "L\(-position)" : "R\(position)"
    }

    static func positionLabel(_ position: Int) -> String {
        if position == 0 { return String(localized: "Center") }
        return position < 0 ? String(localized: "Left \(-position)") : String(localized: "Right \(position)")
    }

    init?(transitionKey key: String) {
        let parts = key.split(separator: ":")
        guard parts.count == 3, parts[0] == "shuttle-transition",
              let from = Int(parts[1]), let to = Int(parts[2]),
              (-7...7).contains(from), (-7...7).contains(to), from != to else { return nil }
        self = .shuttleTransition(from: from, to: to)
    }
}

struct Shortcut: Codable, Hashable, Sendable {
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

    static let ansiPrintableKeyCodes: [String: Int] = [
        "A": kVK_ANSI_A, "B": kVK_ANSI_B, "C": kVK_ANSI_C, "D": kVK_ANSI_D,
        "E": kVK_ANSI_E, "F": kVK_ANSI_F, "G": kVK_ANSI_G, "H": kVK_ANSI_H,
        "I": kVK_ANSI_I, "J": kVK_ANSI_J, "K": kVK_ANSI_K, "L": kVK_ANSI_L,
        "M": kVK_ANSI_M, "N": kVK_ANSI_N, "O": kVK_ANSI_O, "P": kVK_ANSI_P,
        "Q": kVK_ANSI_Q, "R": kVK_ANSI_R, "S": kVK_ANSI_S, "T": kVK_ANSI_T,
        "U": kVK_ANSI_U, "V": kVK_ANSI_V, "W": kVK_ANSI_W, "X": kVK_ANSI_X,
        "Y": kVK_ANSI_Y, "Z": kVK_ANSI_Z, "0": kVK_ANSI_0, "1": kVK_ANSI_1,
        "2": kVK_ANSI_2, "3": kVK_ANSI_3, "4": kVK_ANSI_4, "5": kVK_ANSI_5,
        "6": kVK_ANSI_6, "7": kVK_ANSI_7, "8": kVK_ANSI_8, "9": kVK_ANSI_9,
        "-": kVK_ANSI_Minus, "=": kVK_ANSI_Equal, "[": kVK_ANSI_LeftBracket,
        "]": kVK_ANSI_RightBracket, "\\": kVK_ANSI_Backslash, ";": kVK_ANSI_Semicolon,
        "'": kVK_ANSI_Quote, ",": kVK_ANSI_Comma, ".": kVK_ANSI_Period,
        "/": kVK_ANSI_Slash, "`": kVK_ANSI_Grave,
    ]

    static let specialKeys: [Int: String] = [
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
        let label = keyboardLayoutSnapshot().flatMap { snapshot in
            snapshot.data.withUnsafeBytes { bytes -> String? in
                guard let keyboard = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
                var deadKey: UInt32 = 0
                var length = 0
                var buffer = [UniChar](repeating: 0, count: 8)
                let result = UCKeyTranslate(keyboard, keyCode, UInt16(kUCKeyActionDisplay), 0,
                                            snapshot.keyboardType, OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                            &deadKey, buffer.count, &length, &buffer)
                guard result == noErr, length > 0 else { return nil }
                return String(decoding: buffer.prefix(length), as: UTF16.self).uppercased()
            }
        }
        return label ?? "Key \(keyCode)"
    }

    static func keyboardLayoutSnapshot(asciiFallback: Bool = false) -> (data: Data, keyboardType: UInt32)? {
        // HIToolbox input-source queries require the main queue in an AppKit app.
        func snapshot() -> (Data, UInt32)? {
            func layoutData(_ source: TISInputSource?) -> Data? {
                guard let source, let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
                    return nil
                }
                return withExtendedLifetime(source) {
                    Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
                }
            }

            var data = layoutData(TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue())
            if data == nil, asciiFallback {
                data = layoutData(TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue())
            }
            guard let data else { return nil }
            return (data, UInt32(LMGetKbdType()))
        }

        return Thread.isMainThread ? snapshot() : DispatchQueue.main.sync(execute: snapshot)
    }

    var displayKeyLabel: String {
        if keyLabel == "Key \(keyCode)" { return String(localized: "Key \(keyCode)") }
        guard Self.specialKeys[Int(keyCode)] == keyLabel else { return keyLabel }
        return switch Int(keyCode) {
        case kVK_Escape: String(localized: "Esc", comment: "Abbreviated Escape key label.")
        case kVK_Return: String(localized: "Return", comment: "Return key label.")
        case kVK_Tab: String(localized: "Tab", comment: "Tab key label.")
        case kVK_Space: String(localized: "Space", comment: "Space bar key label.")
        case kVK_Home: String(localized: "Home", comment: "Home key label.")
        case kVK_End: String(localized: "End", comment: "End key label.")
        case kVK_ANSI_KeypadEnter: String(localized: "Enter", comment: "Numeric keypad Enter key label.")
        case kVK_Help: String(localized: "keyboard.help", defaultValue: "Help", comment: "Help key label.")
        case kVK_ANSI_KeypadClear: String(localized: "keyboard.clear", defaultValue: "Clear", comment: "Numeric keypad Clear key label.")
        default: keyLabel
        }
    }

    var label: String {
        let flags = NSEvent.ModifierFlags(rawValue: UInt(modifiers))
        let symbols: [(NSEvent.ModifierFlags, String)] = [
            (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘"),
        ]
        return symbols.filter { flags.contains($0.0) }.map(\.1).joined() + displayKeyLabel
    }

    static func arrow(_ direction: Int) -> Self {
        direction < 0
            ? Self(keyCode: UInt16(kVK_LeftArrow), keyLabel: "←")
            : Self(keyCode: UInt16(kVK_RightArrow), keyLabel: "→")
    }
}

enum ActionKind: String, Codable, CaseIterable, Identifiable {
    case none, shortcut, scroll
    case openApplication, openWebsite, mouse, system, typeText, modifier, switchProfile, macro

    var id: Self { self }

    var title: String {
        switch self {
        case .none: String(localized: "Unassigned")
        case .shortcut: String(localized: "Keyboard Shortcut")
        case .scroll: String(localized: "Scroll")
        case .openApplication: String(localized: "Open Application")
        case .openWebsite: String(localized: "Open Website")
        case .mouse: String(localized: "Mouse Click")
        case .system: String(localized: "System Control")
        case .typeText: String(localized: "Type Text")
        case .modifier: String(localized: "Modifier Keys")
        case .switchProfile: String(localized: "Switch Profile")
        case .macro: String(localized: "Run Macro")
        }
    }
}

enum MouseAction: String, Codable, CaseIterable, Identifiable {
    case leftClick, rightClick, middleClick, fourthClick, fifthClick
    case doubleClick, tripleClick, rightDoubleClick, clickLock, rightClickLock

    var id: Self { self }
    var title: String {
        switch self {
        case .leftClick: String(localized: "Left Click")
        case .rightClick: String(localized: "Right Click")
        case .middleClick: String(localized: "Middle Click")
        case .fourthClick: String(localized: "Button 4 Click")
        case .fifthClick: String(localized: "Button 5 Click")
        case .doubleClick: String(localized: "Double Click")
        case .tripleClick: String(localized: "Triple Click")
        case .rightDoubleClick: String(localized: "Right Double Click")
        case .clickLock: String(localized: "Toggle Left Button Hold")
        case .rightClickLock: String(localized: "Toggle Right Button Hold")
        }
    }
}

struct SystemControlShortcut: Equatable {
    let keyCode: CGKeyCode
    let flags: CGEventFlags
}

enum SystemAction: String, Codable, CaseIterable, Identifiable {
    case volumeDown, volumeUp, mute, brightnessUp, brightnessDown
    case playPause, previousTrack, nextTrack, eject
    case appExpose, showDesktop, missionControl, notificationCenter, stageManager
    case spaceLeft, spaceRight, switchApp, nextWindow, previousWindow
    case toggleFullScreen, minimizeWindow, minimizeAllWindows, hideApplication, hideOtherApplications, toggleDock
    case fillWindow, centerWindow, tileWindowLeft, tileWindowRight, tileWindowTop, tileWindowBottom
    case restoreWindowSize, arrangeWindowsLeftRight, arrangeWindowsRightLeft
    case arrangeWindowsTopBottom, arrangeWindowsBottomTop
    case spotlight, finderSearch, controlCenter, showApps, characterViewer
    case screenshotOptions, captureScreen, captureSelection, forceQuitDialog, quickNote
    case accessibilityShortcuts, focusMenuBar, focusDock, focusStatusMenu, previousInputSource, nextInputSource
    case lockComputer, logOut, switchUser
    case sleep, restart, shutDown, energyMode

    enum Category: CaseIterable, Identifiable, Hashable {
        case audio, media, display, desktop, windowTiling, tools, accessibility, session, power

        var id: Self { self }

        var title: String {
            switch self {
            case .audio: String(localized: "Audio")
            case .media: String(localized: "Media")
            case .display: String(localized: "Display")
            case .desktop: String(localized: "Windows and Desktop")
            case .windowTiling: String(localized: "Window Tiling")
            case .tools: String(localized: "System Tools")
            case .accessibility: String(localized: "Accessibility")
            case .session: String(localized: "Session")
            case .power: String(localized: "Power")
            }
        }
    }

    var id: Self { self }
    var adjustsOutputVolume: Bool { category == .audio }

    var category: Category {
        switch self {
        case .volumeUp, .volumeDown, .mute: .audio
        case .playPause, .nextTrack, .previousTrack, .eject: .media
        case .brightnessUp, .brightnessDown: .display
        case .appExpose, .showDesktop, .missionControl, .notificationCenter, .stageManager: .desktop
        case .spaceLeft, .spaceRight, .switchApp, .nextWindow, .previousWindow,
             .toggleFullScreen, .minimizeWindow, .minimizeAllWindows, .hideApplication, .hideOtherApplications, .toggleDock: .desktop
        case .fillWindow, .centerWindow, .tileWindowLeft, .tileWindowRight, .tileWindowTop, .tileWindowBottom,
             .restoreWindowSize, .arrangeWindowsLeftRight, .arrangeWindowsRightLeft,
             .arrangeWindowsTopBottom, .arrangeWindowsBottomTop: .windowTiling
        case .spotlight, .finderSearch, .controlCenter, .showApps, .characterViewer,
             .screenshotOptions, .captureScreen, .captureSelection, .forceQuitDialog, .quickNote: .tools
        case .accessibilityShortcuts, .focusMenuBar, .focusDock, .focusStatusMenu, .previousInputSource, .nextInputSource: .accessibility
        case .lockComputer, .logOut, .switchUser: .session
        case .sleep, .restart, .shutDown, .energyMode: .power
        }
    }

    var canRepeat: Bool {
        switch category {
        case .audio, .display: true
        case .media: self != .eject
        case .desktop, .windowTiling, .tools, .accessibility, .session, .power: false
        }
    }

    var keyboardShortcut: SystemControlShortcut? {
        switch self {
        case .spaceLeft: .init(keyCode: CGKeyCode(kVK_LeftArrow), flags: [.maskControl])
        case .spaceRight: .init(keyCode: CGKeyCode(kVK_RightArrow), flags: [.maskControl])
        case .switchApp: .init(keyCode: CGKeyCode(kVK_Tab), flags: [.maskCommand])
        case .nextWindow: .init(keyCode: CGKeyCode(kVK_ANSI_Grave), flags: [.maskCommand])
        case .previousWindow: .init(keyCode: CGKeyCode(kVK_ANSI_Grave), flags: [.maskCommand, .maskShift])
        case .toggleFullScreen: .init(keyCode: CGKeyCode(kVK_ANSI_F), flags: [.maskControl, .maskCommand])
        case .minimizeWindow: .init(keyCode: CGKeyCode(kVK_ANSI_M), flags: [.maskCommand])
        case .minimizeAllWindows: .init(keyCode: CGKeyCode(kVK_ANSI_M), flags: [.maskAlternate, .maskCommand])
        case .hideApplication: .init(keyCode: CGKeyCode(kVK_ANSI_H), flags: [.maskCommand])
        case .hideOtherApplications: .init(keyCode: CGKeyCode(kVK_ANSI_H), flags: [.maskAlternate, .maskCommand])
        case .toggleDock: .init(keyCode: CGKeyCode(kVK_ANSI_D), flags: [.maskAlternate, .maskCommand])
        case .fillWindow: .init(keyCode: CGKeyCode(kVK_ANSI_F), flags: [.maskSecondaryFn, .maskControl])
        case .centerWindow: .init(keyCode: CGKeyCode(kVK_ANSI_C), flags: [.maskSecondaryFn, .maskControl])
        case .tileWindowLeft: .init(keyCode: CGKeyCode(kVK_LeftArrow), flags: [.maskSecondaryFn, .maskControl])
        case .tileWindowRight: .init(keyCode: CGKeyCode(kVK_RightArrow), flags: [.maskSecondaryFn, .maskControl])
        case .tileWindowTop: .init(keyCode: CGKeyCode(kVK_UpArrow), flags: [.maskSecondaryFn, .maskControl])
        case .tileWindowBottom: .init(keyCode: CGKeyCode(kVK_DownArrow), flags: [.maskSecondaryFn, .maskControl])
        case .restoreWindowSize: .init(keyCode: CGKeyCode(kVK_ANSI_R), flags: [.maskSecondaryFn, .maskControl])
        case .arrangeWindowsLeftRight: .init(keyCode: CGKeyCode(kVK_LeftArrow), flags: [.maskSecondaryFn, .maskControl, .maskShift])
        case .arrangeWindowsRightLeft: .init(keyCode: CGKeyCode(kVK_RightArrow), flags: [.maskSecondaryFn, .maskControl, .maskShift])
        case .arrangeWindowsTopBottom: .init(keyCode: CGKeyCode(kVK_UpArrow), flags: [.maskSecondaryFn, .maskControl, .maskShift])
        case .arrangeWindowsBottomTop: .init(keyCode: CGKeyCode(kVK_DownArrow), flags: [.maskSecondaryFn, .maskControl, .maskShift])
        case .spotlight: .init(keyCode: CGKeyCode(kVK_Space), flags: [.maskCommand])
        case .finderSearch: .init(keyCode: CGKeyCode(kVK_Space), flags: [.maskAlternate, .maskCommand])
        case .controlCenter: .init(keyCode: CGKeyCode(kVK_ANSI_C), flags: [.maskSecondaryFn])
        case .showApps: .init(keyCode: CGKeyCode(kVK_ANSI_A), flags: [.maskSecondaryFn, .maskShift])
        case .characterViewer: .init(keyCode: CGKeyCode(kVK_Space), flags: [.maskControl, .maskCommand])
        case .screenshotOptions: .init(keyCode: CGKeyCode(kVK_ANSI_5), flags: [.maskShift, .maskCommand])
        case .captureScreen: .init(keyCode: CGKeyCode(kVK_ANSI_3), flags: [.maskShift, .maskCommand])
        case .captureSelection: .init(keyCode: CGKeyCode(kVK_ANSI_4), flags: [.maskShift, .maskCommand])
        case .forceQuitDialog: .init(keyCode: CGKeyCode(kVK_Escape), flags: [.maskAlternate, .maskCommand])
        case .quickNote: .init(keyCode: CGKeyCode(kVK_ANSI_Q), flags: [.maskSecondaryFn])
        case .accessibilityShortcuts: .init(keyCode: CGKeyCode(kVK_F5), flags: [.maskAlternate, .maskCommand])
        case .focusMenuBar: .init(keyCode: CGKeyCode(kVK_F2), flags: [.maskControl])
        case .focusDock: .init(keyCode: CGKeyCode(kVK_F3), flags: [.maskControl])
        case .focusStatusMenu: .init(keyCode: CGKeyCode(kVK_F8), flags: [.maskControl])
        case .previousInputSource: .init(keyCode: CGKeyCode(kVK_Space), flags: [.maskControl])
        case .nextInputSource: .init(keyCode: CGKeyCode(kVK_Space), flags: [.maskControl, .maskAlternate])
        default: nil
        }
    }

    var title: String {
        switch self {
        case .volumeUp: String(localized: "Volume Up")
        case .volumeDown: String(localized: "Volume Down")
        case .mute: String(localized: "Mute")
        case .brightnessUp: String(localized: "Brightness Up")
        case .brightnessDown: String(localized: "Brightness Down")
        case .playPause: String(localized: "Play / Pause")
        case .nextTrack: String(localized: "Next Track")
        case .previousTrack: String(localized: "Previous Track")
        case .eject: String(localized: "Eject")
        case .appExpose: String(localized: "App Exposé")
        case .showDesktop: String(localized: "Show Desktop")
        case .missionControl: String(localized: "Mission Control")
        case .notificationCenter: String(localized: "Notification Center")
        case .stageManager: String(localized: "Toggle Stage Manager")
        case .spaceLeft: String(localized: "Switch Space Left")
        case .spaceRight: String(localized: "Switch Space Right")
        case .switchApp: String(localized: "Switch App")
        case .nextWindow: String(localized: "Next Window")
        case .previousWindow: String(localized: "Previous Window")
        case .toggleFullScreen: String(localized: "Toggle Full Screen")
        case .minimizeWindow: String(localized: "Minimize Window")
        case .minimizeAllWindows: String(localized: "Minimize All Windows")
        case .hideApplication: String(localized: "Hide App")
        case .hideOtherApplications: String(localized: "Hide Other Apps")
        case .toggleDock: String(localized: "Toggle Dock")
        case .fillWindow: String(localized: "Fill Desktop with Window")
        case .centerWindow: String(localized: "Center Window")
        case .tileWindowLeft: String(localized: "Tile Window Left")
        case .tileWindowRight: String(localized: "Tile Window Right")
        case .tileWindowTop: String(localized: "Tile Window Top")
        case .tileWindowBottom: String(localized: "Tile Window Bottom")
        case .restoreWindowSize: String(localized: "Restore Previous Window Size")
        case .arrangeWindowsLeftRight: String(localized: "Arrange Windows Left and Right")
        case .arrangeWindowsRightLeft: String(localized: "Arrange Windows Right and Left")
        case .arrangeWindowsTopBottom: String(localized: "Arrange Windows Top and Bottom")
        case .arrangeWindowsBottomTop: String(localized: "Arrange Windows Bottom and Top")
        case .spotlight: String(localized: "Spotlight")
        case .finderSearch: String(localized: "Search in Finder")
        case .controlCenter: String(localized: "Control Center")
        case .showApps: String(localized: "Show Apps")
        case .characterViewer: String(localized: "Emoji and Symbols")
        case .screenshotOptions: String(localized: "Screenshot and Recording Controls")
        case .captureScreen: String(localized: "Capture Entire Screen")
        case .captureSelection: String(localized: "Capture Selected Area")
        case .forceQuitDialog: String(localized: "Force Quit Applications…")
        case .quickNote: String(localized: "Quick Note")
        case .accessibilityShortcuts: String(localized: "Accessibility Shortcuts")
        case .focusMenuBar: String(localized: "Focus Menu Bar")
        case .focusDock: String(localized: "Focus Dock")
        case .focusStatusMenu: String(localized: "Focus Menu Bar Status Items")
        case .previousInputSource: String(localized: "Previous Input Source")
        case .nextInputSource: String(localized: "Next Input Source")
        case .lockComputer: String(localized: "Lock Screen")
        case .logOut: String(localized: "Log Out…")
        case .switchUser: String(localized: "Switch User")
        case .sleep: String(localized: "Sleep")
        case .restart: String(localized: "Restart…")
        case .shutDown: String(localized: "Shut Down…")
        case .energyMode: String(localized: "Energy Mode Settings…")
        }
    }
}

enum ModifierKey: String, CaseIterable, Identifiable {
    case control, option, shift, command

    var id: Self { self }
    var title: String {
        switch self {
        case .control: String(localized: "modifier.control", defaultValue: "Control", comment: "Control modifier key label.")
        case .option: String(localized: "Option")
        case .shift: String(localized: "Shift")
        case .command: String(localized: "Command")
        }
    }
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
    var title: String {
        switch self {
        case .up: String(localized: "Up")
        case .down: String(localized: "Down")
        case .left: String(localized: "Left")
        case .right: String(localized: "Right")
        }
    }

    var axes: (vertical: Int32, horizontal: Int32) {
        switch self {
        case .up: (1, 0)
        case .down: (-1, 0)
        case .left: (0, 1)
        case .right: (0, -1)
        }
    }
}

struct BindingAction: Codable, Hashable {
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
    var websiteAddress: String?

    var summary: String {
        switch kind {
        case .shortcut: shortcut?.label ?? String(localized: "No shortcut recorded")
        case .scroll:
            switch scrollDirection {
            case .up: String(localized: "Scroll up")
            case .down: String(localized: "Scroll down")
            case .left: String(localized: "Scroll left")
            case .right: String(localized: "Scroll right")
            }
        case .openApplication:
            applicationURL?.deletingPathExtension().lastPathComponent ?? String(localized: "Choose an application")
        case .openWebsite:
            websiteURL?.absoluteString ?? String(localized: "Enter a website URL")
        case .mouse: mouseAction?.title ?? String(localized: "Choose a click")
        case .system: systemAction?.title ?? String(localized: "Choose a system control")
        case .none, .typeText, .modifier, .switchProfile, .macro: kind.title
        }
    }

    var isAssigned: Bool {
        switch kind {
        case .none: false
        case .shortcut: shortcut != nil
        case .scroll, .switchProfile: true
        case .openApplication: applicationURL != nil
        case .openWebsite: websiteURL != nil
        case .mouse: mouseAction != nil
        case .system: systemAction != nil
        case .typeText: text?.isEmpty == false
        case .modifier: modifierFlags.map { $0 != 0 } ?? false
        case .macro: macroID?.isEmpty == false
        }
    }

    var websiteURL: URL? { websiteAddress.flatMap(Self.websiteURL(from:)) }

    static func websiteURL(from address: String) -> URL? {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: address),
              let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else { return nil }
        return components.url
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

// A fresh pool for each decode shares values across profiles and devices.
// Discard it even after a failed decode. The IPC decoder outlives the settings.
private final class ActionPool: Sendable {
    static let key = CodingUserInfoKey(rawValue: "ShuttleActionPool")!
    private let shared = Mutex<Set<StoredAction>>([])

    func intern(_ item: StoredAction) -> StoredAction {
        let result = shared.withLock { $0.insert(item) }
        guard !result.inserted else { return item }

        // Swift compares canonically equivalent strings as equal. Keep the
        // original Unicode scalars when sending text or saving an edited profile.
        let original = item.action
        let match = result.memberAfterInsert.action
        func identical(_ lhs: String?, _ rhs: String?) -> Bool {
            guard let lhs, let rhs else { return lhs == rhs }
            return lhs.utf8.elementsEqual(rhs.utf8)
        }
        guard identical(original.text, match.text), identical(original.note, match.note),
              identical(original.shortcut?.keyLabel, match.shortcut?.keyLabel),
              identical(original.applicationPath, match.applicationPath),
              identical(original.websiteAddress, match.websiteAddress),
              identical(original.profileTarget, match.profileTarget),
              identical(original.macroID, match.macroID) else { return item }
        return result.memberAfterInsert
    }
}

extension JSONDecoder {
    func decodeSharingActions<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        userInfo[ActionPool.key] = ActionPool()
        defer { userInfo.removeValue(forKey: ActionPool.key) }
        return try decode(type, from: data)
    }
}

// Store only an immutable reference in each dictionary slot. The serialized
// value is still the original BindingAction and editing always replaces a slot.
private struct StoredAction: Codable, Hashable, Sendable {
    private final class Storage: Sendable {
        let action: BindingAction
        init(_ action: BindingAction) { self.action = action }
    }

    private let storage: Storage
    var action: BindingAction { storage.action }

    init(_ action: BindingAction) { storage = Storage(action) }

    init(from decoder: Decoder) throws {
        let item = Self(try BindingAction(from: decoder))
        self = (decoder.userInfo[ActionPool.key] as? ActionPool)?.intern(item) ?? item
    }

    func encode(to encoder: Encoder) throws { try action.encode(to: encoder) }
    func hash(into hasher: inout Hasher) { action.hash(into: &hasher) }
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.storage === rhs.storage || lhs.action == rhs.action
    }
}

struct DeviceBindings: Codable, Equatable {
    private var actions: [String: StoredAction] = [:]
    var combinations: [ShuttleCombination: BindingAction]?
    var inheritsCombinations: Bool?

    var storedActions: [String: BindingAction] { actions.mapValues(\.action) }

    mutating func setStoredAction(_ action: BindingAction?, forKey key: String) {
        actions[key] = action.map(StoredAction.init)
    }

    subscript(control: ShuttleControl) -> BindingAction {
        get { actions[control.key]?.action ?? BindingAction() }
        set { actions[control.key] = StoredAction(newValue) }
    }

    var assignedTransitions: [ShuttleControl] {
        actions.keys.sorted().compactMap { key in
            guard actions[key]?.action.isAssigned == true else { return nil }
            return ShuttleControl(transitionKey: key)
        }
    }

    var referencedMacroIDs: Set<String> {
        let macroIDs = actions.values.compactMap { $0.action.kind == .macro ? $0.action.macroID : nil }
        return Set(macroIDs).union((combinations ?? [:]).values.compactMap { $0.kind == .macro ? $0.macroID : nil })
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
    var isAutomaticDefault: Bool?

    var bundleID: String { targetBundleID ?? id }
}

struct MappingSettings: Codable, Equatable {
    static let fallbackProfileName = "All Applications"
    static var defaultProfileDisplayName: String { String(localized: "All Applications") }

    var defaults: [ShuttleModel.RawValue: DeviceBindings] = [:]
    var profiles: [AppProfile] = []
    var macros: [VendorMacro]?

    func profiles(for bundleID: String?) -> [AppProfile] {
        guard let bundleID, !bundleID.isEmpty else { return [] }
        let matches = profiles.filter { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
        return matches.filter { $0.targetBundleID == nil } + matches.filter { $0.targetBundleID != nil }
    }

    func automaticProfile(for bundleID: String?, model: ShuttleModel? = nil) -> AppProfile? {
        var candidates = profiles(for: bundleID)
        if let model { candidates = candidates.filter { $0.devices[model.rawValue] != nil } }
        return candidates.first { $0.isAutomaticDefault == true } ?? candidates.first
    }

    @discardableResult
    mutating func setAutomaticProfile(_ id: String) -> Bool {
        guard let chosen = profile(withID: id), !chosen.bundleID.isEmpty else { return false }
        var changed = false
        for index in profiles.indices where profiles[index].bundleID.caseInsensitiveCompare(chosen.bundleID) == .orderedSame {
            let preferred = profiles[index].id == chosen.id
            guard preferred != (profiles[index].isAutomaticDefault == true) else { continue }
            profiles[index].isAutomaticDefault = preferred ? true : nil
            changed = true
        }
        return changed
    }

    func uniqueProfileName(_ name: String) -> String {
        let names = Set(profiles.map { $0.name.lowercased() })
        var candidate = name
        var suffix = 2
        while names.contains(candidate.lowercased()) {
            candidate = String(localized: "\(name) \(suffix)", comment: "A numbered name for another profile with the same name.")
            suffix += 1
        }
        return candidate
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
        if let profileID {
            guard let index = profiles.firstIndex(where: { $0.id == profileID }) else { return }
            var bindings = profiles[index].devices[model.rawValue] ?? profileSeedBindings(for: model)
            bindings[control] = action
            profiles[index].devices[model.rawValue] = bindings
        } else {
            var bindings = bindings(for: model, profileID: nil)
            bindings[control] = action
            defaults[model.rawValue] = bindings
        }
    }
}
