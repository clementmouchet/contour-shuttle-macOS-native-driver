import AppKit
import Carbon.HIToolbox
import SwiftUI

private let quickTime = "com.apple.QuickTimePlayerX"
private let preview = "com.apple.Preview"
private let devices = [
    ShuttleDevice(id: 1, model: .proV2),
    ShuttleDevice(id: 2, model: .express),
]
private let transition = ShuttleControl.shuttleTransition(from: 2, to: 3)

private func shortcut(
    _ keyCode: Int, _ label: String, _ note: String, modifiers: CGEventFlags = []
) -> BindingAction {
    BindingAction(
        kind: .shortcut, shortcut: Shortcut(keyCode: UInt16(keyCode), modifiers: modifiers.rawValue, keyLabel: label),
        repeatsWhileHeld: false, note: note
    )
}

private func demoMappings() -> MappingSettings {
    var playback = DeviceBindings.editingDefaults
    playback[.button(1)] = shortcut(kVK_LeftArrow, "←", "Previous frame")
    playback[.button(2)] = shortcut(kVK_RightArrow, "→", "Next frame")
    playback[.button(3)] = shortcut(kVK_Space, "Space", "Play or pause")
    playback[transition] = shortcut(kVK_RightArrow, "→", "Step forward at Right 3")

    var documents = DeviceBindings.editingDefaults
    documents[.button(1)] = shortcut(kVK_PageUp, "⇞", "Previous page")
    documents[.button(2)] = shortcut(kVK_PageDown, "⇟", "Next page")
    documents[.button(3)] = shortcut(kVK_ANSI_S, "S", "Duplicate document", modifiers: [.maskCommand, .maskShift])
    documents[.button(4)] = shortcut(kVK_ANSI_F, "F", "Find text", modifiers: .maskCommand)
    documents[.button(5)] = shortcut(kVK_ANSI_0, "0", "Actual size", modifiers: .maskCommand)

    return MappingSettings(
        defaults: [ShuttleModel.express.rawValue: .editingDefaults, ShuttleModel.proV2.rawValue: .editingDefaults],
        profiles: [
            AppProfile(id: quickTime, name: "QuickTime Player", devices: [ShuttleModel.proV2.rawValue: playback]),
            AppProfile(id: preview, name: "Preview", devices: [ShuttleModel.express.rawValue: documents]),
        ]
    )
}

@MainActor
private func capture<Content: View>(
    _ content: Content, size: NSSize, title: String, filename: String, in directory: URL
) throws {
    let controller = NSHostingController(rootView: content
        .environment(\.colorScheme, .light)
        .accentColor(.blue)
        .frame(width: size.width, height: size.height))
    controller.sizingOptions = []
    let frameRect = NSRect(origin: .zero, size: size)
    let window = NSWindow(contentRect: frameRect, styleMask: [.titled, .closable, .miniaturizable],
                          backing: .buffered, defer: false)
    controller.view.frame = frameRect
    window.contentViewController = controller
    window.contentMinSize = size
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .aqua)
    window.title = title
    window.setContentSize(size)
    defer { window.close() }

    // Let SwiftUI lay out native controls, its tables and the device canvases.
    // Capture this window’s view hierarchy so the desktop never enters the image.
    window.order(.below, relativeTo: 0)
    RunLoop.main.run(until: Date().addingTimeInterval(0.35))
    var frame = controller.view
    while let superview = frame.superview { frame = superview }
    frame.layoutSubtreeIfNeeded()
    window.display()

    let bounds = frame.bounds
    guard bounds.width >= size.width, bounds.height >= size.height,
          let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { throw CaptureError.bitmap(filename) }
    bitmap.size = bounds.size
    frame.cacheDisplay(in: bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]), png.count >= 10_000 else {
        throw CaptureError.bitmap(filename)
    }
    try png.write(to: directory.appendingPathComponent(filename), options: .atomic)
}

@MainActor
private func captureSettings(
    _ model: ShuttleModel, profile: String, control: ShuttleControl, activity: [UInt64: DeviceActivity] = [:],
    asList: Bool = false, filename: String, in directory: URL, defaults: UserDefaults
) throws {
    defaults.set(asList, forKey: "ShowsMappingsAsList")
    let snapshot = DriverSnapshot(
        devices: devices, activity: activity, detectedPID: nil, accessibilityGranted: true,
        hidError: nil, deviceErrors: [:], shortcutError: nil
    )
    let view = SettingsView(
        driver: SettingsDriver(defaults: defaults, settings: demoMappings(), snapshot: snapshot),
        desktop: AppPreferences(defaults: defaults), model: model, profileID: profile, control: control
    )
    .defaultAppStorage(defaults)
    try capture(view, size: NSSize(width: 1200, height: 740),
                title: "Shuttle OSS Settings", filename: filename, in: directory)
}

@MainActor
private func captureScreenshots(in directory: URL) throws {
    let suite = "io.github.clementmouchet.contour-shuttle.screenshots.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { throw CaptureError.preferences }
    defer { defaults.removePersistentDomain(forName: suite) }

    try captureSettings(.proV2, profile: quickTime, control: .button(3), filename: "pro-v2-mapping.png",
                        in: directory, defaults: defaults)
    try captureSettings(.express, profile: preview, control: .button(3), asList: true,
                        filename: "xpress-shortcuts.png", in: directory, defaults: defaults)
    let movement = DeviceActivity(
        shuttlePosition: 3, shuttleMovement: ShuttleMovement(from: 2, to: 3), shuttleTransitions: [transition]
    )
    try captureSettings(.proV2, profile: quickTime, control: transition, activity: [1: movement],
                        filename: "shuttle-transitions.png", in: directory, defaults: defaults)

    var imported = demoMappings()
    imported.profiles.append(
        AppProfile(id: "com.apple.TextEdit", name: "TextEdit", devices: [ShuttleModel.express.rawValue: .editingDefaults])
    )
    let request = SettingsImportView.Request(
        filename: "Example Profiles.contourmmcfgm", format: .v5, imported: LegacyImport(settings: imported)
    )
    let view = SettingsImportView(
        request: request, currentSettings: demoMappings(), selectedProfileIDs: [preview, quickTime]
    ) { _, _ in }
    try capture(view, size: NSSize(width: 550, height: 442),
                title: "Shuttle OSS Settings", filename: "import-profiles.png", in: directory)
}

private enum CaptureError: LocalizedError {
    case preferences
    case bitmap(String)

    var errorDescription: String? {
        switch self {
        case .preferences: "Could not create isolated screenshot preferences."
        case .bitmap(let filename): "Could not render \(filename)."
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()

    do {
        try captureScreenshots(in: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(EXIT_FAILURE)
    }
}
