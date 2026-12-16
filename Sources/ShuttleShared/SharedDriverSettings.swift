import AppKit
import Carbon.HIToolbox
import ServiceManagement

enum SharedDriverSettings {
    static let driverName = "Shuttle OSS Driver.app"
    static let driverSuffix = ".driver"
    static let appIdentifier = {
        let id = Bundle.main.bundleIdentifier ?? "io.github.clementmouchet.shuttle-oss"
        return id.hasSuffix(driverSuffix) ? String(id.dropLast(driverSuffix.count)) : id
    }()
    static let driverIdentifier = appIdentifier + driverSuffix
    static let mappingsKey = "ShuttleMappings.v1"
    static let menuBarVisibilityKey = "MenuBarVisibility"
    static let profileSwitchOverlayKey = "ShowProfileSwitchOverlay"
    static let shortcutKey = "SettingsShortcut"
    static var defaults: UserDefaults { UserDefaults(suiteName: appIdentifier) ?? .standard }
    static var loginItem: SMAppService { .loginItem(identifier: driverIdentifier) }

    static let defaultShortcut = Shortcut(
        keyCode: UInt16(kVK_ANSI_S),
        modifiers: CGEventFlags.maskControl.rawValue | CGEventFlags.maskAlternate.rawValue | CGEventFlags.maskCommand.rawValue,
        keyLabel: "S"
    )

    static func mappings(in defaults: UserDefaults) -> MappingSettings {
        defaults.data(forKey: mappingsKey)
            .flatMap { try? JSONDecoder().decodeSharingActions(MappingSettings.self, from: $0) } ?? MappingSettings()
    }

    static func shortcut(in defaults: UserDefaults) -> Shortcut {
        defaults.data(forKey: shortcutKey)
            .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? defaultShortcut
    }

    static func menuBarVisibility(in defaults: UserDefaults) -> MenuBarVisibility {
        if let value = defaults.object(forKey: menuBarVisibilityKey) {
            return (value as? String).flatMap(MenuBarVisibility.init(rawValue:)) ?? .whenConnected
        }
        if let alwaysShow = defaults.object(forKey: "AlwaysShowMenuBarIcon") {
            return (alwaysShow as? Bool) == true ? .always : .whenConnected
        }
        return (defaults.object(forKey: "ShowsMenuBarIcon") as? Bool) == false ? .never : .whenConnected
    }

    static func driverURL(in app: URL) -> URL {
        app.appendingPathComponent("Contents/Library/LoginItems", isDirectory: true)
            .appendingPathComponent(driverName, isDirectory: true)
    }

    static func containingApp(for driver: URL) -> URL {
        var url = driver
        for _ in 0..<4 { url.deleteLastPathComponent() }
        return url
    }

    static func owns(_ app: NSRunningApplication) -> Bool {
        app.bundleIdentifier == appIdentifier || app.bundleIdentifier == driverIdentifier
    }
}

enum MenuBarVisibility: String, CaseIterable, Codable {
    case whenConnected, always, never

    var title: String {
        switch self {
        case .whenConnected: String(localized: "When Connected")
        case .always: String(localized: "Always")
        case .never: String(localized: "Never")
        }
    }

    func showsIcon(hasConnectedDevice: Bool) -> Bool {
        self == .always || (self == .whenConnected && hasConnectedDevice)
    }
}

struct ShuttleMovement: Codable, Equatable {
    let from: Int
    let to: Int

    var direction: Int { to > from ? 1 : -1 }
    var control: ShuttleControl { .shuttleTransition(from: from, to: to) }
    var crossedControls: [ShuttleControl] {
        stride(from: from, to: to, by: direction).map {
            .shuttleTransition(from: $0, to: $0 + direction)
        }
    }
}

struct DeviceActivity: Codable, Equatable {
    var buttons: Set<Int> = []
    var shuttlePosition = 0
    var jogDirection = 0
    var shuttleMovement: ShuttleMovement?
    var shuttleTransitions: Set<ShuttleControl> = []
}

struct DeviceOpenError: Codable, Equatable {
    let model: ShuttleModel
    let message: String
}
