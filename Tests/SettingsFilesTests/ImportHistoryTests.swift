func testUndoAndRedoImport() throws {
    let history = SettingsHistory()
    let imported = MappingSettings(
        defaults: [ShuttleModel.express.rawValue: .editingDefaults], profiles: [premiere], macros: [macro]
    )
    var settings = imported
    history.record("Import Settings", from: MappingSettings(), to: imported) { settings = $0 }
    try history.undo()
    try expect(settings == MappingSettings(), "Undo restores defaults, profiles, and macros together")
    try history.redo()
    try expect(settings == imported, "Redo restores an entire import")
}
