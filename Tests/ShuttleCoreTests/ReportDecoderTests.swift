private func expectReport(
    _ bytes: [UInt8], _ decoder: inout ShuttleReportDecoder, _ expected: [ShuttleInput], _ context: String,
    file: String = #filePath, line: UInt = #line
) throws {
    let actual = bytes.withUnsafeBufferPointer { decoder.decode($0) }
    try expect(actual == expected, "\(context): expected \(expected), got \(actual)", file: file, line: line)
}

private func report(shuttle: Int8 = 0, jog: UInt8 = 0, padding: UInt8 = 0, buttons: UInt16 = 0) -> [UInt8] {
    [UInt8(bitPattern: shuttle), jog, padding, UInt8(truncatingIfNeeded: buttons), UInt8(buttons >> 8)]
}

func testInterleavedDeviceReports() throws {
    var express = ShuttleReportDecoder(model: .express)
    var pro = ShuttleReportDecoder(model: .proV2)
    var originalPro = ShuttleReportDecoder(model: .proV1)

    try expectReport([0, 255, 0, 0x11, 0x81], &express, [.button(1, pressed: true), .button(5, pressed: true)],
                     "Xpress starts its button range at bit 4 and establishes its jog origin")
    try expectReport([249, 64, 0, 1, 0xc0], &pro, [.button(1, pressed: true), .button(15, pressed: true), .shuttle(-7)],
                     "Pro has 15 buttons and a signed shuttle position")
    try expectReport([7, 255, 0, 1, 0xf0], &originalPro, [.button(1, pressed: true), .button(13, pressed: true), .shuttle(7)],
                     "Original Pro uses the same report and ignores button bits above 13")
    try expectReport([0, 0, 0, 0, 0], &originalPro,
                     [.button(1, pressed: false), .button(13, pressed: false), .jog(1), .shuttle(0)],
                     "Original Pro handles button release, jog wrap, and return to center")
    try expectReport([7, 0, 0, 0, 0], &express,
                     [.button(1, pressed: false), .button(5, pressed: false), .jog(1), .shuttle(7)],
                     "Xpress sees its own jog wrap and releases")
    try expectReport([0, 63, 0, 1, 0xc0], &pro, [.jog(-1), .shuttle(0)],
                     "Pro sees its own counter and return to center")
    try expectReport([0, 255, 0, 0, 0], &express, [.jog(-1), .shuttle(0)], "Reverse jog wrap")
}

func testMalformedReportsPreserveState() throws {
    var pro = ShuttleReportDecoder(model: .proV2)
    try expectReport([0, 63, 0, 1, 0xc0], &pro, [.button(1, pressed: true), .button(15, pressed: true)],
                     "The initial report establishes pressed buttons and the jog origin")
    try expectReport([0, 127, 0], &pro, [], "Short reports are ignored")
    try expectReport([8, 127, 0, 0, 0], &pro, [], "Invalid shuttle reports are ignored")
    try expectReport([0, 64, 0, 0, 0], &pro, [.button(1, pressed: false), .button(15, pressed: false), .jog(1)],
                     "Invalid reports leave valid decoder state intact")
    try expectReport([0, 64, 0, 0, 0], &pro, [], "Repeated reports produce no events")
}

func testReconnectJogOrigin() throws {
    var reconnected = ShuttleReportDecoder(model: .express)
    try expectReport([0, 42, 0, 0, 0], &reconnected, [], "A reconnected device establishes a new jog origin")
}

func testButtonReportBitLayouts() throws {
    // Use the documented bit positions independently of the decoder's model metadata.
    let buttonLayouts: [(ShuttleModel, ClosedRange<Int>)] = [(.express, 4...8), (.proV1, 0...12), (.proV2, 0...14)]
    for (model, buttonBits) in buttonLayouts {
        var decoder = ShuttleReportDecoder(model: model)
        for bit in 0..<16 {
            let button = bit - buttonBits.lowerBound + 1
            let press: [ShuttleInput] = buttonBits.contains(bit) ? [.button(button, pressed: true)] : []
            let release: [ShuttleInput] = buttonBits.contains(bit) ? [.button(button, pressed: false)] : []
            try expectReport(report(buttons: 1 << bit), &decoder, press, "\(model.name) bit \(bit) set")
            try expectReport(report(), &decoder, release, "\(model.name) bit \(bit) cleared")
        }
    }
}

func testMixedReportAndJogWrap() throws {
    var decoder = ShuttleReportDecoder(model: .proV2)
    try expectReport(report(shuttle: -8, jog: 7, buttons: 0x0001), &decoder, [], "Malformed report before the first valid input")
    try expectReport(report(shuttle: -3, jog: 250, buttons: 0x0006), &decoder,
                     [.button(2, pressed: true), .button(3, pressed: true), .shuttle(-3)],
                     "The first valid report can start with pressed buttons and a displaced ring")
    try expectReport(report(shuttle: 5, jog: 100, buttons: 0x0001) + [0], &decoder, [], "Overlong reports are ignored")
    try expectReport(report(shuttle: 5, jog: 4, buttons: 0x0005), &decoder,
                     [.button(1, pressed: true), .button(2, pressed: false), .jog(10), .shuttle(5)],
                     "Mixed input reports changed buttons, wrapped jog steps, and a skipped shuttle detent")
    try expectReport(report(shuttle: 5, jog: 4, padding: 0xff, buttons: 0x0005), &decoder, [], "Padding has no effect")
    try expectReport(report(shuttle: 5, jog: 250, buttons: 0x0005), &decoder, [.jog(-10)],
                     "Reverse wrap preserves the number of jog steps")
}

func testShuttleDetentsAndCenter() throws {
    var decoder = ShuttleReportDecoder(model: .proV1)
    for position in -7...7 {
        try expectReport(report(shuttle: Int8(position)), &decoder, [.shuttle(position)], "Shuttle detent \(position)")
    }
    try expectReport(report(), &decoder, [.shuttle(0)], "Returning from the extreme detent emits center")
    try expectReport(report(), &decoder, [], "A stationary ring does not emit center again")
}

func testSameModelIndependentState() throws {
    var first = ShuttleReportDecoder(model: .proV2)
    var second = ShuttleReportDecoder(model: .proV2)
    try expectReport(report(shuttle: 5, jog: 250, buttons: 0x0005), &first,
                     [.button(1, pressed: true), .button(3, pressed: true), .shuttle(5)],
                     "The first device starts with pressed buttons and a displaced ring")
    try expectReport(report(jog: 4, buttons: 0x0005), &second, [.button(1, pressed: true), .button(3, pressed: true)],
                     "A second device of the same model starts with independent input state")
    try expectReport(report(shuttle: 5, jog: 249, buttons: 0x0005), &first, [.jog(-1)],
                     "Receiving the second device's report does not change the first device's state")
}
