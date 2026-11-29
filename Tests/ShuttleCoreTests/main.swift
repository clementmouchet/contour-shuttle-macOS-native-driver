func decode(_ decoder: inout ShuttleReportDecoder, _ bytes: [UInt8]) -> [ShuttleInput] {
    bytes.withUnsafeBufferPointer { decoder.decode($0) }
}

func expect(_ actual: [ShuttleInput], _ expected: [ShuttleInput], _ context: String) {
    precondition(actual == expected, "\(context): expected \(expected), got \(actual)")
}

var express = ShuttleReportDecoder(model: .express)
var pro = ShuttleReportDecoder(model: .proV2)

expect(decode(&express, [0, 255, 0, 0x11, 0x81]), [.button(1, pressed: true), .button(5, pressed: true)],
       "Xpress starts its button range at bit 4 and establishes its jog origin")
expect(decode(&pro, [249, 64, 0, 1, 0xc0]), [.button(1, pressed: true), .button(15, pressed: true), .shuttle(-7)],
       "Pro has 15 buttons and a signed shuttle position")
expect(decode(&express, [7, 0, 0, 0, 0]), [.button(1, pressed: false), .button(5, pressed: false), .jog(1), .shuttle(7)],
       "Xpress sees its own jog wrap and releases")
expect(decode(&pro, [0, 63, 0, 1, 0xc0]), [.jog(-1), .shuttle(0)],
       "Pro sees its own counter and return to center")
expect(decode(&express, [0, 255, 0, 0, 0]), [.jog(-1), .shuttle(0)], "Reverse jog wrap")
expect(decode(&pro, [0, 127, 0]), [], "Short reports are ignored")
expect(decode(&pro, [8, 127, 0, 0, 0]), [], "Invalid shuttle reports are ignored")
expect(decode(&pro, [0, 64, 0, 0, 0]), [.button(1, pressed: false), .button(15, pressed: false), .jog(1)],
       "Invalid reports leave valid decoder state intact")
expect(decode(&pro, [0, 64, 0, 0, 0]), [], "Repeated reports produce no events")

var reconnected = ShuttleReportDecoder(model: .express)
expect(decode(&reconnected, [0, 42, 0, 0, 0]), [], "A reconnected device establishes a new jog origin")

print("Shuttle report tests passed")
