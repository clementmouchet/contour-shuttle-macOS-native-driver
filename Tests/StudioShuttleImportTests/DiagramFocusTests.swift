func testDiagramTurnFocus() throws {
    let plan = StudioShuttleImport(preset: try loadStockPreset(), model: .express)
    let clockwise = plan.focusedRow(for: .source(.heldClockwise))
    try expect(clockwise?.destination == .shuttleTransition(from: 0, to: 1), "The saved mapping retains the center departure")
    try expect(plan.focusedRow(for: .destination(.shuttle(1)))?.source == .heldClockwise,
               "Clicking the right ring selects the matching held turn")
    try expect(plan.focusedRow(for: .destination(.shuttle(-1)))?.source == .heldCounterclockwise,
               "Clicking the left ring selects the opposite held turn")
    try expect(plan.focusedRow(for: .destination(.jog(1)))?.source == .clockwise,
               "A jog hotspot selects ordinary rotation independently of the ring")
    try expect(plan.focusedRow(for: .destination(.shuttle(0))) == nil, "Returning to center has no linked diagram row")
}

func testDiagramSideFocus() throws {
    let preset = try loadStockPreset()
    let defaultPlan = StudioShuttleImport(preset: preset, model: .express)
    let leftButton = StudioShuttleImport.Focus.destination(.button(1))
    try expect(defaultPlan.focusedRow(for: leftButton)?.source == .lowerLeft, "The left hotspot uses the default lower action")

    let remapped = StudioShuttleImport(preset: preset, model: .express, xpressSides: [.left: .upperLeft])
    try expect(remapped.focusedRow(for: leftButton)?.source == .upperLeft, "Remapping updates the source linked to the same hotspot")
    try expect(remapped.focusedRow(for: .source(.lowerLeft)) == nil, "The omitted source does not focus another control")
    try expect(remapped.focusedRow(for: nil)?.id == remapped.rows.first?.id, "Opening the preview focuses its first mapping")
}
