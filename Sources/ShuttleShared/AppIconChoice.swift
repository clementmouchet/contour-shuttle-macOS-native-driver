import AppKit

enum AppIconChoice: String, CaseIterable {
    case automatic, proV2, proV1, express, expressAlternate

    var title: String {
        switch self {
        case .automatic: String(localized: "Match Connected Devices")
        case .proV2: ShuttleModel.proV2.name
        case .proV1: ShuttleModel.proV1.name
        case .express: ShuttleModel.express.name
        case .expressAlternate: String(localized: "ShuttleXpress (Alternate)")
        }
    }

    func resolved(for devices: [ShuttleDevice]) -> Self {
        guard self == .automatic else { return self }
        switch Self.connectedModel(for: devices) {
        case .proV2: return .proV2
        case .proV1: return .proV1
        case .express: return .express
        }
    }

    static func connectedModel(for devices: [ShuttleDevice]) -> ShuttleModel {
        if devices.contains(where: { $0.model == .proV2 }) { return .proV2 }
        if devices.contains(where: { $0.model == .proV1 }) { return .proV1 }
        return devices.contains(where: { $0.model == .express }) ? .express : .proV2
    }

    var image: NSImage? {
        switch self {
        case .automatic, .proV2: Self.proV2Icon
        case .proV1: Self.proV1Icon
        case .express: Self.expressIcon
        case .expressAlternate: Self.expressAlternateIcon
        }
    }

    private static let expressIcon = loadIcon(named: "AppIconExpress")
    private static let expressAlternateIcon = loadIcon(named: "AppIconExpressAlternate")
    private static let proV1Icon = loadIcon(named: "AppIconProV1")
    private static let proV2Icon = loadIcon(named: "AppIcon")

    private static func loadIcon(named name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "icns").flatMap(NSImage.init(contentsOf:))
    }
}
