import Foundation

private let buttonsOnly = ShuttleCombination(buttons: [3, 1])
private let withJog = ShuttleCombination(buttons: [2], wheel: .jog(1))
private let withZone = ShuttleCombination(buttons: [5, 2, 1], wheel: .shuttle(-6))
private let withTransition = ShuttleCombination(buttons: [3], wheel: .shuttleTransition(from: 7, to: 0))
private let textAction = BindingAction(kind: .typeText, text: "Combined")

func testCombinationKeysAndModelLimits() throws {
    let controls = [buttonsOnly, withJog, withZone, withTransition,
                    ShuttleCombination(buttons: Set(1...15), wheel: .shuttle(0))]
    for control in controls {
        let encoded = try JSONEncoder().encode(control)
        let decoded = try JSONDecoder().decode(ShuttleCombination.self, from: encoded)
        try expect(decoded == control && control.isValid(for: .proV2), "Round-trip \(control.title)")
    }
    let canonical = try JSONEncoder().encode(buttonsOnly)
    try expect(String(decoding: canonical, as: UTF8.self) == #""1+3""#, "Store button chords as a canonical unordered key")
    try expect(!ShuttleCombination(buttons: [5, 6]).isValid(for: .express), "Xpress has five buttons")
    try expect(!ShuttleCombination(buttons: [13, 14]).isValid(for: .proV1), "Original ShuttlePRO has 13 buttons")
    try expect(!ShuttleCombination(buttons: [1]).isValid(for: .proV2), "Single clicks already have a physical mapping")
    try expect(!ShuttleCombination(buttons: [1], wheel: .button(2)).isValid(for: .proV2), "Buttons cannot also serve as wheel inputs")
    try expect(!ShuttleCombination(buttons: [1], wheel: .shuttleTransition(from: 0, to: 0)).isValid(for: .proV2),
               "Transitions must change ring position")
}

func testDeletedCombinationTargetsLeaveInputsAvailable() throws {
    let target = AppProfile(id: "target", name: "Target", devices: [:])
    var settings = MappingSettings(profiles: [target], macros: [macro])
    settings.setCombinationAction(BindingAction(kind: .macro, macroID: macro.id), for: buttonsOnly, model: .express, profileID: nil)
    settings.setCombinationAction(BindingAction(kind: .switchProfile, profileTarget: target.id), for: withJog, model: .express, profileID: nil)
    settings.setCombinationAction(BindingAction(kind: .switchProfile, profileTarget: ""), for: withTransition, model: .express, profileID: nil)
    try expect(settings.activeCombinationActions(for: .express, profileID: nil).count == 3,
               "Register combinations with valid actions and references")

    settings.macros = nil
    settings.profiles.removeAll()
    try expect(Set(settings.activeCombinationActions(for: .express, profileID: nil).keys) == [withTransition],
               "A deleted target cannot consume member inputs, while Automatic Selection is still a valid action")
    try expect(settings.combinationActions(for: .express, profileID: nil).count == 3,
               "Keep saved rows visible for users to fix or remove")
}

func testCombinationProfileInheritanceAndReset() throws {
    let profile = AppProfile(id: "editor-profile", name: "Editor", devices: [:])
    var settings = MappingSettings(profiles: [profile])
    settings.setCombinationAction(textAction, for: buttonsOnly, model: .express, profileID: nil)
    settings.set(BindingAction(kind: .shortcut, shortcut: .arrow(1)), for: .button(4), model: .express, profileID: profile.id)
    try expect(settings.combinationActions(for: .express, profileID: profile.id)[buttonsOnly] == textAction,
               "An application profile follows All Applications")
    try expect(settings.profile(withID: profile.id)?.devices[ShuttleModel.express.rawValue]?.combinations == nil,
               "Materializing physical bindings does not copy global combination bindings")
    try expect(settings.combinationActions(for: .proV2, profileID: profile.id).isEmpty, "Combination settings are per device model")
    settings.setCombinationAction(BindingAction(), for: buttonsOnly, model: .express, profileID: profile.id)
    try expect(settings.combinationActions(for: .express, profileID: profile.id)[buttonsOnly]?.kind == ActionKind.none,
               "A local Unassigned entry masks the inherited action")
    settings.setCombinationAction(nil, for: buttonsOnly, model: .express, profileID: profile.id)
    try expect(settings.combinationActions(for: .express, profileID: profile.id)[buttonsOnly] == textAction,
               "Removing the local entry reveals the inherited action")
}

func testCombinationBackupRetainsOlderReadersAndMerges() throws {
    let profile = AppProfile(id: "editor-profile", name: "Editor", devices: [ShuttleModel.express.rawValue: DeviceBindings()])
    let older = MappingSettings(defaults: [ShuttleModel.express.rawValue: DeviceBindings()], profiles: [profile])
    var original = older
    original.setCombinationAction(textAction, for: buttonsOnly, model: .express, profileID: nil)
    original.setCombinationAction(textAction, for: withTransition, model: .express, profileID: profile.id)
    let encoded = try SettingsFormat.native.encode(original)
    let data = try JSONSerialization.jsonObject(with: encoded.data) as? [String: Any]
    try expect(data?["version"] as? Int == 1, "Additional combination keys keep native backups readable by earlier clients")
    let archived = try SettingsFormat.native.decode(encoded.data).settings
    try expect(archived == original, "Native backup preserves global and profile combination assignments")
    let merged = SettingsMerge(current: original, incoming: older)
    try expect(merged.settings == original && merged.replacementCount == 0,
               "Merging an older backup preserves local combination settings")
    var cleared = original
    cleared.setCombinationAction(nil, for: buttonsOnly, model: .express, profileID: nil)
    let newMerge = SettingsMerge(current: original, incoming: cleared)
    try expect(newMerge.settings.combinationActions(for: .express, profileID: nil).isEmpty,
               "An explicitly cleared combination map in a new backup replaces the imported model's old assignments")
}

func testCombinationProfileExportIncludesDependencies() throws {
    let a = AppProfile(id: "source", name: "Source", devices: [ShuttleModel.express.rawValue: DeviceBindings()])
    let b = AppProfile(id: "destination", name: "Destination", devices: [ShuttleModel.express.rawValue: DeviceBindings()])
    let m = VendorMacro(id: "combination-macro", name: "Switch target", groups: [[
        MacroStep(action: BindingAction(kind: .switchProfile, profileTarget: b.id))
    ]])
    var settings = MappingSettings(profiles: [a, b], macros: [m])
    settings.setCombinationAction(textAction, for: withJog, model: .express, profileID: nil)
    settings.setCombinationAction(BindingAction(kind: .macro, macroID: m.id), for: buttonsOnly, model: .express, profileID: a.id)
    settings.setCombinationAction(BindingAction(kind: .switchProfile, profileTarget: a.id),
                                  for: withZone, model: .express, profileID: b.id)
    let exported = settings.profileExportSettings(a.id, includeCombinationDependencies: true)
    try expect(Set(exported.profiles.map(\.id)) == [a.id, b.id] && exported.macros == [m],
               "Include a combination macro, its destination and a cyclic profile reference")
    let selected = LegacyImport(settings: settings).selecting(profileIDs: [a.id], includeDefaults: false).settings
    try expect(selected.profiles.map(\.id) == [a.id] && selected.defaults.isEmpty && selected.macros == [m],
               "Selective import respects chosen profiles and keeps their combination macros")
    try expect(selected.combinationActions(for: .express, profileID: a.id)[withJog] == textAction,
               "Selecting a profile without defaults snapshots its inherited combination")
    var restored = MappingSettings(profiles: [AppProfile(id: "DESTINATION", name: "Local", devices: b.devices)])
    restored.setCombinationAction(textAction, for: withTransition, model: .express, profileID: nil)
    let merged = SettingsMerge(current: restored, incoming: exported).settings
    try expect(merged.combinationActions(for: .express, profileID: a.id)[withJog] == textAction &&
               merged.combinationActions(for: .express, profileID: a.id)[withTransition] == nil,
               "A standalone profile snapshot carries source defaults without adopting unrelated destination defaults")
    try expect(merged.macros?.first?.groups.first?.first?.action.profileTarget == "DESTINATION",
               "Combination macro targets follow matching profile IDs when their casing differs")
}

func testCombinationValidationAndVendorOmissions() throws {
    var bindings = DeviceBindings()
    bindings[.button(4)] = BindingAction(kind: .shortcut, shortcut: .arrow(1))
    var settings = MappingSettings(defaults: [ShuttleModel.express.rawValue: bindings])
    settings.setCombinationAction(textAction, for: buttonsOnly, model: .express, profileID: nil)
    for format in [SettingsFormat.v4, .v5] {
        let export = try format.encode(settings)
        try expect(export.omitted == 1, "Report the mapping omitted by \(format.name)")
        let imported = try format.decode(export.data).settings
        try expect(imported.combinationActions(for: .express, profileID: nil).isEmpty &&
                   imported.bindings(for: .express, profileID: nil)[.button(4)].shortcut == bindings[.button(4)].shortcut,
                   "Keep the supported neighboring physical mapping when omitting a combination")
    }

    let invalid = Data(#"{"version":1,"mappings":{"defaults":{"express":{"actions":{},"combinations":{"1+15":{"kind":"none","scrollDirection":"down","scrollLines":3,"repeatsWhileHeld":true}}}},"profiles":[]}}"#.utf8)
    do {
        _ = try SettingsFormat.native.decode(invalid)
        try fail("Reject a button index unsupported by the archived device model")
    } catch SettingsFileError.invalidFormat {}
}
