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
}

struct DriverSnapshot: Codable, Equatable {
    let devices: [ShuttleDevice]
    let activity: [UInt64: DeviceActivity]
    let detectedPID: pid_t?
    let accessibilityGranted: Bool
    let hidError: String?
    let deviceErrors: [UInt64: DeviceOpenError]
    let shortcutError: String?
}

struct DriverResponse: Codable {
    var snapshot: DriverSnapshot? = nil
    var error: String? = nil
}

private enum DriverIPC {
    static let portName: String = {
        let identifier = Bundle.main.bundleIdentifier ?? "io.github.clementmouchet.contour-shuttle"
        let suffix = ".driver"
        let settingsID = identifier.hasSuffix(suffix) ? String(identifier.dropLast(suffix.count)) : identifier
        return "\(settingsID).ipc.v1.\(getuid())"
    }()
    static let messageID: Int32 = 1
}

final class DriverIPCServer {
    private let handler: (DriverCommand) -> DriverResponse
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    private var port: CFMessagePort?
    private var source: CFRunLoopSource?

    init?(name: String = DriverIPC.portName, handler: @escaping (DriverCommand) -> DriverResponse) {
        self.handler = handler
        var context = CFMessagePortContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil, release: nil, copyDescription: nil
        )
        var existing = DarwinBoolean(false)
        guard let port = CFMessagePortCreateLocal(kCFAllocatorDefault, name as CFString, Self.receive, &context, &existing),
              !existing.boolValue else { return nil }
        self.port = port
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
        let server = Unmanaged<DriverIPCServer>.fromOpaque(info).takeUnretainedValue()
        return server.reply(to: data as Data).map { Unmanaged.passRetained($0 as CFData) }
    }

    private func reply(to data: Data) -> Data? {
        let response: DriverResponse
        do {
            response = handler(try decoder.decode(DriverCommand.self, from: data))
        } catch {
            response = DriverResponse(error: "The driver couldn’t read the request.")
        }
        return try? encoder.encode(response)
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
        if port == nil || !CFMessagePortIsValid(port) {
            port = CFMessagePortCreateRemote(kCFAllocatorDefault, name as CFString)
        }
        guard let port else { throw Failure.unavailable }

        let data = try encoder.encode(command)
        var result: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(
            port, DriverIPC.messageID, data as CFData, 0.2, 0.4,
            "ShuttleOSSDriverReply" as CFString, &result
        )
        let reply = result?.takeRetainedValue()
        guard status == kCFMessagePortSuccess, let reply else {
            self.port = nil
            throw Failure.noReply
        }
        return try decoder.decode(DriverResponse.self, from: reply as Data)
    }

    enum Failure: LocalizedError {
        case unavailable
        case noReply

        var errorDescription: String? {
            switch self {
            case .unavailable: "Shuttle OSS Driver isn’t running."
            case .noReply: "Shuttle OSS Driver didn’t respond."
            }
        }
    }
}
