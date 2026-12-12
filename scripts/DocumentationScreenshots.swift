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
private let screenshotScale = 2

private enum ScreenshotRenderer {
    case appKit, automatic, native
}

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
    _ content: Content, size: NSSize, title: String, filename: String, in directory: URL,
    renderer: ScreenshotRenderer, prepare: (@MainActor (NSWindow) -> Void)? = nil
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
    window.hasShadow = true
    window.setContentSize(size)
    window.center()
    defer { window.close() }

    // Let SwiftUI lay out native controls, its tables and the device canvases.
    if renderer != .appKit && window.backingScaleFactor >= CGFloat(screenshotScale) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    } else {
        window.order(.below, relativeTo: 0)
        window.makeKey()
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.35))
    var frame = controller.view
    while let superview = frame.superview { frame = superview }
    frame.layoutSubtreeIfNeeded()
    if let prepare {
        prepare(window)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        frame.layoutSubtreeIfNeeded()
    }
    window.display()

    let bounds = frame.bounds
    let width = Int(bounds.width * CGFloat(screenshotScale))
    let height = Int(bounds.height * CGFloat(screenshotScale))
    let output = directory.appendingPathComponent(filename)
    guard bounds.width >= size.width, bounds.height >= size.height else { throw CaptureError.bitmap(filename) }
    if renderer != .appKit {
        do {
            guard window.backingScaleFactor >= CGFloat(screenshotScale) else {
                throw CaptureError.native("The demo window is on a display below 2× scale.")
            }
            let png = try nativeWindowCapture(window, minimumWidth: width, minimumHeight: height)
            try png.write(to: output, options: .atomic)
            print("Captured \(filename) with macOS window capture.")
            return
        } catch {
            if renderer == .native { throw error }
            print("macOS window capture failed for \(filename): \(error.localizedDescription)")
        }
    }

    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { throw CaptureError.bitmap(filename) }
    bitmap.size = bounds.size
    frame.cacheDisplay(in: bounds, to: bitmap)
    guard let image = bitmap.cgImage, let framed = windowWithShadow(image),
          let png = framed.representation(using: .png, properties: [:]), png.count >= 10_000 else {
        throw CaptureError.bitmap(filename)
    }
    try png.write(to: output, options: .atomic)
    print("Captured \(filename) with the 2× AppKit window renderer.")
}

@MainActor
private func nativeWindowCapture(_ window: NSWindow, minimumWidth: Int, minimumHeight: Int) throws -> Data {
    guard window.windowNumber > 0 else { throw CaptureError.native("The demo window is not visible.") }
    // screencapture requires a visible destination outside the hidden build directory.
    let temporary = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
        .appendingPathComponent("Shuttle-OSS-\(UUID().uuidString).png")
    defer { try? FileManager.default.removeItem(at: temporary) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    // Capture the demo window and its native shadow by window ID.
    process.arguments = ["-x", "-a", "-T0", "-tpng", "-l\(window.windowNumber)", temporary.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw CaptureError.native("screencapture exited with status \(process.terminationStatus).")
    }
    let image = try Data(contentsOf: temporary)
    guard let bitmap = NSBitmapImageRep(data: image) else {
        throw CaptureError.native("screencapture did not return a readable PNG.")
    }
    guard image.count >= 10_000, bitmap.hasAlpha,
          bitmap.pixelsWide > minimumWidth, bitmap.pixelsHigh > minimumHeight,
          bitmap.colorAt(x: 0, y: 0)?.alphaComponent == 0 else {
        throw CaptureError.native("screencapture returned an unexpected bitmap (\(bitmap.pixelsWide)×\(bitmap.pixelsHigh)).")
    }
    return image
}

private func windowWithShadow(_ image: CGImage) -> NSBitmapImageRep? {
    // Extend the canvas without scaling the cached Retina window.
    let horizontalPadding = 48 * screenshotScale
    let topPadding = 42 * screenshotScale
    let bottomPadding = 58 * screenshotScale
    let width = image.width + 2 * horizontalPadding
    let height = image.height + topPadding + bottomPadding
    let window = CGRect(x: horizontalPadding, y: bottomPadding, width: image.width, height: image.height)
    let radius = CGFloat(screenshotScale) * 17
    let outline = CGPath(roundedRect: window, cornerWidth: radius, cornerHeight: radius, transform: nil)
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    context.setShadow(offset: CGSize(width: 0, height: -18), blur: 42, color: CGColor(gray: 0, alpha: 0.34))
    context.addPath(outline)
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fillPath()
    context.setShadow(offset: .zero, blur: 0, color: nil)
    context.addPath(outline)
    context.clip()
    context.interpolationQuality = .none
    context.draw(image, in: window)
    context.addPath(outline)
    context.setStrokeColor(CGColor(gray: 0, alpha: 0.20))
    context.setLineWidth(2)
    context.strokePath()
    guard let framed = context.makeImage() else { return nil }
    let bitmap = NSBitmapImageRep(cgImage: framed)
    bitmap.size = NSSize(width: width / screenshotScale, height: height / screenshotScale)
    return bitmap
}

@MainActor
private func captureSettings(
    _ model: ShuttleModel, profile: String, control: ShuttleControl, activity: [UInt64: DeviceActivity] = [:],
    asList: Bool = false, settings: MappingSettings = demoMappings(), detectedPID: pid_t? = nil,
    filename: String, in directory: URL, defaults: UserDefaults, renderer: ScreenshotRenderer
) throws {
    defaults.set(asList, forKey: "ShowsMappingsAsList")
    let snapshot = DriverSnapshot(
        devices: devices, activity: activity, detectedPID: detectedPID, accessibilityGranted: true,
        hidError: nil, deviceErrors: [:], shortcutError: nil
    )
    let view = SettingsView(
        driver: SettingsDriver(defaults: defaults, settings: settings, snapshot: snapshot),
        desktop: AppPreferences(defaults: defaults), model: model, profileID: profile, control: control
    )
    .defaultAppStorage(defaults)
    try capture(view, size: NSSize(width: 1200, height: 740),
                title: "Shuttle OSS Settings", filename: filename, in: directory, renderer: renderer)
}

@MainActor
private func captureSiteScreenshots(in directory: URL, defaults: UserDefaults, renderer: ScreenshotRenderer) throws {
    let finder = "com.apple.finder"
    let browsing = "demo:finder-browsing"
    var finderBindings = DeviceBindings.editingDefaults
    finderBindings[.button(1)] = shortcut(kVK_ANSI_N, "N", "New Finder window", modifiers: .maskCommand)
    finderBindings[.button(2)] = shortcut(kVK_Space, "Space", "Quick Look")
    finderBindings[.button(3)] = shortcut(kVK_ANSI_F, "F", "Find files", modifiers: .maskCommand)
    finderBindings[.button(4)] = shortcut(kVK_ANSI_D, "D", "Duplicate selection", modifiers: .maskCommand)
    finderBindings[.button(5)] = BindingAction(kind: .switchProfile, note: "Switch to browsing controls", profileTarget: browsing)

    var settings = demoMappings()
    settings.profiles += [
        AppProfile(id: finder, name: "Finder", devices: [ShuttleModel.express.rawValue: finderBindings]),
        AppProfile(id: browsing, name: "Finder (Browsing)", devices: [ShuttleModel.express.rawValue: .editingDefaults],
                   targetBundleID: finder),
        AppProfile(id: "com.apple.Safari", name: "Safari", devices: [ShuttleModel.express.rawValue: .editingDefaults]),
    ]
    let finderPID = NSRunningApplication.runningApplications(withBundleIdentifier: finder).first?.processIdentifier
    try captureSettings(.express, profile: finder, control: .button(5), asList: true, settings: settings,
                        detectedPID: finderPID, filename: "app-profiles.png", in: directory,
                        defaults: defaults, renderer: renderer)

    let macros = [
        VendorMacro(id: "find-invoice", name: "Find an invoice", groups: [[
            MacroStep(action: shortcut(kVK_ANSI_F, "F", "Open Find", modifiers: .maskCommand)),
            MacroStep(action: BindingAction(kind: .typeText, text: "Invoice"), delayMilliseconds: 150),
            MacroStep(action: shortcut(kVK_Return, "Return", "Jump to the match")),
            MacroStep(action: shortcut(kVK_Escape, "Esc", "Close Find")),
        ]]),
        VendorMacro(id: "copy-file-path", name: "Copy file path", groups: [[
            MacroStep(action: shortcut(kVK_ANSI_C, "C", "Copy Finder path", modifiers: [.maskCommand, .maskAlternate])),
        ]]),
    ]
    let editor = MacroEditor(macros: macros, profiles: settings.profiles) { _ in }
    try capture(editor, size: NSSize(width: 810, height: 520),
                title: "Shuttle OSS Macros", filename: "macro-editor.png", in: directory, renderer: renderer) { window in
        // Select Type Text in the four-step list so its settings appear beside the sequence.
        @MainActor func selectStep(in view: NSView) -> Bool {
            if let table = view as? NSTableView, table.numberOfRows == 4 {
                table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
                return true
            }
            return view.subviews.contains(where: selectStep)
        }
        if let content = window.contentView { _ = selectStep(in: content) }
    }

    let lightroom = "com.adobe.LightroomClassicCC7"
    let nextPhoto = ShuttleCombination(buttons: [14], wheel: .jog(1))
    let previousPhoto = ShuttleCombination(buttons: [14], wheel: .jog(-1))
    settings.profiles.append(AppProfile(id: lightroom, name: "Lightroom Classic", devices: [:]))
    settings.setCombinationAction(shortcut(kVK_RightArrow, "→", "Next Filmstrip photo"),
                                  for: nextPhoto, model: .proV2, profileID: lightroom)
    settings.setCombinationAction(shortcut(kVK_LeftArrow, "←", "Previous Filmstrip photo"),
                                  for: previousPhoto, model: .proV2, profileID: lightroom)
    let snapshot = DriverSnapshot(
        devices: devices, activity: [:], detectedPID: nil, accessibilityGranted: true,
        hidError: nil, deviceErrors: [:], shortcutError: nil
    )
    let combinations = ShuttleCombinationEditor(
        driver: SettingsDriver(defaults: defaults, settings: settings, snapshot: snapshot),
        model: .proV2, profileID: lightroom, selection: nextPhoto
    )
    try capture(combinations, size: NSSize(width: 790, height: 572),
                title: "Shuttle OSS Settings", filename: "shuttle-combinations.png", in: directory, renderer: renderer)
}

@MainActor
private func captureGuideScreenshots(in directory: URL, defaults: UserDefaults, renderer: ScreenshotRenderer) throws {
    try captureSettings(.proV2, profile: quickTime, control: .button(3), filename: "pro-v2-mapping.png",
                        in: directory, defaults: defaults, renderer: renderer)
    try captureSettings(.express, profile: preview, control: .button(3), asList: true,
                        filename: "xpress-shortcuts.png", in: directory, defaults: defaults, renderer: renderer)
    let movement = DeviceActivity(
        shuttlePosition: 3, shuttleMovement: ShuttleMovement(from: 2, to: 3), shuttleTransitions: [transition]
    )
    try captureSettings(.proV2, profile: quickTime, control: transition, activity: [1: movement],
                        filename: "shuttle-transitions.png", in: directory, defaults: defaults, renderer: renderer)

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
                title: "Shuttle OSS Settings", filename: "import-profiles.png", in: directory, renderer: renderer)
}

@MainActor
private func captureScreenshots(in directory: URL, nativeOnly: Bool, sets: ArraySlice<String>) throws {
    let suite = "io.github.clementmouchet.shuttle-oss.screenshots.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { throw CaptureError.preferences }
    defer { defaults.removePersistentDomain(forName: suite) }
    let canCaptureWindow = (NSScreen.main?.backingScaleFactor ?? 1) >= CGFloat(screenshotScale)
        && CGPreflightScreenCaptureAccess()
    if !canCaptureWindow {
        let message = "macOS window capture requires existing Screen Recording access and a 2× display."
        if nativeOnly { throw CaptureError.native(message) }
        print(message)
    }
    let renderer: ScreenshotRenderer = nativeOnly ? .native : (canCaptureWindow ? .automatic : .appKit)
    let previousApp = canCaptureWindow ? NSWorkspace.shared.frontmostApplication : nil
    defer { previousApp?.activate() }

    if sets.contains("guide") {
        try captureGuideScreenshots(in: directory.appendingPathComponent("guide"), defaults: defaults, renderer: renderer)
    }
    if sets.contains("site") {
        try captureSiteScreenshots(in: directory.appendingPathComponent("site"), defaults: defaults, renderer: renderer)
    }
}

private enum CaptureError: LocalizedError {
    case preferences
    case bitmap(String)
    case native(String)

    var errorDescription: String? {
        switch self {
        case .preferences: "Could not create isolated screenshot preferences."
        case .bitmap(let filename): "Could not render \(filename)."
        case .native(let reason): reason
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()

    do {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try captureScreenshots(in: directory, nativeOnly: CommandLine.arguments[2] == "native",
                               sets: CommandLine.arguments.dropFirst(3))
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(EXIT_FAILURE)
    }
}
