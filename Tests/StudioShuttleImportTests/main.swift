let modelTests: [(String, () throws -> Void)] = ShuttleModel.allCases.flatMap { model in
    [
        ("Places stock controls on \(model.name)", { try testStockPlacement(for: model) }),
        ("Builds stock settings for \(model.name)", { try testStockSettings(for: model) }),
    ]
}

runTests("Studio Shuttle import", modelTests + [
    ("Honors both Xpress side choices", testXpressSideChoices),
    ("Rejects a choice from the opposite side", testXpressInvalidSideChoice),
    ("Fits a sparse profile to Xpress controls", testSparseXpressPlacement),
    ("Keeps referenced macros in a scoped import", testSparseImportSettings),
    ("Preserves existing application defaults on merge", testPreservesExistingProfile),
    ("Links source turns to the jog and ring hotspots", testDiagramTurnFocus),
    ("Keeps diagram focus on the chosen side assignment", testDiagramSideFocus),
])
