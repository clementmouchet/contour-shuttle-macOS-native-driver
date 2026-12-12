import Foundation

func testProfileRoundTrips() throws {
    for format in SettingsFormat.allCases {
        let restored = try roundTrip(profileOnly, format: format)
        let controls = restored.settings.bindings(for: .proV2, profileID: premiereID.lowercased())
        try expect(restored.omitted == 0, "Recognized bindings survive \(format.name)")
        try expect(restored.settings.defaults.isEmpty, "A single profile export leaves fallback mappings alone")
        try expect(restored.settings.profiles.count == 1, "Profile count round-trips")
        try expect(controls[.shuttle(7)].repeatIntervalMilliseconds == 33, "Retain repeat interval")
        try expect(controls[.jog(-1)].note == "Previous frame", "Retain description")
        try expect(controls[negativeReturn].shortcut?.keyCode == 40, "Retain directional return to center")
        try expect(controls[.button(1)].repeatInterval(for: .button(1)) == 22, "Retain fixed-rate button repetition")
        try expect(controls[.button(2)].repeatInterval(for: .button(2)) == 1, "Retain fastest button repetition")
        try expect(controls[.button(3)].repeatInterval(for: .button(3)) == nil, "Untimed buttons still fire once")
        try expect(controls[.button(15)].holdsShortcut, "Retain held shortcut on physical button 15")
        try expect(controls[.button(15)].repeatInterval(for: .button(15)) == nil, "A held key needs no repeat timer")
    }

    let native = try roundTrip(profileOnly, format: .native)
    try expect(native.settings == profileOnly, "Native backup preserves exact settings")
}

func testOriginalShuttleProCompatibility() throws {
    var originalPro = DeviceBindings()
    originalPro[.button(13)] = pro[.button(3)]
    var bothProModels = premiere
    bothProModels.devices[ShuttleModel.proV1.rawValue] = originalPro
    let bothProSettings = MappingSettings(profiles: [bothProModels])
    for format in [SettingsFormat.native, .v4] {
        let restored = try roundTrip(bothProSettings, format: format).settings
        try expect(restored.bindings(for: .proV1, profileID: premiereID)[.button(13)].shortcut == pro[.button(3)].shortcut,
               "Keep the original ShuttlePRO profile in \(format.name)")
        try expect(restored.bindings(for: .proV2, profileID: premiereID)[.button(15)].holdsShortcut,
               "Keep the Pro v2 profile independent in \(format.name)")
    }

    let v5BothProModels = try SettingsFormat.v5.encode(bothProSettings)
    let v5SupportedModels = try SettingsFormat.v5.decode(v5BothProModels.data)
    try expect(v5BothProModels.omitted == 1, "Report v1-specific v5 export omissions")
    try expect(v5SupportedModels.settings.profiles.first?.devices.keys.sorted() == [ShuttleModel.proV2.rawValue],
           "Do not export the original ShuttlePRO profile as Pro v2")
    try expect(!v5SupportedModels.settings.bindings(for: .proV2, profileID: premiereID)[.button(13)].isAssigned,
           "Export never merges v1 mappings into v2")
}

func testNonadjacentTransitions() throws {
    let jump = ShuttleControl.shuttleTransition(from: -3, to: 0)
    let reverseJump = ShuttleControl.shuttleTransition(from: 0, to: -3)
    var jumpSettings = MappingSettings()
    jumpSettings.set(pro[negativeReturn], for: jump, model: .express, profileID: nil)
    for format in [SettingsFormat.native, .v5] {
        let restored = try roundTrip(jumpSettings, format: format).settings
        let bindings = restored.bindings(for: .express, profileID: nil)
        try expect(bindings[jump].shortcut?.keyCode == 40, "A direct jump to center survives \(format.name)")
        try expect(!bindings[reverseJump].isAssigned && !bindings[.shuttle(0)].isAssigned,
               "Reverse and position mappings remain independent")
        try expect(!restored.bindings(for: .proV2, profileID: nil)[jump].isAssigned, "Device mappings remain independent")
    }
    let v4Jump = try SettingsFormat.v4.encode(jumpSettings)
    try expect(v4Jump.omitted == 1, "v4 export reports the nonadjacent transition")
}

func testOldActionBackups() throws {
    let oldAction = try JSONDecoder().decode(
        BindingAction.self,
        from: Data(#"{"kind":"none","scrollDirection":"down","scrollLines":3,"repeatsWhileHeld":true}"#.utf8)
    )
    try expect(oldAction.note == nil && oldAction.repeatIntervalMilliseconds == nil && oldAction.smoothShuttleScroll == nil,
           "Previously saved mappings decode")
}

func testStoredDefaults() throws {
    let existingDefaults = MappingSettings(defaults: [
        ShuttleModel.express.rawValue: pro,
        ShuttleModel.proV2.rawValue: DeviceBindings(),
    ])
    let restoredDefaults = try roundTrip(existingDefaults, format: .native).settings
    try expect(restoredDefaults.bindings(for: .express, profileID: nil) == pro, "Preserve saved shortcut defaults")
    try expect(restoredDefaults.bindings(for: .proV2, profileID: nil) == DeviceBindings(), "Preserve explicitly empty defaults")
}

func testActionAndMacroRoundTrips() throws {
    for format in SettingsFormat.allCases {
        let restored = try roundTrip(extended, format: format).settings
        let profiles = restored.profiles(for: premiereID)
        try expect(profiles.count == 2, "Keep profiles targeting the same application in \(format.name)")
        let buttons = restored.bindings(for: .proV2, profileID: profiles.first { $0.name == "Premiere" }?.id)
        try expect(buttons[.button(1)].applicationPath == "/Applications/Test.app", "Retain application target in \(format.name)")
        try expect(buttons[.button(2)].mouseAction == .rightClick, "Retain native mouse action")
        try expect(buttons[.button(2)].modifierFlags == shift, "Retain mouse modifier")
        try expect(buttons[.button(3)].systemAction == .volumeDown, "Retain system control")
        try expect(buttons[.button(4)].text == "Line 1\nLine 2", "Retain typed text")
        try expect(buttons[.button(5)].modifierFlags == option, "Retain modifier-only action")
        try expect(buttons[.button(6)].kind == .switchProfile, "Retain switch-profile action")
        let restoredMacro = restored.macros?.first { $0.id == buttons[.button(7)].macroID }
        try expect(restoredMacro?.groups.count == 2, "Retain per-activation macro groups")
        try expect(restoredMacro?.groups.first?.first?.action.text == "Tool 🧭", "Retain macro text action")
        try expect(restoredMacro?.groups.first?.last?.delayMilliseconds == 75, "Retain inter-step delay")
    }
}

func testSystemActionCompatibility() throws {
    let control = ShuttleControl.button(1)
    for systemAction in SystemAction.allCases where !systemAction.canRepeat && systemAction != .eject {
        let action = BindingAction(kind: .system, repeatIntervalMilliseconds: 100, systemAction: systemAction)
        try expect(action.repeatInterval(for: control) == nil, "\(systemAction.title) fires once even with a saved repeat interval")

        var bindings = DeviceBindings()
        bindings[control] = action
        let settings = MappingSettings(defaults: [ShuttleModel.proV2.rawValue: bindings])
        let restored = try roundTrip(settings, format: .native).settings
        try expectEqual(restored, settings, "Retain \(systemAction.title) in native backups")

        for format in [SettingsFormat.v4, .v5] {
            let encoded = try format.encode(settings)
            try expectEqual(encoded.omitted, 1, "Report \(systemAction.title) as unsupported in \(format.name)")
        }
    }
}

func testBackupExtensionsAndMalformedData() throws {
    for format in SettingsFormat.allCases {
        let url = URL(fileURLWithPath: "Backup.\(format.rawValue.uppercased())")
        let detectedFormat = try SettingsFormat(url: url)
        try expect(detectedFormat == format, "Recognize uppercase extensions for \(format.name)")
        do {
            _ = try format.decode(Data("invalid".utf8))
            try fail("Malformed \(format.name) must be rejected")
        } catch SettingsFileError.invalidFormat {}
    }
    do {
        _ = try SettingsFormat(url: URL(fileURLWithPath: "Backup.json"))
        try fail("An unrelated extension must be rejected")
    } catch SettingsFileError.unknownExtension {}
}

func testUnsupportedBackupVersions() throws {
    let futureBackups: [(SettingsFormat, Data)] = [
        (.native, Data(#"{"version":2,"mappings":{"defaults":{},"profiles":[]}}"#.utf8)),
        (.v4, try PropertyListSerialization.data(
            fromPropertyList: ["settings": ["version": 4, "apps": []]], format: .binary, options: 0
        )),
        (.v5, Data(#"{"MajorVersion":2,"ProfilesPreferences":[]}"#.utf8)),
    ]
    for (format, data) in futureBackups {
        do {
            _ = try format.decode(data)
            try fail("An unsupported file version must be rejected in \(format.name)")
        } catch SettingsFileError.invalidFormat {}
    }
}

func testEmptyVendorArchives() throws {
    let emptyVendorBackups: [(SettingsFormat, Data)] = [
        (.v4, try PropertyListSerialization.data(
            fromPropertyList: ["settings": ["version": 3, "apps": []]], format: .binary, options: 0
        )),
        (.v5, Data(#"{"MajorVersion":1,"ProfilesPreferences":[]}"#.utf8)),
    ]
    for (format, data) in emptyVendorBackups {
        do {
            _ = try format.decode(data)
            try fail("A vendor archive without settings must be rejected in \(format.name)")
        } catch SettingsFileError.noSupportedMappings {}
    }
}
