import CoreGraphics
import Foundation

func contourFixtureTests(_ paths: [String]) -> [(String, () throws -> Void)] {
    guard !paths.isEmpty else { return [] }
    guard (3...5).contains(paths.count) else {
        return [("Contour fixture arguments", {
            try fail("Pass After Effects v4, Premiere v4 and full v5 export, then optionally default v4 and factory v5 files")
        })]
    }
    var tests: [(String, () throws -> Void)] = [
        ("After Effects v4 fixture", { try testAfterEffectsV4(paths[0]) }),
        ("Premiere v4 fixture", { try testPremiereV4(paths[1]) }),
        ("Full v5 fixture", { try testFullV5(paths[2]) }),
    ]
    if paths.count >= 4 {
        tests.append(("Default v4 fixture", { try testDefaultV4(paths[3]) }))
    }
    if paths.count >= 5 {
        tests.append(("Factory v5 fixture", { try testFactoryV5(paths[4]) }))
    }
    return tests
}

private func decodeContourFixture(_ path: String) throws -> LegacyImport {
    let url = URL(fileURLWithPath: path)
    return try SettingsFormat(url: url).decode(Data(contentsOf: url))
}

private func testAfterEffectsV4(_ path: String) throws {
    let aeFast = try decodeContourFixture(path)
    let aeExpress = aeFast.settings.bindings(for: .express, profileID: afterEffectsID)[.shuttle(7)]
    try expect(aeExpress.shortcut?.keyCode == 124, "After Effects v4 fast Xpress right shuttle")
    try expect(aeExpress.shortcut?.modifiers == CGEventFlags([.maskCommand, .maskShift]).rawValue, "After Effects v4 modifiers")
    try expect(aeExpress.repeatIntervalMilliseconds == 33, "After Effects v4 fast timing")
}

private func testPremiereV4(_ path: String) throws {
    let premiere = try decodeContourFixture(path)
    try expectPremiereTransitions(premiere, models: [.express, .proV1, .proV2])
    try expect(premiere.settings.bindings(for: .proV2, profileID: premiereID)[.button(13)].kind == .switchProfile,
           "Import v4 Premiere profile switch")
}

private func testFullV5(_ path: String) throws {
    let v5 = try decodeContourFixture(path)
    try expectPremiereTransitions(v5, models: [.express, .proV2])
    let v5AE = v5.settings.bindings(for: .proV2, profileID: afterEffectsID)
    try expect(Set(v5.settings.profiles.map { $0.bundleID.lowercased() }).count == 67,
           "Import all distinct v5 bundle identifiers")
    try expect(v5.settings.profiles.count == 73, "Retain alternate v5 profiles")
    try expect(v5.settings.macros?.count == 20, "Import all 20 supplied vendor macros")
    let global = v5.settings.bindings(for: .proV2, profileID: nil)
    try expect(global[.button(1)].applicationURL?.lastPathComponent == "Safari.app", "Import vendor .app launch")
    try expect(global[.button(10)].systemAction == .volumeDown, "Import vendor volume control")
    try expect(global[.button(13)].systemAction == .brightnessUp, "Import vendor brightness control")
    try expect(v5AE[.button(1)].holdsShortcut, "Retain custom AE Pro v2 held key")
    try expect(v5AE[.shuttle(7)].repeatIntervalMilliseconds == 100, "Convert v5 repeat rate to interval")
    try expect(!global[.shuttle(1)].isAssigned && !global[.shuttle(-7)].isAssigned, "Keep explicitly disabled v5 fallback zones")
    try expectScrollWheel(v5.settings, profileID: "com.google.Chrome")
    let restored = try roundTrip(v5.settings, format: .v5)
    try expect(restored.settings.profiles.count == v5.settings.profiles.count, "Full v5 export round-trips profiles")
    let savedV5AE = restored.settings.bindings(for: .proV2, profileID: afterEffectsID)
    try expect(savedV5AE[.shuttle(7)] == v5AE[.shuttle(7)], "Round-trip v5 repeat timing and source values")
}

private func expectPremiereTransitions(_ result: LegacyImport, models: [ShuttleModel]) throws {
    for model in models {
        let bindings = result.settings.bindings(for: model, profileID: premiereID)
        try expect(bindings[negativeReturn].shortcut?.keyCode == 40, "Premiere K on negative return")
        try expect(bindings[positiveReturn].shortcut?.keyCode == 40, "Premiere K on positive return")
        try expect(bindings[.shuttleTransition(from: 0, to: 1)].shortcut?.keyCode == 37, "Premiere L turning right")
        try expect(bindings[.shuttleTransition(from: 0, to: -1)].shortcut?.keyCode == 38, "Premiere J turning left")
    }
}

private func testDefaultV4(_ path: String) throws {
    let defaults = try LegacyV4.decode(Data(contentsOf: URL(fileURLWithPath: path)))
    try expectScrollWheel(defaults.settings)
}

private func testFactoryV5(_ path: String) throws {
    let factory = try LegacyV5.decode(Data(contentsOf: URL(fileURLWithPath: path)))
    try expectScrollWheel(factory.settings, profileID: "com.google.Chrome")
    try expectScrollWheel(factory.settings)
}
