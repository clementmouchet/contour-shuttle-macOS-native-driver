func decode(_ decoder: inout ShuttleReportDecoder, _ bytes: [UInt8]) -> [ShuttleInput] {
    bytes.withUnsafeBufferPointer { decoder.decode($0) }
}

func expect(_ actual: [ShuttleInput], _ expected: [ShuttleInput], _ context: String) {
    precondition(actual == expected, "\(context): expected \(expected), got \(actual)")
}

var express = ShuttleReportDecoder(model: .express)
var pro = ShuttleReportDecoder(model: .proV2)
var originalPro = ShuttleReportDecoder(model: .proV1)

for (vendorID, productID) in [(0x0b33, 0x0010), (0x0b33, 0x0011), (0x05f3, 0x0240)] {
    precondition(ShuttleModel(vendorID: vendorID, productID: productID) == .proV1)
}
precondition(ShuttleModel(vendorID: 0x0b33, productID: 0x0240) == nil)
precondition(ShuttleModel(vendorID: 0x05f3, productID: 0x0030) == nil)

expect(decode(&express, [0, 255, 0, 0x11, 0x81]), [.button(1, pressed: true), .button(5, pressed: true)],
       "Xpress starts its button range at bit 4 and establishes its jog origin")
expect(decode(&pro, [249, 64, 0, 1, 0xc0]), [.button(1, pressed: true), .button(15, pressed: true), .shuttle(-7)],
       "Pro has 15 buttons and a signed shuttle position")
expect(decode(&originalPro, [7, 255, 0, 1, 0xf0]), [.button(1, pressed: true), .button(13, pressed: true), .shuttle(7)],
       "Original Pro uses the same report and ignores button bits above 13")
expect(decode(&originalPro, [0, 0, 0, 0, 0]), [.button(1, pressed: false), .button(13, pressed: false), .jog(1), .shuttle(0)],
       "Original Pro handles button release, jog wrap, and return to center")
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
