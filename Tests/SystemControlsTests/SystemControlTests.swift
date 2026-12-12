import Carbon.HIToolbox
import CoreGraphics
import Foundation
import IOKit.hidsystem

func testExistingSystemActions() throws {
    let originalIDs = [
        "volumeUp", "volumeDown", "mute", "brightnessUp", "brightnessDown",
        "playPause", "nextTrack", "previousTrack", "eject",
        "appExpose", "showDesktop", "missionControl", "notificationCenter", "stageManager",
        "lockComputer", "logOut", "switchUser", "sleep", "restart", "shutDown", "energyMode",
    ]
    try expectEqual(Set(SystemAction.allCases.filter { $0.keyboardShortcut == nil }.map(\.rawValue)),
                    Set(originalIDs), "Existing actions keep their saved identifiers and dispatch")
    let repeatable: Set<SystemAction> = [
        .volumeUp, .volumeDown, .mute, .brightnessUp, .brightnessDown, .playPause, .nextTrack, .previousTrack,
    ]
    try expectEqual(Set(SystemAction.allCases.filter(\.canRepeat)), repeatable,
                    "Only the existing audio, brightness and playback controls can repeat")
}

func testSystemControlShortcuts() throws {
    let expected: [(SystemAction, SystemAction.Category, Int, CGEventFlags)] = [
        (.spaceLeft, .desktop, kVK_LeftArrow, .maskControl),
        (.spaceRight, .desktop, kVK_RightArrow, .maskControl),
        (.tileWindowRight, .windowTiling, kVK_RightArrow, [.maskSecondaryFn, .maskControl]),
        (.arrangeWindowsTopBottom, .windowTiling, kVK_UpArrow, [.maskSecondaryFn, .maskControl, .maskShift]),
        (.controlCenter, .tools, kVK_ANSI_C, .maskSecondaryFn),
        (.screenshotOptions, .tools, kVK_ANSI_5, [.maskShift, .maskCommand]),
        (.focusMenuBar, .accessibility, kVK_F2, .maskControl),
        (.nextInputSource, .accessibility, kVK_Space, [.maskControl, .maskAlternate]),
    ]
    for (action, category, key, flags) in expected {
        try expectEqual(action.category, category, "\(action.title) appears in the expected category")
        try expectEqual(action.keyboardShortcut, .init(keyCode: CGKeyCode(key), flags: flags),
                        "\(action.title) has the expected keyboard shortcut")
    }
}

func testSystemControlKeyboardEvents() throws {
    let shortcutActions = SystemAction.allCases.filter { $0.keyboardShortcut != nil }
    try expectEqual(shortcutActions.count, 38, "Both drivers expose the full new shortcut catalog")

    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    for action in shortcutActions {
        let data = try encoder.encode(action)
        let decoded = try decoder.decode(SystemAction.self, from: data)
        try expectEqual(decoded, action, "\(action.title) round-trips in native settings")
        guard let shortcut = action.keyboardShortcut,
              let events = shortcut.keyboardEvents(source: nil, heldFlags: .maskCommand), events.count == 2 else {
            try fail("\(action.title) produces a pair of keyboard events")
        }
        try expectEqual(events[0].type, .keyDown, "\(action.title) presses the key")
        try expectEqual(events[1].type, .keyUp, "\(action.title) releases the key")
        for event in events {
            try expectEqual(event.getIntegerValueField(.keyboardEventKeycode), Int64(shortcut.keyCode),
                            "\(action.title) uses the shortcut key")
            try expectEqual(event.flags, shortcut.flags, "\(action.title) sends the shortcut modifiers")
            try expectEqual(event.getIntegerValueField(.keyboardEventAutorepeat), 0,
                            "\(action.title) fires once per actuation")
        }
    }
}

func testAppSwitchCommandRelease() throws {
    guard let shortcut = SystemAction.switchApp.keyboardShortcut,
          let events = shortcut.keyboardEvents(source: nil, heldFlags: .maskAlphaShift) else {
        try fail("App switching produces keyboard events")
    }
    let leftCommand = CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK))
    try expectEqual(events.map(\.type), [.flagsChanged, .keyDown, .keyUp, .flagsChanged],
                    "App switching brackets Tab with a synthetic Command press and release")
    try expectEqual(events.map { $0.getIntegerValueField(.keyboardEventKeycode) },
                    [kVK_Command, kVK_Tab, kVK_Tab, kVK_Command].map(Int64.init),
                    "Command and Tab each receive a balanced pair of events")
    try expectEqual(events.map(\.flags), [
        [.maskAlphaShift, .maskCommand, leftCommand], [.maskCommand, leftCommand],
        [.maskCommand, leftCommand], .maskAlphaShift,
    ], "Command's release preserves the initial modifier state")
    try expectEqual(shortcut.keyboardEvents(source: nil, heldFlags: .maskCommand)?.map(\.type),
                    [.keyDown, .keyUp], "App switching never releases a Command key that is already held")
}
