func testStockSettings(for model: ShuttleModel) throws {
    let layout = StudioShuttleImport(preset: try loadStockPreset(), model: model)
    let settings = layout.makeSettings(name: "Studio test", applicationBundleID: nil)
    try expect(settings.profiles.count == 1, "Create one profile for the selected device")

    let profile = settings.profiles[0]
    guard let bindings = profile.devices[model.rawValue] else {
        try fail("Create bindings for \(model.name)")
    }
    try expect(settings.defaults.isEmpty && profile.devices.count == 1, "Leave the app's default device bindings unchanged")
    try expect(profile.name == "Studio test" && profile.bundleID.isEmpty && settings.macros == nil,
               "Create an unscoped profile with no macros")
    try expect(bindings[.jog(-1)].systemAction == .volumeDown && bindings[.jog(1)].systemAction == .volumeUp,
               "Preserve the two jog volume actions")
    try expect(!bindings[.shuttle(0)].isAssigned && !bindings[.shuttle(-1)].isAssigned && !bindings[.shuttle(1)].isAssigned,
               "Use transitions rather than held shuttle positions for the dial's rotation")

    func ringActions(_ positions: [Int]) -> [SystemAction] {
        zip(positions, positions.dropFirst()).flatMap { from, to in
            ShuttleMovement(from: from, to: to).crossedControls.compactMap { bindings[$0].systemAction }
        }
    }

    try expect(ringActions([0, 1, 4, 1, 0]) == [.volumeUp], "Clockwise tilt fires once on departure")
    try expect(ringActions([0, -4, 0]) == [.volumeDown], "An outward jump fires once and the return is silent")
}

func testSparseImportSettings() throws {
    let sparse = try loadSparsePreset()
    let layout = StudioShuttleImport(preset: sparse, model: .express)
    let settings = layout.makeSettings(name: "Sparse", applicationBundleID: "com.apple.FinalCut")
    let unscoped = layout.makeSettings(name: "Sparse", applicationBundleID: nil)
    let retainedMacro = layout.rows.first { $0.source == .topRight }?.action.macroID

    try expect(retainedMacro != nil && sparse.macros.count == 3 && settings.macros?.map(\.id) == [retainedMacro].compactMap { $0 },
               "Only keep the macro referenced by the supported normal press")
    try expect(settings.profiles.count == 1 && unscoped.profiles.count == 1, "Build one profile for each scope")
    let profile = settings.profiles[0]
    try expect(profile.bundleID == "com.apple.FinalCut", "Bind the imported profile to the selected application")
    try expect(profile.id != unscoped.profiles[0].id, "Use different IDs for scoped and unscoped imports")
    try expect(!settings.bindings(for: .express, profileID: profile.id)[.jog(1)].isAssigned,
               "Do not add a jog action when the source preset omits it")
}

func testPreservesExistingProfile() throws {
    let layout = StudioShuttleImport(preset: try loadSparsePreset(), model: .express)
    let imported = layout.makeSettings(name: "Sparse", applicationBundleID: "com.apple.FinalCut")
    let existing = AppProfile(id: "existing", name: "Existing", devices: [ShuttleModel.express.rawValue: .editingDefaults],
                              targetBundleID: "com.apple.FinalCut", isAutomaticDefault: true)
    let current = MappingSettings(defaults: [ShuttleModel.express.rawValue: .editingDefaults], profiles: [existing])

    let merged = SettingsMerge(current: current, incoming: imported)

    try expect(merged.replacementCount == 0 && merged.settings.defaults == current.defaults,
               "Add the imported profile without replacing mappings")
    try expect(merged.settings.automaticProfile(for: "com.apple.FinalCut", model: .express) == existing,
               "Keep the application's existing automatic profile")
    try expect(merged.settings.profiles.count == 2 && merged.settings.macros == imported.macros,
               "Add the imported profile and its retained macros")
}
