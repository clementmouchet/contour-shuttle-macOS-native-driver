import Foundation
import IOKit

func report(_ message: String, to output: FileHandle = .standardOutput) {
    output.write(Data((message + "\n").utf8))
}

func errorCode(_ value: IOReturn) -> String {
    String(format: "0x%08x", UInt32(bitPattern: value))
}

func label(for device: ShuttleDevice) -> String {
    "\(device.model.name) [\(String(device.id, radix: 16))]"
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments == ["--help"] {
    report("Usage: shuttle-probe [--list]\nPrint device connections and input. Use --list to check connected devices and exit.")
    exit(0)
}
guard arguments.isEmpty || arguments == ["--list"] else {
    report("Usage: shuttle-probe [--list]", to: .standardError)
    exit(64)
}

let listOnly = !arguments.isEmpty
let hid = ShuttleHID()
var matchedDevices = 0
var failedDevices = 0

hid.onConnect = { device in
    matchedDevices += 1
    report("Connected \(label(for: device))")
}
hid.onOpenError = { device, result in
    failedDevices += 1
    report("Could not open \(label(for: device)) (\(errorCode(result)))", to: .standardError)
}

if !listOnly {
    hid.onDisconnect = { device in report("Disconnected \(label(for: device))") }
    hid.onInput = { device, input in
        let description: String
        switch input {
        case .button(let number, let pressed):
            description = "button \(number) \(pressed ? "down" : "up")"
        case .jog(let delta):
            description = "jog \(delta)"
        case .shuttle(let position):
            description = "shuttle \(position)"
        }
        report("\(label(for: device)) \(description)")
    }
}

let result = hid.start()
guard result == kIOReturnSuccess else {
    report("Could not start HID discovery (\(errorCode(result)))", to: .standardError)
    exit(1)
}

if listOnly {
    // Existing matches arrive on the main run loop in the initial discovery pass.
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
    hid.stop()
    if matchedDevices + failedDevices == 0 { report("No Shuttle devices found.") }
    exit(failedDevices == 0 ? 0 : 1)
}

report("Watching for Shuttle input. Press Control-C to exit.")
RunLoop.main.run()
