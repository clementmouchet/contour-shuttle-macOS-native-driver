import Foundation

func testPreviewControls() throws {
    var bindings = DeviceBindings.editingDefaults
    bindings[.button(2)] = BindingAction(note: "  Mark In  ")
    bindings[.button(3)] = BindingAction(note: "\n ")
    bindings[.button(4)] = BindingAction(kind: .scroll, scrollDirection: .up)

    let preview = DiagramPreview(model: .express, bindings: bindings, combinations: [:])
    try expect(preview.buttons.map(\.id) == (1...5).map { .control(.button($0)) },
               "Show every physical button on the selected model")
    try expect(preview.buttons[0].caption == String(localized: "Unassigned") && preview.buttons[2].note == nil,
               "Show Unassigned even when a button has no description or only whitespace")
    try expect(preview.buttons[1].caption == "Mark In" && preview.buttons[3].caption == bindings[.button(4)].summary,
               "Prefer authored descriptions and fall back to assignment summaries")
    try expect(preview.wheel.map(\.id) == ([.jog(-1), .jog(1)] + (-7...7).map(ShuttleControl.shuttle)).map { .control($0) },
               "Show both jog directions and all fifteen shuttle positions including Center")
}

func testPreviewTransitionsAndCombinations() throws {
    let transition = ShuttleControl.shuttleTransition(from: -5, to: 3)
    let describedTransition = ShuttleControl.shuttleTransition(from: 5, to: 0)
    let omittedTransition = ShuttleControl.shuttleTransition(from: 4, to: 5)
    let shortcut = BindingAction(kind: .shortcut, shortcut: .arrow(1))
    var bindings = DeviceBindings()
    bindings[transition] = shortcut
    bindings[describedTransition] = BindingAction(note: "Reset scrub speed")
    bindings[omittedTransition] = BindingAction(note: " ")

    let buttonCombination = ShuttleCombination(buttons: [2, 3])
    let wheelCombination = ShuttleCombination(buttons: [4], wheel: transition)
    let proCombination = ShuttleCombination(buttons: [1, 15])
    let invalidCombination = ShuttleCombination(buttons: [4])
    let preview = DiagramPreview(model: .express, bindings: bindings, combinations: [
        invalidCombination: shortcut, proCombination: shortcut, wheelCombination: shortcut,
        buttonCombination: BindingAction(),
    ])

    try expect(preview.wheel.suffix(2).map(\.id) == [.control(transition), .control(describedTransition)],
               "Include configured and described transitions without adding empty transitions")
    try expect(preview.combinations.map(\.id) == [.combination(buttonCombination), .combination(wheelCombination)],
               "Keep all configured combinations for this model, including disabled mappings and actions without notes")
    try expect(preview.combinations.last?.assignment == shortcut.summary, "Show the combination's assigned shortcut")
}

func testPreviewLiveControls() throws {
    let movement = ShuttleMovement(from: 3, to: 0)
    let transition = ShuttleControl.shuttleTransition(from: 1, to: 0)
    var bindings = DeviceBindings.editingDefaults
    bindings[movement.control] = BindingAction(note: "Return to Center")
    bindings[transition] = BindingAction(note: "Cross Right 1")
    let preview = DiagramPreview(model: .proV2, bindings: bindings, combinations: [:])
    let entries = preview.buttons + preview.wheel

    try expect(entries.allSatisfy { !$0.isLive(in: [DeviceActivity()]) }, "An idle shuttle does not highlight Center")

    let held = DeviceActivity(buttons: [14], shuttlePosition: 3, jogDirection: -1)
    let heldIDs = Set(entries.filter { $0.isLive(in: [held]) }.map(\.id))
    try expect(heldIDs == [.control(.button(14)), .control(.jog(-1)), .control(.shuttle(3))],
               "Highlight only the pressed button, active jog direction, and exact ring detent")

    let returned = DeviceActivity(shuttleMovement: movement, shuttleTransitions: [movement.control, transition])
    let returnedIDs = Set(entries.filter { $0.isLive(in: [returned]) }.map(\.id))
    try expect(returnedIDs == [.control(.shuttle(0)), .control(movement.control), .control(transition)],
               "A return to Center highlights it and both direct and crossed transition entries")
}

func testPreviewLiveCombinationsUseOneDevice() throws {
    let chord = ShuttleCombination(buttons: [3, 14])
    let buttonAndRing = ShuttleCombination(buttons: [14], wheel: .shuttle(2))
    let scroll = BindingAction.shuttleScroll(direction: .down)
    let preview = DiagramPreview(model: .proV2, bindings: DeviceBindings(),
                                 combinations: [chord: scroll, buttonAndRing: scroll])

    let split = [DeviceActivity(buttons: [14]), DeviceActivity(buttons: [3], shuttlePosition: 2)]
    try expect(preview.combinations.allSatisfy { !$0.isLive(in: split) },
               "Activity from separate shuttles does not make a matching held set or wheel input")

    let matching = [DeviceActivity(buttons: [3, 14], shuttlePosition: 2), DeviceActivity(buttons: [14], shuttlePosition: 2)]
    try expect(preview.combinations.allSatisfy { $0.isLive(in: matching) },
               "Highlight an exact button chord and an exact held set with a matching wheel input")
    let first = matching[0]
    let singleDeviceIDs = preview.combinations.filter { $0.isLive(in: [first]) }.map(\.id)
    try expect(singleDeviceIDs == [.combination(chord)], "An extra held key prevents a wheel combination from matching")
}

func testPreviewFollowsNewLiveRows() throws {
    let movement = ShuttleMovement(from: 2, to: 5)
    let nearestCrossing = ShuttleControl.shuttleTransition(from: 4, to: 5)
    let earlierCrossing = ShuttleControl.shuttleTransition(from: 1, to: 2)
    let detent = DiagramPreview.Entry.ID.control(.shuttle(5))
    let direct = DiagramPreview.Entry.ID.control(movement.control)
    let crossed = DiagramPreview.Entry.ID.control(nearestCrossing)
    let jog = DiagramPreview.Entry.ID.control(.jog(-1))
    let chord = ShuttleCombination(buttons: [14], wheel: .shuttle(5))
    let scroll = BindingAction.shuttleScroll(direction: .down)

    var bindings = DeviceBindings.editingDefaults
    for transition in [movement.control, nearestCrossing, earlierCrossing] { bindings[transition] = scroll }
    let preview = DiagramPreview(model: .proV2, bindings: bindings, combinations: [chord: scroll])
    var activity = DeviceActivity(buttons: [14], shuttlePosition: 5, shuttleMovement: movement,
                                  shuttleTransitions: [movement.control, nearestCrossing, earlierCrossing])
    func liveRows() -> (wheel: [DiagramPreview.Entry.ID], combinations: [DiagramPreview.Entry.ID]) {
        preview.liveScrollOrders(activities: [activity], activeCombinations: [chord])
    }

    let movementOrder = liveRows().wheel
    try expect(movementOrder == [direct, crossed, .control(earlierCrossing)],
               "Follow the current movement and its nearest crossing before older crossings")
    try expect(liveRows().combinations == [.combination(chord)],
               "Follow the combined detent in the Combinations column")

    activity.jogDirection = -1
    let jogOrder = liveRows().wheel
    try expect(DiagramPreview.liveScrollTarget(previous: movementOrder, current: jogOrder) == jog,
               "Reveal a new jog turn while the ring is still active")
    activity = DeviceActivity(shuttlePosition: 5)
    try expect(DiagramPreview.liveScrollTarget(previous: jogOrder, current: liveRows().wheel) == detent,
               "Follow the standalone detent after the button is released")
    activity = DeviceActivity()
    try expect(DiagramPreview.liveScrollTarget(previous: [detent], current: liveRows().wheel) == nil,
               "Leave the scroll position in place when the controls go idle")
}

func testPreviewWheelCombinationPrecedence() throws {
    let movement = ShuttleMovement(from: 1, to: 2)
    let jog = ShuttleCombination(buttons: [14], wheel: .jog(-1))
    let ring = ShuttleCombination(buttons: [14], wheel: .shuttle(2))
    let transition = ShuttleCombination(buttons: [14], wheel: movement.control)
    let disabled = ShuttleCombination(buttons: [15], wheel: .jog(-1))
    let scroll = BindingAction.shuttleScroll(direction: .down)
    var bindings = DeviceBindings.editingDefaults
    bindings[movement.control] = scroll
    let preview = DiagramPreview(model: .proV2, bindings: bindings, combinations: [
        jog: scroll, ring: scroll, transition: scroll, disabled: BindingAction(),
    ])
    let active: Set<ShuttleCombination> = [jog, ring, transition]
    let combined = DeviceActivity(buttons: [14], shuttlePosition: 2, jogDirection: -1,
                                  shuttleMovement: movement, shuttleTransitions: [movement.control])
    let live = preview.liveScrollOrders(activities: [combined], activeCombinations: active)
    try expect(live.wheel.isEmpty && Set(live.combinations) == Set(active.map { .combination($0) }),
               "A live jog, detent, or transition combination owns its matching row")

    let independentJog = DeviceActivity(jogDirection: -1)
    let twoDevices = preview.liveScrollOrders(activities: [combined, independentJog], activeCombinations: active)
    try expect(twoDevices.wheel == [.control(.jog(-1))],
               "A matching combination on one device does not hide the other device's standalone input")

    let disabledJog = DeviceActivity(buttons: [15], jogDirection: -1)
    let fallback = preview.liveScrollOrders(activities: [disabledJog], activeCombinations: active)
    try expect(fallback.wheel == [.control(.jog(-1))] && fallback.combinations.isEmpty,
               "Disabled combinations leave the standalone input active")
}

func testPreviewSelectionFollowsPressedButtons() throws {
    let first = DiagramPreview.Entry.ID.control(.button(1))
    let second = DiagramPreview.Entry.ID.control(.button(2))
    let third = DiagramPreview.Entry.ID.control(.button(3))
    let manual = DiagramPreview.Entry.ID.control(.jog(1))
    var previous: [DiagramPreview.Entry.ID] = []
    var selected: DiagramPreview.Entry.ID? = manual

    func update(_ current: [DiagramPreview.Entry.ID]) {
        selected = DiagramPreview.liveSelection(previous: previous, current: current, selected: selected)
        previous = current
    }

    update([])
    try expect(selected == manual, "An idle snapshot preserves a manual selection")
    update([first])
    try expect(selected == first, "A pressed button replaces the manual selection")
    update([first, second])
    try expect(selected == second, "A newly pressed button takes selection from a still-held button")
    update([first, second, third])
    try expect(selected == third, "Selection keeps following new presses")
    update([first, third])
    try expect(selected == third, "Releasing an unrelated button keeps the active selection")
    update([first])
    try expect(selected == first, "Releasing the selected button falls back to a still-held button")
    update([])
    try expect(selected == nil, "Releasing the last button clears the hardware selection")
}

func testPreviewSelectionFollowsMomentaryWheelInput() throws {
    let jogAndButton = ShuttleCombination(buttons: [14], wheel: .jog(-1))
    let scroll = BindingAction.shuttleScroll(direction: .down)
    let preview = DiagramPreview(model: .proV2, bindings: DeviceBindings(), combinations: [jogAndButton: scroll])
    let detent = DiagramPreview.Entry.ID.control(.shuttle(4))
    var previous: [DiagramPreview.Entry.ID] = []
    var selected: DiagramPreview.Entry.ID?

    func update(_ activity: DeviceActivity) {
        let rows = preview.liveScrollOrders(activities: [activity], activeCombinations: [jogAndButton])
        let current = rows.combinations + rows.wheel
        selected = DiagramPreview.liveSelection(previous: previous, current: current, selected: selected)
        previous = current
    }

    update(DeviceActivity(shuttlePosition: 4))
    try expect(selected == detent, "A held ring detent becomes selected")
    update(DeviceActivity(buttons: [14], shuttlePosition: 4, jogDirection: -1))
    try expect(selected == .combination(jogAndButton), "A jog combination selects its combination row")
    update(DeviceActivity(buttons: [14], shuttlePosition: 4))
    try expect(selected == detent, "An expired jog input releases its selection while the ring remains held")
    update(DeviceActivity(shuttleMovement: ShuttleMovement(from: 4, to: 0)))
    try expect(selected == .control(.shuttle(0)), "Returning the ring to Center is a momentary selection")
    update(DeviceActivity())
    try expect(selected == nil, "The momentary Center selection clears once the wheel is idle")
}
