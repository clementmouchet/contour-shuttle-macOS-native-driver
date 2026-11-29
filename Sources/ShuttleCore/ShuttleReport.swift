enum ShuttleModel: String, CaseIterable, Identifiable, Codable {
    case express
    case proV2

    static let vendorID = 0x0b33

    var id: Self { self }

    var name: String {
        switch self {
        case .express: "ShuttleXpress"
        case .proV2: "ShuttlePRO v2"
        }
    }

    var productID: Int {
        switch self {
        case .express: 0x0020
        case .proV2: 0x0030
        }
    }

    var buttonCount: Int {
        switch self {
        case .express: 5
        case .proV2: 15
        }
    }

    // On the Xpress, physical button 1 starts at HID button usage 5.
    var firstButtonBit: Int { self == .express ? 4 : 0 }
}

struct ShuttleDevice: Identifiable, Hashable, Codable {
    let id: UInt64
    let model: ShuttleModel
}

enum ShuttleInput: Equatable {
    case button(Int, pressed: Bool)
    case jog(Int)
    case shuttle(Int)
}

struct ShuttleReportDecoder {
    static let reportLength = 5

    let model: ShuttleModel
    private var previousButtons: UInt16 = 0
    private var previousJog: UInt8?
    private var previousShuttle = 0

    init(model: ShuttleModel) {
        self.model = model
    }

    mutating func decode(_ report: UnsafeBufferPointer<UInt8>) -> [ShuttleInput] {
        guard report.count == Self.reportLength else { return [] }

        // Both devices use an unnumbered report. Byte 2 is padding.
        let shuttle = Int(Int8(bitPattern: report[0]))
        guard (-7...7).contains(shuttle) else { return [] }
        let jog = report[1]
        let buttons = UInt16(report[3]) | (UInt16(report[4]) << 8)
        let changedButtons = buttons ^ previousButtons
        var events: [ShuttleInput] = []

        for index in 0..<model.buttonCount {
            let mask = UInt16(1) << (model.firstButtonBit + index)
            if changedButtons & mask != 0 {
                events.append(.button(index + 1, pressed: buttons & mask != 0))
            }
        }

        // The first report establishes the origin of the wrapping jog counter.
        if let previousJog, jog != previousJog {
            events.append(.jog(Int(Int8(bitPattern: jog &- previousJog))))
        }
        if shuttle != previousShuttle {
            events.append(.shuttle(shuttle))
        }

        previousButtons = buttons
        previousJog = jog
        previousShuttle = shuttle
        return events
    }
}
