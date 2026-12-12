import AppKit
import Carbon.HIToolbox
import Foundation

func testMixedDirectActions() throws {
    let metadata = try json(["Device": ["Model": "D100H"], "Name": "   ", "Version": 2])
    var resolved = [URL]()
    let mixedPage = try json(["Controllers": [
        keypad([
            "0_0": action(studioSystemPrefix + "hotkey", ["Hotkey": "Alt+Shift+F10"]),
            "1_0": action(studioSystemPrefix + "text", ["Text": "  Keep whitespace ☕  ", "Enter": false]),
            "2_0": action(studioSystemPrefix + "website", ["Url": "https://example.com/preset?q=test#target"]),
            "0_1": action(studioSystemPrefix + "open", ["Path": calculatorURL.path]),
            "1_1": action(studioSystemPrefix + "website", ["Url": "file:///private/tmp/script.sh"]),
            "2_1": action(studioSystemPrefix + "text", ["Text": "hello", "Enter": true]),
            "1_2": action("example.plugin.action", ["Path": "/bin/sh"]),
            "3_3": action(studioSystemPrefix + "hotkey", ["Hotkey": "⌘ A"]),
            "4_4": [:]
        ]),
        ["Type": "Encoder", "Actions": ["0_2": action(studioSystemPrefix + "hotkey", [
            "knob_press": ["Hotkey": "Ctrl+Left"],
            "knob_rotate_left": ["Hotkey": "☃"],
            "knob_rotate_right": ["Hotkey": "F13"],
            "knob_hold_left": [:],
            "knob_hold_right": NSNull(),
            "knob_invalid": ["Hotkey": "F20"]
        ])]],
        keypad(["0_0": action(studioSystemPrefix + "hotkey", ["Hotkey": "⌃ ⌘ Q"])])
    ]])
    let mixed = try UlanziStudioPreset.decode(profileManifest: metadata, pageManifest: mixedPage,
                                             fallbackName: "Archive Name") { url in
        resolved.append(url)
        return url == calculatorURL ? calculatorID : nil
    }
    try expect(mixed.name == "Archive Name", "An empty name uses the archive name")
    try expect(mixed.bindings[.topLeft] == shortcut(kVK_F10, "F10", [.option, .shift]), "Translate a Windows named modifier shortcut")
    try expect(mixed.bindings[.topMiddle] == typeText("  Keep whitespace ☕  "), "Preserve text payload whitespace and Unicode")
    try expect(mixed.bindings[.topRight] == website("https://example.com/preset?q=test#target"), "Keep HTTP(S) website URLs")
    try expect(mixed.bindings[.upperLeft] == BindingAction(kind: .openApplication, repeatsWhileHeld: false, applicationPath: calculatorURL.path) && resolved == [calculatorURL], "Resolve only the supported application target")
    try expect(mixed.bindings[.dialPress] == shortcut(kVK_LeftArrow, "←", .control), "Translate named navigation keys in dial subslots")
    try expect(mixed.bindings[.clockwise] == shortcut(kVK_F13, "F13"), "Translate an ordinary dial shortcut")
    try expect(mixed.macros.count == 1 && mixed.bindings[.lowerLeft]?.macroID == mixed.macros.first?.id, "Text with Enter links to one macro")
    try expect(mixed.macros.first?.groups == [[MacroStep(action: typeText("hello")), MacroStep(action: shortcut(kVK_Return, "Return"))]],
            "Text with Enter posts a separate Return key after the text")
    try expect(mixed.bindings[.upperRight] == nil && mixed.bindings[.lowerRight] == nil && mixed.bindings[.counterclockwise] == nil,
            "Unsafe URL schemes, third-party actions and unrecognized keys remain unassigned")
    try expect(mixed.issues.count == 6 && mixed.issues.contains { $0.control == .topLeft && $0.message.contains("already") },
            "Report duplicates, malformed actions and unsupported positions without discarding neighboring actions")
    try expect(mixed.issues.contains { $0.control == .lowerRight && $0.message.contains("example.plugin.action") },
            "Identify the unsupported plugin without showing its path")
}

func testInlineActions() throws {
    let inline = try json(["Device": ["Model": "Dial"], "Controllers": [
        keypad([
            "0_0": action(studioSystemPrefix + "text", ["Text": "", "Enter": true]),
            "1_0": action(studioSystemPrefix + "text", ["Text": "invalid", "Enter": 1]),
            "2_0": action(studioSystemPrefix + "open", ["Path": "/private/tmp/archive.exe"]),
            "0_1": action("com.ulanzi.ulanzideck.keylogic.combo", ["Actions": [:]]),
            "1_1": action("com.ulanzi.ulanzideck.multiactions.routine", ["Actions": []])
        ])
    ]])
    var attemptedTargets: [URL] = []
    let inlinePreset = try UlanziStudioPreset.decode(profileManifest: inline, pageManifest: nil, fallbackName: "Inline") { url in
        attemptedTargets.append(url)
        return nil
    }
    try expect(inlinePreset.bindings == [.topLeft: shortcut(kVK_Return, "Return")] && inlinePreset.macros.isEmpty,
            "An empty text action with Enter requires only a Return key")
    try expect(inlinePreset.issues.count == 4, "Reject malformed Enter options, executable targets and unknown nested actions")
    try expect(attemptedTargets.isEmpty, "A Windows executable path must not be offered for resolution")
}

private func nestedActionPreset() throws -> UlanziStudioPreset {
    let combination = "com.ulanzi.ulanzideck.keylogic.combo"
    let rotation = "com.ulanzi.dial.system.combo"
    let trigger = "com.ulanzi.ulanzideck.keylogic.trigger"
    let sequence = "com.ulanzi.ulanzideck.multiactions.routine"
    let switchingSequence = "com.ulanzi.ulanzideck.multiactions.routine2"
    let delay = "com.ulanzi.ulanzideck.multiactions.delay"
    let nested = try json(["Device": ["Model": "Dial"], "App": calculatorURL.path, "Controllers": [
        keypad([
            "0_0": action(combination, ["KEY_MULTI_INFO": ["Actions": [
                action(studioSystemPrefix + "hotkey", ["Hotkey": "⌃ ⌘ Q"]),
                action(studioSystemPrefix + "text", ["Text": "double"]),
                action(studioSystemPrefix + "text", ["Text": "hold"])
            ]]]),
            "1_0": action(rotation, [
                "knob_rotate_left": ["Hotkey": "Volumn_Down"], "knob_rotate_right": ["Hotkey": "F19"]
            ]),
            "2_0": action(sequence, ["KEY_MULTI_INFO": ["Actions": [
                action(studioSystemPrefix + "hotkey", ["Hotkey": "⌘ T"]),
                action(delay, ["Value": 125]),
                action(studioSystemPrefix + "text", ["Text": "sequence", "Enter": true]),
                action(studioSystemPrefix + "website", ["Url": "https://example.com/"])
            ]]]),
            "0_1": action(switchingSequence, ["KEY_MULTI_INFO": ["Actions": [
                [], [action(studioSystemPrefix + "multimedia", ["Hotkey": "Next_Track"])]
            ]]]),
            "1_1": action(sequence, ["KEY_MULTI_INFO": ["Actions": [
                action(studioSystemPrefix + "hotkey", ["Hotkey": "⌘ T"]),
                action("example.plugin.action", [:])
            ]]]),
            "2_1": action(sequence, ["KEY_MULTI_INFO": ["Actions": [
                action(studioSystemPrefix + "website", ["Url": "https://example.com/"]),
                action(studioSystemPrefix + "hotkey", ["Hotkey": "F1"])
            ]]]),
            "1_2": action(sequence, ["KEY_MULTI_INFO": ["Actions": [action(delay, ["Value": 60_001])]]])
        ]),
        ["Type": "Encoder", "Actions": ["0_2": action(trigger, ["Actions": [
            [:], action(studioSystemPrefix + "hotkey", ["Hotkey": "F16"]), action(studioSystemPrefix + "hotkey", ["Hotkey": "F17"]),
            action(studioSystemPrefix + "hotkey", ["Hotkey": "F18"]), action(studioSystemPrefix + "hotkey", ["Hotkey": "F20"])
        ]])]]
    ]])
    return try UlanziStudioPreset.decode(profileManifest: nested, pageManifest: nil, fallbackName: "Nested") { url in
        url == calculatorURL ? calculatorID : nil
    }
}

func testNestedGestures() throws {
    let nestedPreset = try nestedActionPreset()
    try expect(nestedPreset.applicationBundleID == calculatorID, "Resolve the local Studio manifest's application path")
    try expect(nestedPreset.bindings[.topLeft] == shortcut(kVK_ANSI_Q, "Q", [.control, .command]),
            "Translate the first Action Combination array position as a normal press")
    try expect(nestedPreset.gestures[.topLeft] == [.doublePress: typeText("double"), .longPress: typeText("hold")],
            "Translate the remaining Action Combination positions as double and long presses")
    try expect(nestedPreset.bindings[.topMiddle] == nil && nestedPreset.gestures[.topMiddle] == [
        .clockwise: shortcut(kVK_F19, "F19"), .counterclockwise: media(.volumeDown)
    ], "A key and dial combination maps both directions and leaves a normal press unassigned")
    try expect(nestedPreset.bindings[.heldCounterclockwise] == nil &&
            nestedPreset.bindings[.counterclockwise] == shortcut(kVK_F16, "F16") &&
            nestedPreset.bindings[.dialPress] == shortcut(kVK_F17, "F17") &&
            nestedPreset.bindings[.clockwise] == shortcut(kVK_F18, "F18") &&
            nestedPreset.bindings[.heldClockwise] == shortcut(kVK_F20, "F20"),
            "Dial Trigger positions preserve empty entries and translate the four remaining directions")
}

func testNestedSequences() throws {
    let nestedPreset = try nestedActionPreset()
    try expect(nestedPreset.macros.count == 2, "Convert the two fully supported sequences")
    try expect(nestedPreset.bindings[.topRight]?.macroID == nestedPreset.macros[1].id && nestedPreset.macros[1].groups == [[
        MacroStep(action: shortcut(kVK_ANSI_T, "T", .command)), MacroStep(action: BindingAction(repeatsWhileHeld: false), delayMilliseconds: 125),
        MacroStep(action: typeText("sequence")), MacroStep(action: shortcut(kVK_Return, "Return")),
        MacroStep(action: website("https://example.com/"))
    ]], "A sequence preserves order, delay, optional Return and a final website action")
    try expect(nestedPreset.bindings[.upperLeft]?.macroID == nestedPreset.macros[0].id && nestedPreset.macros[0].groups == [
        [], [MacroStep(action: media(.nextTrack))]
    ], "A switching sequence preserves both groups, including an empty group")
    try expect(nestedPreset.issues.count == 3 && nestedPreset.issues.contains { $0.message.contains("Sequence step 2") },
            "An incompatible sequence stays unassigned and reports the failing step")
}
