import AppKit

enum AppIconChoice: String, CaseIterable {
    case automatic, proV2, express

    var title: String {
        switch self {
        case .automatic: String(localized: "Match Connected Devices")
        case .proV2: ShuttleModel.proV2.name
        case .express: ShuttleModel.express.name
        }
    }

    func model(for devices: [ShuttleDevice]) -> ShuttleModel {
        switch self {
        case .automatic: Self.connectedModel(for: devices)
        case .proV2: .proV2
        case .express: .express
        }
    }

    static func connectedModel(for devices: [ShuttleDevice]) -> ShuttleModel {
        if devices.contains(where: { $0.model == .proV2 }) { return .proV2 }
        return devices.contains(where: { $0.model == .express }) ? .express : .proV2
    }

    static func image(for model: ShuttleModel) -> NSImage? {
        model == .express ? expressIcon : proV2Icon
    }

    private static let expressIcon = loadIcon(named: "AppIconExpress")
    private static let proV2Icon = loadIcon(named: "AppIcon")

    private static func loadIcon(named name: String) -> NSImage? {
        Bundle.main.url(forResource: name, withExtension: "icns").flatMap(NSImage.init(contentsOf:))
    }
}
