import Foundation
import IOKit.hid

/// Receives USB input and hotplug notifications on the main run loop.
final class ShuttleHID {
    var onConnect: ((ShuttleDevice) -> Void)?
    var onDisconnect: ((ShuttleDevice) -> Void)?
    var onInput: ((ShuttleDevice, ShuttleInput) -> Void)?
    var onReport: ((ShuttleDevice, ShuttleInputReport) -> Void)?
    var onOpenError: ((ShuttleDevice, IOReturn) -> Void)?

    private final class Connection {
        let device: ShuttleDevice
        let hidDevice: IOHIDDevice
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: ShuttleReportDecoder.reportLength)
        var decoder: ShuttleReportDecoder
        weak var owner: ShuttleHID?
        var isOpen = false

        init(device: ShuttleDevice, hidDevice: IOHIDDevice) {
            self.device = device
            self.hidDevice = hidDevice
            decoder = ShuttleReportDecoder(model: device.model)
        }

        deinit { buffer.deallocate() }
    }

    private static var runLoopMode: CFString { CFRunLoopMode.commonModes.rawValue }
    private var manager: IOHIDManager?
    private var connections: [UInt64: Connection] = [:]

    @discardableResult
    func start() -> IOReturn {
        precondition(Thread.isMainThread)
        guard manager == nil else { return kIOReturnSuccess }

        // Open and schedule each device separately so one failing open cannot
        // prevent the other device from working.
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOHIDManagerOptions.independentDevices.rawValue)
        let matching = ShuttleModel.allCases.flatMap(\.usbIDs).map { usbID in
            [kIOHIDVendorIDKey: usbID.vendorID, kIOHIDProductIDKey: usbID.productID]
        }
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, result, _, device in
            guard result == kIOReturnSuccess, let context else { return }
            Unmanaged<ShuttleHID>.fromOpaque(context).takeUnretainedValue().connect(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            guard let context else { return }
            Unmanaged<ShuttleHID>.fromOpaque(context).takeUnretainedValue().disconnect(device)
        }, context)

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else { return result }
        self.manager = manager
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), Self.runLoopMode)
        return result
    }

    func stop() {
        precondition(Thread.isMainThread)
        let devices = connections.values.map(\.device)
        close()
        for device in devices { onDisconnect?(device) }
    }

    deinit { close() }

    private func close() {
        guard let manager else { return }
        self.manager = nil
        IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), Self.runLoopMode)
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        for connection in connections.values { close(connection) }
        connections.removeAll()
    }

    private func connect(_ hidDevice: IOHIDDevice) {
        guard manager != nil, let id = Self.registryID(of: hidDevice), connections[id] == nil,
              let vendorID = IOHIDDeviceGetProperty(hidDevice, kIOHIDVendorIDKey as CFString) as? Int,
              let productID = IOHIDDeviceGetProperty(hidDevice, kIOHIDProductIDKey as CFString) as? Int,
              let model = ShuttleModel(vendorID: vendorID, productID: productID) else { return }

        let device = ShuttleDevice(id: id, model: model)
        let connection = Connection(device: device, hidDevice: hidDevice)
        connections[id] = connection
        let result = IOHIDDeviceOpen(hidDevice, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            onOpenError?(device, result)
            return
        }

        connection.isOpen = true
        connection.owner = self
        IOHIDDeviceRegisterInputReportCallback(hidDevice, connection.buffer, ShuttleReportDecoder.reportLength, {
            context, result, _, type, reportID, report, length in
            guard result == kIOReturnSuccess, type == kIOHIDReportTypeInput, reportID == 0,
                  length == ShuttleReportDecoder.reportLength, let context else { return }
            let connection = Unmanaged<Connection>.fromOpaque(context).takeUnretainedValue()
            let report = UnsafeBufferPointer(start: report, count: length)
            guard let decoded = connection.decoder.decodeReport(report) else { return }
            connection.owner?.onReport?(connection.device, decoded)
            if let onInput = connection.owner?.onInput {
                for event in decoded.inputs { onInput(connection.device, event) }
            }
        }, Unmanaged.passUnretained(connection).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(hidDevice, CFRunLoopGetMain(), Self.runLoopMode)
        onConnect?(device)
    }

    private static func registryID(of hidDevice: IOHIDDevice) -> UInt64? {
        var id: UInt64 = 0
        let service = IOHIDDeviceGetService(hidDevice)
        guard service != IO_OBJECT_NULL, IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else {
            return nil
        }
        return id
    }

    private func disconnect(_ hidDevice: IOHIDDevice) {
        // After removal the registry service may no longer answer requests.
        guard let connection = connections.values.first(where: { $0.hidDevice === hidDevice }) else { return }
        connections.removeValue(forKey: connection.device.id)
        close(connection)
        onDisconnect?(connection.device)
    }

    private func close(_ connection: Connection) {
        guard connection.isOpen else { return }
        connection.isOpen = false
        connection.owner = nil
        IOHIDDeviceUnscheduleFromRunLoop(connection.hidDevice, CFRunLoopGetMain(), Self.runLoopMode)
        IOHIDDeviceRegisterInputReportCallback(connection.hidDevice, connection.buffer, ShuttleReportDecoder.reportLength,
                                               nil, nil)
        IOHIDDeviceClose(connection.hidDevice, IOOptionBits(kIOHIDOptionsTypeNone))
    }
}
