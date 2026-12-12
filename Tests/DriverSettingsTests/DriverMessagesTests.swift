import Foundation

func testDriverCommandsRoundTrip() throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    let decoder = JSONDecoder()
    let shortcut = Shortcut(keyCode: 36, modifiers: 1 << 18, keyLabel: "Return")
    var settings = MappingSettings()
    settings.set(BindingAction(kind: .shortcut, shortcut: shortcut), for: .button(13), model: .proV1, profileID: nil)

    let commands: [(String, DriverCommand)] = [
        ("status", .status),
        ("updateMappings", .updateMappings(settings)),
        ("reconnect", .reconnect),
        ("requestAccessibility", .requestAccessibility),
        ("watchAccessibility", .watchAccessibility),
        ("restart", .restart),
        ("stop", .stop),
        ("setShortcut", .setShortcut(shortcut)),
        ("setMenuBarVisible", .setMenuBarVisible(false)),
        ("setAlwaysShowMenuBarIcon", .setAlwaysShowMenuBarIcon(true)),
        ("setMenuBarVisibility", .setMenuBarVisibility(.never)),
        ("setProfileSwitchOverlay", .setProfileSwitchOverlay(true)),
        ("setCombinationCapture", .setCombinationCapture(token: UUID(), model: .express)),
        ("setCombinationCapture", .setCombinationCapture(token: nil, model: nil)),
        ("appMenuShortcuts", .appMenuShortcuts(bundleID: "com.apple.finder")),
    ]
    for (name, command) in commands {
        let encoded = try encoder.encode(command)
        let object = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        try expect(object?.keys.sorted() == [name], "Keep the driver command name for \(name) on the wire")
        let decoded = try decoder.decode(DriverCommand.self, from: encoded)
        let restored = try encoder.encode(decoded)
        try expect(restored == encoded, "Round-trip the \(name) command and its payload")
    }
}

func testVisibilityRequestsDecode() throws {
    let decoder = JSONDecoder()
    let visibility = Data(#"{"setMenuBarVisible":{"_0":false}}"#.utf8)
    guard case .setMenuBarVisible(false) = try decoder.decode(DriverCommand.self, from: visibility) else {
        try fail("Decode the existing menu bar visibility request")
    }
    let always = Data(#"{"setAlwaysShowMenuBarIcon":{"_0":true}}"#.utf8)
    guard case .setAlwaysShowMenuBarIcon(true) = try decoder.decode(DriverCommand.self, from: always) else {
        try fail("Decode the always-show menu bar request")
    }
    let selection = Data(#"{"setMenuBarVisibility":{"_0":"whenConnected"}}"#.utf8)
    guard case .setMenuBarVisibility(.whenConnected) = try decoder.decode(DriverCommand.self, from: selection) else {
        try fail("Decode the selected menu bar visibility mode")
    }
    let overlay = Data(#"{"setProfileSwitchOverlay":{"_0":true}}"#.utf8)
    guard case .setProfileSwitchOverlay(true) = try decoder.decode(DriverCommand.self, from: overlay) else {
        try fail("Decode the profile switch overlay request")
    }
}

func testDriverStatusSnapshotRoundTrips() throws {
    let device = ShuttleDevice(id: UInt64.max, model: .proV1)
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    let snapshot = DriverSnapshot(
        devices: [device],
        activity: [device.id: DeviceActivity(
            buttons: [3, 13], shuttlePosition: 3, jogDirection: -1,
            shuttleMovement: ShuttleMovement(from: -1, to: 3),
            shuttleTransitions: [.shuttleTransition(from: -1, to: 0), .shuttleTransition(from: -1, to: 3)]
        )],
        detectedPID: 42, accessibilityGranted: true, hidError: nil,
        deviceErrors: [7: DeviceOpenError(model: .express, message: "Test device unavailable")], shortcutError: nil,
        recordedCombination: RecordedShuttleCombination(token: UUID(), combination: .init(buttons: [3, 13], wheel: .jog(-1)), model: .proV1),
        activeProfileIDsByDevice: [device.id: "Manual Profile"]
    )
    let status = try decoder.decode(DriverResponse.self, from: encoder.encode(DriverResponse(snapshot: snapshot)))
    try expect(status.snapshot == snapshot && status.error == nil, "Preserve the full status snapshot, including 64-bit device IDs")
    var fallback = snapshot
    fallback.activeProfileIDsByDevice = [:]
    let fallbackResponse = try decoder.decode(DriverSnapshot.self, from: encoder.encode(fallback))
    try expect(fallbackResponse.activeProfileIDsByDevice?.isEmpty == true, "Distinguish All Applications from a missing status field")
    var legacy = try JSONSerialization.jsonObject(with: encoder.encode(snapshot)) as? [String: Any] ?? [:]
    legacy.removeValue(forKey: "recordedCombination")
    legacy.removeValue(forKey: "activeProfileIDsByDevice")
    let decoded = try decoder.decode(DriverSnapshot.self, from: JSONSerialization.data(withJSONObject: legacy))
    try expect(decoded.recordedCombination == nil && decoded.activeProfileIDsByDevice == nil
               && decoded.devices == [device], "Read snapshots from older drivers")
}

func testDriverErrorResponseDecodes() throws {
    let decoder = JSONDecoder()
    let failure = Data(#"{"error":"Test failure"}"#.utf8)
    let rejected = try decoder.decode(DriverResponse.self, from: failure)
    try expect(rejected.snapshot == nil && rejected.error == "Test failure", "Read an error response without a snapshot")
}

func testMissingDriverEndpointReportsUnavailable() throws {
    let client = DriverIPCClient(name: "ShuttleOSSTests.\(UUID().uuidString)")
    do {
        _ = try client.send(.status)
        try fail("A unique unused address cannot return a driver snapshot")
    } catch DriverIPCClient.Failure.unavailable {}
}
