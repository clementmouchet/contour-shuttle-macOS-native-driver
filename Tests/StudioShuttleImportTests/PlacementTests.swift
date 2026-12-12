private func placements(_ layout: StudioShuttleImport) throws -> [StudioControl: ShuttleControl] {
    try expect(Set(layout.rows.map(\.source)).count == layout.rows.count, "Create at most one placement per source control")
    return Dictionary(uniqueKeysWithValues: layout.rows.map { ($0.source, $0.destination) })
}

private let rotations: [StudioControl: ShuttleControl] = [
    .counterclockwise: .jog(-1), .clockwise: .jog(1),
    .heldCounterclockwise: .shuttleTransition(from: 0, to: -1),
    .heldClockwise: .shuttleTransition(from: 0, to: 1),
]
private let modelLayouts: [ShuttleModel: [StudioControl: ShuttleControl]] = [
    .express: [.topLeft: .button(2), .topMiddle: .button(3), .topRight: .button(4),
               .lowerLeft: .button(1), .lowerRight: .button(5)],
    .proV1: [.topLeft: .button(1), .topMiddle: .button(7), .topRight: .button(4),
             .upperLeft: .button(5), .upperRight: .button(9), .lowerLeft: .button(10),
             .lowerRight: .button(11), .dialPress: .button(6)],
    .proV2: [.topLeft: .button(1), .topMiddle: .button(7), .topRight: .button(4),
             .upperLeft: .button(5), .upperRight: .button(9), .lowerLeft: .button(14),
             .lowerRight: .button(15), .dialPress: .button(6)],
]

func testStockPlacement(for model: ShuttleModel) throws {
    let layout = StudioShuttleImport(preset: try loadStockPreset(), model: model)
    let expected = modelLayouts[model, default: [:]].merging(rotations) { current, _ in current }

    let actual = try placements(layout)
    try expect(actual == expected, "The stock layout preserves hand position for \(model.name)")
    try expect(Set(layout.rows.map(\.destination)).count == layout.rows.count, "Each destination has one action")
    try expect(layout.rows.allSatisfy { !$0.action.repeatsWhileHeld }, "Imported actions fire once per actuation")
    let omissions: Set<StudioControl> = model == .express ? [.upperLeft, .upperRight, .dialPress] : []
    try expect(Set(layout.issues.compactMap(\.control)) == omissions, "Report positions that lack a physical control")
}

func testXpressSideChoices() throws {
    let stock = try loadStockPreset()
    let preferred = StudioShuttleImport(preset: stock, model: .express,
                                        xpressSides: [.left: .upperLeft, .right: .upperRight])

    let actual = try placements(preferred)
    try expect(actual[.upperLeft] == .button(1) && actual[.upperRight] == .button(5),
               "Honor both explicit Xpress side choices")
    try expect(Set(preferred.issues.compactMap(\.control)) == [.lowerLeft, .lowerRight, .dialPress],
               "Report the displaced side actions and dial press")
}

func testXpressInvalidSideChoice() throws {
    let layout = StudioShuttleImport(preset: try loadStockPreset(), model: .express, xpressSides: [.left: .upperRight])

    let actual = try placements(layout)
    try expect(actual[.lowerLeft] == .button(1), "A left button cannot take a right-side choice")
}

func testSparseXpressPlacement() throws {
    let layout = StudioShuttleImport(preset: try loadSparsePreset(), model: .express)

    let actual = try placements(layout)
    try expect(actual == [.upperLeft: .button(1), .lowerRight: .button(5),
                          .dialPress: .button(3), .topRight: .button(4)],
               "When the preferred control is vacant, use the nearer side or center button")
    try expect(layout.issues.contains { $0.control == .upperRight }, "Report the displaced upper-right action")
    try expect(layout.issues.contains { $0.control == .topRight && $0.source == StudioGesture.doublePress.title },
               "Report the unsupported double-press gesture")
}
