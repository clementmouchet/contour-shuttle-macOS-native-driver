import Foundation

func testMergeDeviceMappings() throws {
    let current = MappingSettings(profiles: [
        AppProfile(id: premiereID.lowercased(), name: "Custom Premiere", devices: [
            ShuttleModel.express.rawValue: .editingDefaults,
            ShuttleModel.proV2.rawValue: DeviceBindings(),
        ]),
    ])
    let merge = SettingsMerge(current: current, incoming: profileOnly)
    try expect(merge.replacementCount == 1, "Only the matching app and device need replacement")
    try expect(merge.settings.profiles.count == 1, "Bundle identifier matching is case-insensitive")
    try expect(merge.settings.bindings(for: .express, profileID: premiereID) == .editingDefaults, "Keep other devices")
    try expect(merge.settings.bindings(for: .proV2, profileID: premiereID) == pro, "Replace imported device")
    try expect(merge.profileTargetChanges.isEmpty, "Bundle identifier casing does not rebind a profile")
}

func testImportRetargetsProfile() throws {
    var rebound = premiere
    rebound.name = "Rebound Editing Profile"
    rebound.targetBundleID = afterEffectsID
    let reboundBackup = try roundTrip(MappingSettings(profiles: [rebound]), format: .native).settings
    let restoreBinding = SettingsMerge(current: profileOnly, incoming: reboundBackup)
    try expect(restoreBinding.replacementCount == 0, "A target-only import preserves the existing device mappings")
    try expect(restoreBinding.profileTargetChanges == [
        .init(name: premiere.name, oldBundleID: premiereID, newBundleID: afterEffectsID),
    ], "A native backup preview identifies a changed target and keeps the existing profile name")
    try expect(restoreBinding.settings.profiles(for: afterEffectsID).map(\.id) == [premiereID], "Restore the application binding")
    for format in [SettingsFormat.v4, .v5] {
        let vendorSettings = try roundTrip(profileOnly, format: format).settings
        let vendorMerge = SettingsMerge(current: reboundBackup, incoming: vendorSettings)
        try expect(vendorMerge.profileTargetChanges == [
            .init(name: rebound.name, oldBundleID: afterEffectsID, newBundleID: premiereID),
        ], "An import for the original app discloses retargeting a rebound profile")
        try expect(vendorMerge.settings.profiles(for: premiereID).map(\.name) == [rebound.name],
               "Apply vendor mappings to the target application while keeping the profile name")
    }
}

func testAutomaticProfileSelection() throws {
    var preferred = extended
    let cycleOrder = preferred.profiles(for: premiereID).map(\.id)
    try expect(preferred.automaticProfile(for: premiereID.lowercased())?.id == premiereID,
           "Old settings keep their existing automatic profile")
    try expect(preferred.uniqueProfileName("premiere").caseInsensitiveCompare("premiere") != .orderedSame,
           "Another profile gets a distinct name regardless of case")
    try expect(preferred.setAutomaticProfile("ALT"), "Choose a different automatic profile using its stable ID")
    try expect(!preferred.setAutomaticProfile("ALT"), "Choosing the saved default again is a no-op")
    try expect(preferred.automaticProfile(for: premiereID, model: .proV2)?.id == "alt",
           "Use the explicit default on supported devices")
    try expect(preferred.profiles(for: premiereID).map(\.id) == cycleOrder,
           "Setting the automatic default preserves the next and previous cycle order")

    preferred.profiles[0].devices[ShuttleModel.express.rawValue] = pro
    try expect(preferred.automaticProfile(for: premiereID, model: .express)?.id == premiereID,
           "Use an available profile if the explicit default omits this model")
    try expect(preferred.automaticProfile(for: premiereID, model: .proV1) == nil,
           "Use the fallback mappings when no matching profile supports the model")
    try expect(preferred.automaticProfile(for: afterEffectsID) == nil, "An explicit default is scoped to its target app")
}

func testMergeAutomaticDefault() throws {
    let preferred = settingsWithPreferredProfile()
    let preferredBackup = try roundTrip(preferred, format: .native)
    try expect(preferredBackup.settings == preferred, "Native backups preserve explicit automatic defaults")
    let selectedDefault = preferredBackup.selecting(profileIDs: ["alt"], includeDefaults: false)
    var localDefault = extended
    localDefault.setAutomaticProfile(premiereID)
    let importedDefault = SettingsMerge(current: localDefault, incoming: selectedDefault.settings)
    try expect(importedDefault.settings.automaticProfile(for: premiereID)?.id == "alt",
           "Restoring a selected default replaces a different explicit default for the app")
    try expect(importedDefault.settings.profiles.filter { $0.isAutomaticDefault == true }.map(\.id) == ["alt"],
           "Keep one explicit default for the app after a merge")
    let importedLegacy = SettingsMerge(current: preferred, incoming: extended)
    try expect(importedLegacy.settings.automaticProfile(for: premiereID)?.id == "alt",
           "A backup without an explicit default leaves the local choice in place")
    let repeatedDefault = SettingsMerge(current: importedDefault.settings, incoming: selectedDefault.settings)
    try expect(repeatedDefault.settings == importedDefault.settings && repeatedDefault.replacementCount == 0,
           "Reimporting the same explicit default leaves settings unchanged and reports no replacements")
}

func testRebindAutomaticDefault() throws {
    let preferred = settingsWithPreferredProfile()
    var defaultsByApplication = preferred
    defaultsByApplication.profiles.append(AppProfile(
        id: afterEffectsID, name: "After Effects", devices: [:], isAutomaticDefault: true
    ))
    var retargetedDefault = preferred.profiles[1]
    retargetedDefault.targetBundleID = afterEffectsID.uppercased()
    retargetedDefault.isAutomaticDefault = nil
    let reboundDefault = SettingsMerge(current: defaultsByApplication, incoming: MappingSettings(profiles: [retargetedDefault]))
    try expect(reboundDefault.settings.automaticProfile(for: premiereID)?.id == premiereID,
           "Rebinding the old default restores the source app's fallback choice")
    try expect(reboundDefault.settings.automaticProfile(for: afterEffectsID)?.id == afterEffectsID,
           "Rebinding a profile without an explicit default preserves the destination app's choice")
    try expect(reboundDefault.settings.profile(withID: "alt")?.isAutomaticDefault == nil,
           "The old default flag does not follow a profile to a different app")

    retargetedDefault.isAutomaticDefault = true
    let reboundPreferred = SettingsMerge(current: defaultsByApplication, incoming: MappingSettings(profiles: [retargetedDefault]))
    try expect(reboundPreferred.settings.automaticProfile(for: afterEffectsID)?.id == "alt" && reboundPreferred.replacementCount == 1,
           "An explicitly preferred imported profile replaces the destination app's default regardless of bundle ID casing")
    try expect(reboundPreferred.settings.profile(withID: afterEffectsID)?.isAutomaticDefault == nil,
           "A new explicit default clears the previous choice for the destination application")
}

func testMergeMacroReplacement() throws {
    let conflictingMacros = SettingsMerge(
        current: MappingSettings(macros: [VendorMacro(id: macro.id, name: "Older macro", groups: [[]])]),
        incoming: MappingSettings(macros: [macro])
    )
    try expect(conflictingMacros.macroCount == 1 && conflictingMacros.replacementCount == 1, "Report macro replacement")
    try expect(conflictingMacros.settings.macros == [macro], "Refresh imported macro without duplicating it")
}

func testSelectiveImport() throws {
    let defaultMacro = VendorMacro(id: "default-macro", name: "Default", groups: macro.groups)
    let unusedMacro = VendorMacro(id: "unused-macro", name: "Unused", groups: macro.groups)
    var fallback = DeviceBindings()
    fallback[.button(1)] = BindingAction(kind: .macro, macroID: defaultMacro.id)
    var archive = extended
    archive.defaults = [ShuttleModel.express.rawValue: fallback]
    archive.macros = [macro, defaultMacro, unusedMacro]
    let importFile = LegacyImport(settings: archive, omitted: 2)
    let selectedImport = importFile.selecting(profileIDs: [premiereID], includeDefaults: false)
    try expect(selectedImport.settings.profiles == [extended.profiles[0]], "Select just one profile among profiles for the same app")
    try expect(selectedImport.settings.defaults.isEmpty, "Selected profiles leave the fallback mappings alone")
    try expect(selectedImport.settings.macros == [macro], "Carry the selected profile's macros")
    try expect(selectedImport.omitted == 2, "Keep the original file's omissions count")
    let withFallback = importFile.selecting(profileIDs: [premiereID], includeDefaults: true)
    try expect(withFallback.settings.defaults == archive.defaults, "Include fallback mappings when explicitly selected")
    try expect(withFallback.settings.macros == [macro, defaultMacro], "Carry the fallback mappings' macros too")
    let baseline = MappingSettings(defaults: archive.defaults, profiles: [extended.profiles[1]])
    let selectionMerge = SettingsMerge(current: baseline, incoming: selectedImport.settings)
    try expect(selectionMerge.settings.defaults == archive.defaults, "Merging selected profiles preserves fallback mappings")
    try expect(selectionMerge.settings.profile(withID: "alt") == extended.profiles[1], "Merging selected profiles preserves unselected profiles")
}

private func settingsWithPreferredProfile() -> MappingSettings {
    var settings = extended
    settings.setAutomaticProfile("alt")
    settings.profiles[0].devices[ShuttleModel.express.rawValue] = pro
    return settings
}
