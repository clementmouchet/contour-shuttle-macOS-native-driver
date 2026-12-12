import Foundation

func testV4WheelSettings() throws {
    let v4WheelArchive: [String: Any] = ["settings": ["version": 3, "apps": [[
        "category": "Global Settings", "devices": [
            "xp": ["actions": ["00": ["cmd": 16], "02": ["cmd": 6], "19": ["cmd": 8, "key": 255]]],
            "sp2": ["actions": ["01": ["cmd": 17], "02": ["cmd": 6], "12": ["cmd": 0]]],
        ],
    ]]]]
    let v4WheelImport = try LegacyV4.decode(
        PropertyListSerialization.data(fromPropertyList: v4WheelArchive, format: .binary, options: 0)
    )
    try expect(v4WheelImport.omitted == 0, "Import the v4 shuttle scroll wheel mode without omissions")
    try expectScrollWheel(v4WheelImport.settings)
    let v4WheelReexport = try LegacyV4.encode(v4WheelImport.settings)
    try expect(v4WheelReexport.omitted == 0, "Export a complete wheel using the v4 mode selector")
    let v4WheelRoundTrip = try LegacyV4.decode(v4WheelReexport.data)
    try expectScrollWheel(v4WheelRoundTrip.settings)
    try expect(v4WheelRoundTrip.settings.bindings(for: .express, profileID: nil)[.jog(-1)].scrollLines == 1,
           "Preserve the discrete jog mapping alongside v4 wheel mode")
    let v5WheelRoundTrip = try roundTrip(v4WheelImport.settings, format: .v5)
    try expectScrollWheel(v5WheelRoundTrip.settings)
    var v4MixedWheel = v4WheelImport.settings
    v4MixedWheel.set(BindingAction(kind: .shortcut, shortcut: .arrow(1)), for: .shuttle(7), model: .express, profileID: nil)
    let v4MixedExport = try LegacyV4.encode(v4MixedWheel)
    let v4MixedReimport = try LegacyV4.decode(v4MixedExport.data).settings.bindings(for: .express, profileID: nil)
    try expect(v4MixedExport.omitted == 13, "Flag wheel zones converted to stepped scrolling in a mixed v4 ring")
    try expect(v4MixedReimport[.shuttle(7)].shortcut == .arrow(1), "Keep the custom shortcut in a mixed v4 ring")
    try expect(v4MixedReimport[.shuttle(6)].repeatsWhileHeld && !v4MixedReimport[.shuttle(6)].usesSmoothShuttleScroll,
           "Keep the scroll action with fixed repetition where v4 cannot encode the whole wheel mode")
}

func testV5WheelSettings() throws {
    let v5WheelDocument = Data(#"""
    {
        "MajorVersion": 1,
        "ProfilesPreferences": [{
            "DeviceModel": "shuttlexpress", "DeviceType": "shuttle", "Name": "default", "Actions": [
                {"MouseButton": "DeviceDialLeft", "ActionType": "scroll_up", "Repeat": 1, "DelayRepeat": 0, "StartDelay": 0},
                {"MouseButton": "DeviceJogWheelZone-1", "ActionType": "scroll_up", "Repeat": 1, "DelayRepeat": 0, "StartDelay": 0, "Toggle": true},
                {"MouseButton": "DeviceJogWheelZone-2", "ActionType": "same_as_lower_value"},
                {"MouseButton": "DeviceJogWheelZone0", "ActionType": "disabled"},
                {"MouseButton": "DeviceJogWheelZone1", "ActionType": "scroll_down", "Repeat": 1, "DelayRepeat": 0, "StartDelay": -1, "Toggle": true},
                {"MouseButton": "DeviceJogWheelZone2", "ActionType": "scroll_down", "Repeat": 1, "DelayRepeat": 100, "StartDelay": 0},
                {"MouseButton": "DeviceJogWheelZone3", "ActionType": "scroll_right", "Comment": "Pan", "UseShift": true},
                {"MouseButton": "DeviceJogWheelZone4", "ActionType": "scroll_down", "Repeat": 1, "DelayRepeat": 0, "StartDelay": 0, "Toggle": false}
            ]
        }]
    }
    """#.utf8)
    let v5WheelImport = try LegacyV5.decode(v5WheelDocument)
    let wheelBindings = v5WheelImport.settings.bindings(for: .express, profileID: nil)
    try expect(v5WheelImport.omitted == 0, "Read native v5 scroll and inheritance without omissions")
    try expect(wheelBindings[.shuttle(-1)].usesSmoothShuttleScroll, "Read untimed v5 scroll zones as a scroll wheel")
    try expect(wheelBindings[.shuttle(-2)] == wheelBindings[.shuttle(-1)], "Inherit v5 wheel mode from the lower detent")
    try expect(wheelBindings[.jog(-1)].kind == .scroll && !wheelBindings[.jog(-1)].usesSmoothShuttleScroll,
           "Wheel decoding does not make jog actions continuous")
    try expect(!wheelBindings[.shuttle(0)].isAssigned, "Keep an explicitly disabled center")
    try expect(!wheelBindings[.shuttle(1)].repeatsWhileHeld, "Preserve a once-only v5 scroll mapping")
    try expect(wheelBindings[.shuttle(4)].usesSmoothShuttleScroll, "The v5 context flag does not control scroll timing")
    try expect(wheelBindings[.shuttle(2)].repeatIntervalMilliseconds == 100 && !wheelBindings[.shuttle(2)].usesSmoothShuttleScroll,
           "Preserve an explicitly timed v5 scroll mapping")
    try expect(wheelBindings[.shuttle(3)].usesSmoothShuttleScroll && wheelBindings[.shuttle(3)].scrollDirection == .right &&
           wheelBindings[.shuttle(3)].modifierFlags == shift && wheelBindings[.shuttle(3)].note == "Pan",
           "Preserve wheel axis, modifiers, and description")
    let exportedMixedV5 = try roundTrip(v5WheelImport.settings, format: .v5).settings.bindings(for: .express, profileID: nil)
    try expect(exportedMixedV5[.shuttle(3)] == wheelBindings[.shuttle(3)], "Keep configurable v5 wheel settings on export")
    try expect(!exportedMixedV5[.shuttle(1)].repeatsWhileHeld && exportedMixedV5[.shuttle(4)].usesSmoothShuttleScroll,
           "Keep v5 one-shot scroll mappings separate from the wheel on export")
}

func expectScrollWheel(_ settings: MappingSettings, profileID: String? = nil) throws {
    for model in ShuttleModel.allCases {
        let device = settings.bindings(for: model, profileID: profileID)
        for position in (-7...7) where position != 0 {
            let control = ShuttleControl.shuttle(position)
            try expect(device[control].usesSmoothShuttleScroll, "Wheel mode activates every noncentral detent")
            try expect(device[control].scrollDirection == (position < 0 ? .up : .down), "Wheel mode keeps vertical directions")
        }
        try expect(!device[.shuttle(0)].isAssigned, "The center has no scroll action")
    }
}
