import Foundation

private final class ScheduledSteps {
    private(set) var pending: [DispatchWorkItem] = []
    private(set) var delays: [Int] = []

    func enqueue(_ delay: Int, _ work: DispatchWorkItem) {
        delays.append(delay)
        pending.append(work)
    }

    func deliverNext() {
        if !pending.isEmpty { pending.removeFirst().perform() }
    }

    func deliverAll() {
        while !pending.isEmpty { deliverNext() }
    }
}

private func text(_ value: String) -> BindingAction {
    BindingAction(kind: .typeText, text: value)
}

func testMacroDelayAndRepeatOrder() throws {
    let scheduled = ScheduledSteps()
    let runner = ShuttleMacroRunner(enqueue: scheduled.enqueue)
    let wait = BindingAction()
    let repeated = BindingAction(kind: .typeText, legacyRepeatCount: 3, legacyRepeatDelay: 90, text: "repeat")
    let website = BindingAction(kind: .openWebsite, legacyRepeatCount: 3, websiteAddress: "https://example.com/")
    let macro = VendorMacro(id: "sequence", name: "Sequence", groups: [[
        MacroStep(action: wait, delayMilliseconds: 14),
        MacroStep(action: repeated, delayMilliseconds: 25),
        MacroStep(action: website, delayMilliseconds: 50),
    ]])
    var delivered: [BindingAction] = []

    runner.run(macro, on: 1, canPerform: { _ in true }) { action in
        delivered.append(action)
        return true
    }
    try expect(delivered.isEmpty && scheduled.delays == [14], "Wait until the queued callback for the first step")

    scheduled.deliverAll()
    try expect(scheduled.delays == [14, 25, 30, 30, 50], "Use per-step waits and divide a repeat's total delay across its iterations")
    try expect(delivered == [wait, repeated, repeated, repeated, website], "Keep the step order and run one-shot actions just once")
}

func testMacroDelayBounds() throws {
    let scheduled = ScheduledSteps()
    let runner = ShuttleMacroRunner(enqueue: scheduled.enqueue)
    let macro = VendorMacro(id: "delays", name: "Delays", groups: [[
        MacroStep(action: text("first"), delayMilliseconds: -30),
        MacroStep(action: text("second"), delayMilliseconds: Int.max),
    ]])
    runner.run(macro, on: 1, canPerform: { _ in true }, performStep: { _ in true })
    scheduled.deliverAll()
    try expect(scheduled.delays == [0, Int(Int32.max)], "Bound untrusted legacy delays before dispatch conversion")
}

func testGroupRotationIsPerMacroAndDevice() throws {
    let scheduled = ScheduledSteps()
    let runner = ShuttleMacroRunner(enqueue: scheduled.enqueue)
    let macro = VendorMacro(id: "cycle", name: "Cycle", groups: [[MacroStep(action: text("one"))], [], [MacroStep(action: text("three"))]])
    let alternate = VendorMacro(id: "other", name: "Other", groups: [[MacroStep(action: text("other"))]])
    var delivered: [String] = []
    func run(_ macro: VendorMacro, on id: UInt64) {
        runner.run(macro, on: id, canPerform: { _ in true }) { action in
            if let value = action.text { delivered.append("\(id):\(value)") }
            return true
        }
        scheduled.deliverAll()
    }

    run(macro, on: 1)
    run(macro, on: 2)
    run(alternate, on: 1)
    run(macro, on: 1)
    run(macro, on: 1)
    run(macro, on: 1)
    try expect(delivered == ["1:one", "2:one", "1:other", "1:three", "1:one"],
               "Cycle independently, advance past an empty group, and wrap after the final group")

    runner.cancelAll()
    run(macro, on: 1)
    try expect(delivered.count == 5, "Global output cancellation preserves the group's position")
    runner.resetGroups(on: 1)
    run(macro, on: 1)
    run(macro, on: 2)
    try expect(delivered == ["1:one", "2:one", "1:other", "1:three", "1:one", "1:one"],
               "Reset a disconnected device without resetting another device's next group")
    runner.resetGroups()
    run(macro, on: 2)
    try expect(delivered.last == "2:one", "Reset all group positions after mappings change")
}

func testInvalidGroupLeavesExistingPlaybackAndCycleInPlace() throws {
    let scheduled = ScheduledSteps()
    let runner = ShuttleMacroRunner(enqueue: scheduled.enqueue)
    let valid = VendorMacro(id: "valid", name: "Valid", groups: [[MacroStep(action: text("queued"))]])
    let restricted = VendorMacro(id: "restricted", name: "Restricted", groups: [
        [MacroStep(action: text("first")), MacroStep(action: text("blocked"))], [MacroStep(action: text("alternate"))],
    ])
    let recursive = VendorMacro(id: "recursive", name: "Recursive", groups: [[
        MacroStep(action: BindingAction(kind: .macro, macroID: valid.id)),
    ]])
    var delivered: [String] = []
    let perform: (BindingAction) -> Bool = { action in
        if let value = action.text { delivered.append(value) }
        return true
    }

    runner.run(valid, on: 1, canPerform: { _ in true }, performStep: perform)
    runner.run(restricted, on: 1, canPerform: { $0.text != "blocked" }, performStep: perform)
    runner.run(recursive, on: 1, canPerform: { _ in true }, performStep: perform)
    scheduled.deliverAll()
    try expect(delivered == ["queued"], "Reject an invalid group before posting or replacing an existing run")

    runner.run(restricted, on: 1, canPerform: { _ in true }, performStep: perform)
    scheduled.deliverAll()
    try expect(delivered == ["queued", "first", "blocked"], "A rejected group does not advance the cycle")
}

func testReplacementAndCancellationAreScopedToDevice() throws {
    let scheduled = ScheduledSteps()
    let runner = ShuttleMacroRunner(enqueue: scheduled.enqueue)
    var delivered: [String] = []
    func run(_ name: String, on device: UInt64) {
        let macro = VendorMacro(id: name, name: name, groups: [[MacroStep(action: text(name))]])
        runner.run(macro, on: device, canPerform: { _ in true }) { action in
            if let value = action.text { delivered.append(value) }
            return true
        }
    }

    run("stale", on: 1)
    run("other", on: 2)
    run("replacement", on: 1)
    try expect(scheduled.pending.map(\.isCancelled) == [true, false, false], "Replacing a macro cancels only that device's prior steps")
    scheduled.deliverAll()
    try expect(delivered == ["other", "replacement"], "Stale queued work never posts")

    run("cancel device", on: 1)
    run("keep other", on: 2)
    runner.cancel(on: 1)
    scheduled.deliverAll()
    try expect(delivered == ["other", "replacement", "keep other"], "A device cancellation leaves other devices active")

    run("cancel all first", on: 1)
    run("cancel all second", on: 2)
    runner.cancelAll()
    scheduled.deliverAll()
    try expect(delivered.count == 3, "Global cancellation ignores all already queued callbacks")
}

func testLosingOutputTargetStopsTheRemainingSteps() throws {
    let scheduled = ScheduledSteps()
    let runner = ShuttleMacroRunner(enqueue: scheduled.enqueue)
    let macro = VendorMacro(id: "target", name: "Target", groups: [[
        MacroStep(action: text("before")), MacroStep(action: BindingAction(), delayMilliseconds: 20),
        MacroStep(action: text("after")),
    ]])
    var targetIsCurrent = true
    var delivered: [String] = []
    runner.run(macro, on: 1, canPerform: { _ in true }) { action in
        guard targetIsCurrent else { return false }
        if let value = action.text { delivered.append(value) }
        return true
    }

    scheduled.deliverNext()
    targetIsCurrent = false
    scheduled.deliverAll()
    try expect(delivered == ["before"] && scheduled.delays == [0, 20],
               "A stale target stops playback even when the pending step only waits")
}

func testReplacementDuringCallbackDoesNotResumeTheOldRun() throws {
    for oldContinuation in [false, true] {
        let scheduled = ScheduledSteps()
        let runner = ShuttleMacroRunner(enqueue: scheduled.enqueue)
        let original = VendorMacro(id: "original", name: "Original", groups: [[
            MacroStep(action: text("old first")), MacroStep(action: text("old second")),
        ]])
        let replacement = VendorMacro(id: "replacement", name: "Replacement", groups: [[MacroStep(action: text("new"))]])
        var delivered: [String] = []
        runner.run(original, on: 1, canPerform: { _ in true }) { action in
            if let value = action.text { delivered.append(value) }
            runner.run(replacement, on: 1, canPerform: { _ in true }) { action in
                if let value = action.text { delivered.append(value) }
                return true
            }
            return oldContinuation
        }
        scheduled.deliverAll()
        try expect(delivered == ["old first", "new"], "A callback can replace playback without cancelling the replacement or resuming the old run")
    }
}
