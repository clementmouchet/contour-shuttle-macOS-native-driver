import CoreFoundation
import Darwin
import Foundation

enum DriverCommand: Codable {
    case status
    case updateMappings(MappingSettings)
    case reconnect
    case requestAccessibility
    case watchAccessibility
    case restart
    case stop
    case setShortcut(Shortcut)
    case setMenuBarVisible(Bool)
    case setAlwaysShowMenuBarIcon(Bool)
    case setMenuBarVisibility(MenuBarVisibility)
    case setProfileSwitchOverlay(Bool)
    case setCombinationCapture(token: UUID?, model: ShuttleModel?)
    case appMenuShortcuts(bundleID: String)
}

struct RecordedShuttleCombination: Codable, Equatable {
    let token: UUID
    let combination: ShuttleCombination
    let model: ShuttleModel
}

struct DriverSnapshot: Codable, Equatable {
    let devices: [ShuttleDevice]
    let activity: [UInt64: DeviceActivity]
    let detectedPID: pid_t?
    let accessibilityGranted: Bool
    let hidError: String?
    let deviceErrors: [UInt64: DeviceOpenError]
    let shortcutError: String?
    var recordedCombination: RecordedShuttleCombination? = nil
    var activeProfileIDsByDevice: [UInt64: String]? = nil
}

struct DriverResponse: Codable {
    var snapshot: DriverSnapshot? = nil
    var error: String? = nil
    var appMenuShortcuts: [AppShortcutMatch]? = nil
    // Absent on older drivers that require continuous polling.
    var nextStatusCheck: TimeInterval? = nil
}

private enum DriverIPC {
    static let portName = "\(SharedDriverSettings.appIdentifier).ipc.v1.\(getuid())"
    static let menuPortName = "\(SharedDriverSettings.appIdentifier).menus.v1.\(getuid())"
    static let messageID: Int32 = 1
}

final class DriverIPCServer {
    private final class Receiver {
        let handler: (DriverCommand) -> DriverResponse
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()

        init(handler: @escaping (DriverCommand) -> DriverResponse) {
            self.handler = handler
        }

        func reply(to data: Data) -> Data? {
            let response: DriverResponse
            do {
                response = handler(try decoder.decodeSharingActions(DriverCommand.self, from: data))
            } catch {
                response = DriverResponse(error: String(localized: "The driver couldn’t read the request."))
            }
            return try? encoder.encode(response)
        }
    }

    private var port: CFMessagePort?
    private var source: CFRunLoopSource?

    static func menuShortcuts(handler: @escaping (String) -> DriverResponse) -> DriverIPCServer? {
        DriverIPCServer(name: DriverIPC.menuPortName, queue: DispatchQueue(label: DriverIPC.menuPortName, qos: .userInitiated)) { command in
            guard case .appMenuShortcuts(let bundleID) = command else {
                return DriverResponse(error: String(localized: "This connection only reads app menu shortcuts."))
            }
            return handler(bundleID)
        }
    }

    init?(
        name: String = DriverIPC.portName, queue: DispatchQueue? = nil,
        handler: @escaping (DriverCommand) -> DriverResponse
    ) {
        let receiver = Receiver(handler: handler)
        var context = CFMessagePortContext(
            version: 0, info: Unmanaged.passUnretained(receiver).toOpaque(),
            retain: { pointer in
                guard let pointer else { return nil }
                return UnsafeRawPointer(Unmanaged<Receiver>.fromOpaque(pointer).retain().toOpaque())
            },
            release: { pointer in
                if let pointer { Unmanaged<Receiver>.fromOpaque(pointer).release() }
            },
            copyDescription: nil
        )
        var existing = DarwinBoolean(false)
        let newPort = withExtendedLifetime(receiver) {
            CFMessagePortCreateLocal(kCFAllocatorDefault, name as CFString, Self.receive, &context, &existing)
        }
        guard let port = newPort,
              !existing.boolValue else { return nil }
        self.port = port
        if let queue {
            CFMessagePortSetDispatchQueue(port, queue)
            return
        }
        guard let source = CFMessagePortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else { return nil }
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    deinit {
        if let port { CFMessagePortInvalidate(port) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    private static let receive: CFMessagePortCallBack = { _, messageID, data, info in
        guard messageID == DriverIPC.messageID, let data, let info else { return nil }
        let receiver = Unmanaged<Receiver>.fromOpaque(info).takeUnretainedValue()
        return receiver.reply(to: data as Data).map { Unmanaged.passRetained($0 as CFData) }
    }
}

/// Use a serial background queue when sending requests.
final class DriverIPCClient {
    private let name: String
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var port: CFMessagePort?

    init(name: String = DriverIPC.portName) {
        self.name = name
    }

    func send(_ command: DriverCommand) throws -> DriverResponse {
        if case .appMenuShortcuts = command {
            let menuPort = CFMessagePortCreateRemote(kCFAllocatorDefault, DriverIPC.menuPortName as CFString)
            return try send(command, through: menuPort, timeout: 3)
        }
        if port == nil || !CFMessagePortIsValid(port) {
            port = CFMessagePortCreateRemote(kCFAllocatorDefault, name as CFString)
        }
        do {
            return try send(command, through: port, timeout: 0.4)
        } catch Failure.noReply {
            port = nil
            throw Failure.noReply
        }
    }

    private func send(_ command: DriverCommand, through port: CFMessagePort?, timeout: TimeInterval) throws -> DriverResponse {
        guard let port else { throw Failure.unavailable }

        let data = try encoder.encode(command)
        var result: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(
            port, DriverIPC.messageID, data as CFData, 0.2, timeout,
            "ShuttleOSSDriverReply" as CFString, &result
        )
        let reply = result?.takeRetainedValue()
        guard status == kCFMessagePortSuccess, let reply else { throw Failure.noReply }
        return try decoder.decode(DriverResponse.self, from: reply as Data)
    }

    enum Failure: LocalizedError {
        case unavailable
        case noReply

        var errorDescription: String? {
            switch self {
            case .unavailable: String(localized: "Shuttle OSS Driver isn’t running.")
            case .noReply: String(localized: "Shuttle OSS Driver didn’t respond.")
            }
        }
    }
}
