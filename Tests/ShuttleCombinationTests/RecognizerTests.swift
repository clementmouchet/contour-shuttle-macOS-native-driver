private typealias Recognizer = ShuttleCombinationRecognizer

private func report(_ buttons: Set<Int>, _ changes: ShuttleInput...) -> ShuttleInputReport {
    ShuttleInputReport(buttons: buttons, inputs: changes)
}

func testAtomicButtonReports() throws {
    var recognizer = Recognizer()
    let time = ContinuousClock().now
    let short = ShuttleCombination(buttons: [1, 2])
    let longer = ShuttleCombination(buttons: [1, 2, 5])
    let configured: Set = [short, longer]
    let both = report([1, 2, 5], .button(1, pressed: true), .button(2, pressed: true), .button(5, pressed: true))
    let outputs = recognizer.receive(both, ringPosition: 0, configured: configured, at: time)
    try expect(outputs == [.combination(longer)], "A single report must not be mistaken for intermediate button sets")
    let partialRelease = report([1, 5], .button(2, pressed: false))
    try expect(recognizer.receive(partialRelease, ringPosition: 0, configured: configured, at: time).isEmpty,
               "Do not post member releases as standalone actions")
}

func testOverlapWindowAndStandaloneFallback() throws {
    var recognizer = Recognizer()
    let time = ContinuousClock().now
    let short = ShuttleCombination(buttons: [1, 2])
    let longer = ShuttleCombination(buttons: [1, 2, 5])
    let configured: Set = [short, longer]
    let pressLeft = report([1], .button(1, pressed: true))
    let release = report([], .button(1, pressed: false))
    try expect(recognizer.receive(pressLeft, ringPosition: 0, configured: configured, at: time).isEmpty,
               "Wait on a member press")
    try expect(recognizer.receive(release, ringPosition: 0, configured: configured, at: time) == [.tap(1)],
               "An unmatched member returns one standalone tap")
    let unrelatedPress = report([3], .button(3, pressed: true))
    try expect(recognizer.receive(unrelatedPress, ringPosition: 0, configured: configured, at: time) == [.button(3, pressed: true)],
               "A button outside combination mappings still starts its action immediately")
    let unrelatedRelease = report([], .button(3, pressed: false))
    try expect(recognizer.receive(unrelatedRelease, ringPosition: 0, configured: configured, at: time) == [.button(3, pressed: false)],
               "The existing hold path still receives its release")

    let pair = report([1, 2], .button(1, pressed: true), .button(2, pressed: true))
    try expect(recognizer.receive(pair, ringPosition: 0, configured: configured, at: time).isEmpty,
               "An overlapping short match waits briefly")
    try expect(recognizer.advance(to: time.advanced(by: .milliseconds(119))).isEmpty, "No action before the overlap deadline")
    let triple = report([1, 2, 5], .button(5, pressed: true))
    let withinWindow = time.advanced(by: .milliseconds(119))
    try expect(recognizer.receive(triple, ringPosition: 0, configured: configured, at: withinWindow) == [.combination(longer)],
               "The longer chord replaces the pending short one")
    try expect(recognizer.advance(to: time.advanced(by: .seconds(1))).isEmpty, "The superseded chord is no longer scheduled")

    recognizer = Recognizer()
    _ = recognizer.receive(pair, ringPosition: 0, configured: configured, at: time)
    let deadline = time.advanced(by: Recognizer.overlapWindow)
    try expect(recognizer.advance(to: deadline) == [.combination(short)], "The shorter chord runs once on timeout")
    try expect(recognizer.receive(triple, ringPosition: 0, configured: configured, at: deadline).isEmpty,
               "The longer chord cannot also fire after the shorter one has committed")
}

func testJogAndRingCombinationsOverridePendingButtons() throws {
    var recognizer = Recognizer()
    let time = ContinuousClock().now
    let short = ShuttleCombination(buttons: [1, 2])
    let withJog = ShuttleCombination(buttons: [1, 2, 5], wheel: .jog(-1))
    let configured: Set = [short, withJog]
    let pair = report([1, 2], .button(1, pressed: true), .button(2, pressed: true))
    try expect(recognizer.receive(pair, ringPosition: 0, configured: configured, at: time).isEmpty,
               "A button action must wait when a larger wheel combination is possible")
    try expect(recognizer.advance(to: time.advanced(by: .seconds(3))).isEmpty,
               "The user can pause before using the wheel")
    let reportWithJog = report([1, 2, 5], .button(5, pressed: true), .jog(-4))
    try expect(recognizer.receive(reportWithJog, ringPosition: 0, configured: configured, at: time) == [.jog(-4, combination: withJog)],
               "Use the final held set and preserve all accumulated jog detents")
    let heldTurn = report([1, 2, 5], .jog(-1))
    try expect(recognizer.receive(heldTurn, ringPosition: 0, configured: configured, at: time) == [.jog(-1, combination: withJog)],
               "Already consumed buttons can modify another jog detent while held")
    let release = report([], .button(1, pressed: false), .button(2, pressed: false), .button(5, pressed: false))
    try expect(recognizer.receive(release, ringPosition: 0, configured: configured, at: time).isEmpty,
               "Release does not run the suppressed button action")
}

func testRingZonesAndRealReturnToCenter() throws {
    var recognizer = Recognizer()
    let time = ContinuousClock().now
    let zone = ShuttleCombination(buttons: [1], wheel: .shuttle(4))
    let center = ShuttleCombination(buttons: [1], wheel: .shuttle(0))
    let returnToCenter = ShuttleCombination(buttons: [1], wheel: .shuttleTransition(from: 4, to: 0))
    let configured: Set = [zone, center, returnToCenter]
    let engage = report([1], .button(1, pressed: true), .shuttle(4))
    let entering = ShuttleMovement(from: 0, to: 4)
    try expect(recognizer.receive(engage, ringPosition: 0, configured: configured, at: time)
               == [.ring(4, movement: entering, transitions: [], zone: zone)],
               "A ring zone can consume a button held in the same report")
    try expect(recognizer.receive(report([1]), ringPosition: 4, configured: configured, at: time).isEmpty,
               "A stationary ring does not restart the zone")
    let release = report([], .button(1, pressed: false))
    try expect(recognizer.receive(release, ringPosition: 4, configured: configured, at: time)
               == [.ring(4, movement: nil, transitions: [], zone: nil)],
               "Releasing a member while deflected switches away from the active zone")
    try expect(recognizer.receive(report([1], .button(1, pressed: true)), ringPosition: 4, configured: configured, at: time)
               == [.ring(4, movement: nil, transitions: [], zone: zone)],
               "A new chord can select a zone while the ring stays deflected")
    let recenter = ShuttleMovement(from: 4, to: 0)
    try expect(recognizer.receive(report([1], .shuttle(0)), ringPosition: 4, configured: configured, at: time)
               == [.ring(0, movement: recenter, transitions: [returnToCenter], zone: center)],
               "A real reported center transition and its destination zone can both run")
    try expect(recognizer.receive(release, ringPosition: 0, configured: configured, at: time).isEmpty,
               "Releasing the button after center does not run the center action again")
}

func testExactRingTransitionsAndCrossedOrder() throws {
    let time = ContinuousClock().now
    let first = ShuttleCombination(buttons: [5], wheel: .shuttleTransition(from: 0, to: 1))
    let second = ShuttleCombination(buttons: [5], wheel: .shuttleTransition(from: 1, to: 2))
    let exact = ShuttleCombination(buttons: [5], wheel: .shuttleTransition(from: 0, to: 2))
    let input = report([5], .button(5, pressed: true), .shuttle(2))
    let movement = ShuttleMovement(from: 0, to: 2)
    var recognizer = Recognizer()
    try expect(recognizer.receive(input, ringPosition: 0, configured: [first, second], at: time)
               == [.ring(2, movement: movement, transitions: [first, second], zone: nil)],
               "A skipped detent runs configured crossed transitions in physical order")
    recognizer = Recognizer()
    try expect(recognizer.receive(input, ringPosition: 0, configured: [first, second, exact], at: time)
               == [.ring(2, movement: movement, transitions: [exact], zone: nil)],
               "An exact transition takes precedence over the crossed transitions")
}

func testStaleHeldButtonsDoNotRunInNewContext() throws {
    let time = ContinuousClock().now
    let withJog = ShuttleCombination(buttons: [1], wheel: .jog(1))
    let configured: Set = [withJog]
    var recognizer = Recognizer()
    var otherDevice = Recognizer()
    let stale = report([1], .jog(1))
    try expect(otherDevice.receive(stale, ringPosition: 0, configured: configured, at: time) == [.jog(1, combination: nil)],
               "A button held before reconnect or context reset cannot start a new combination")
    let active = report([1], .button(1, pressed: true), .jog(1))
    try expect(recognizer.receive(active, ringPosition: 0, configured: configured, at: time) == [.jog(1, combination: withJog)],
               "A fresh press on a different device works independently")
}

func testDecodedButtonSnapshotForAllModels() throws {
    let layouts: [(ShuttleModel, UInt16, Set<Int>)] = [
        (.express, 0x0110, [1, 5]),
        (.proV1, 0x1001, [1, 13]),
        (.proV2, 0x4001, [1, 15]),
    ]
    for (model, mask, buttons) in layouts {
        var decoder = ShuttleReportDecoder(model: model)
        let start: [UInt8] = [0, 254, 0, 0, 0]
        _ = start.withUnsafeBufferPointer { decoder.decodeReport($0) }
        let mixed: [UInt8] = [3, 1, 0, UInt8(truncatingIfNeeded: mask), UInt8(mask >> 8)]
        let decoded = mixed.withUnsafeBufferPointer { decoder.decodeReport($0) }
        let presses = buttons.sorted().map { ShuttleInput.button($0, pressed: true) }
        try expect(decoded == ShuttleInputReport(buttons: buttons, inputs: presses + [.jog(3), .shuttle(3)]),
                   "The atomic report preserves all button and wheel changes on \(model.name)")
    }
}
