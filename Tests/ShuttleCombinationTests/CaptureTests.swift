func testCaptureWaitsForTheLastRingMovement() throws {
    var capture = ShuttleCombinationCapture()
    capture.receive(.init(buttons: [2], inputs: [.button(2, pressed: true)]), ringPosition: 0)
    capture.receive(.init(buttons: [2], inputs: [.shuttle(1)]), ringPosition: 0)
    capture.receive(.init(buttons: [2], inputs: [.shuttle(5)]), ringPosition: 1)
    try expect(capture.combination == nil, "Moving through the first detents does not finish the recording")
    capture.receive(.init(buttons: [], inputs: [.button(2, pressed: false)]), ringPosition: 5)
    try expect(capture.combination == ShuttleCombination(buttons: [2], wheel: .shuttleTransition(from: 1, to: 5)),
               "Releasing a member confirms the selected detent or transition")
}

func testCaptureRecordsCenterJogAndButtonSets() throws {
    var center = ShuttleCombinationCapture()
    center.receive(.init(buttons: [4], inputs: [.button(4, pressed: true)]), ringPosition: 5)
    center.receive(.init(buttons: [4], inputs: [.shuttle(0)]), ringPosition: 5)
    center.receive(.init(buttons: [], inputs: [.button(4, pressed: false)]), ringPosition: 0)
    try expect(center.combination == ShuttleCombination(buttons: [4], wheel: .shuttleTransition(from: 5, to: 0)),
               "Center is a real captured ring destination")

    var jog = ShuttleCombinationCapture()
    jog.receive(.init(buttons: [2], inputs: [.jog(2)]), ringPosition: 0)
    try expect(jog.combination == nil, "An old hold cannot be recorded")
    jog.receive(.init(buttons: [], inputs: [.button(2, pressed: false)]), ringPosition: 0)
    jog.receive(.init(buttons: [2, 5], inputs: [.button(2, pressed: true), .button(5, pressed: true), .jog(-3)]), ringPosition: 0)
    try expect(jog.combination == ShuttleCombination(buttons: [2, 5], wheel: .jog(-1)),
               "A jog direction finishes recording with all held modifiers")

    var chord = ShuttleCombinationCapture()
    chord.receive(.init(buttons: [1, 2, 5], inputs: [.button(1, pressed: true), .button(2, pressed: true), .button(5, pressed: true)]),
                  ringPosition: 0)
    try expect(chord.combination == nil, "Give the user time to press all chord buttons")
    chord.receive(.init(buttons: [1, 5], inputs: [.button(2, pressed: false)]), ringPosition: 0)
    try expect(chord.combination == ShuttleCombination(buttons: [1, 2, 5]), "Record the full chord on member release")
}
