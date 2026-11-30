import AppKit
import Combine

final class DriverDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let driver = Driver()
    private let hotKey = SettingsHotKey()
    private let defaults = SharedDriverSettings.defaults
    private var server: DriverIPCServer?
    private var statusItem: NSStatusItem?
    private var iconObservation: AnyCancellable?
    private var deviceStatusItems: [NSMenuItem] = []
    private var shortcutError: String?
    private var stopping = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let server = DriverIPCServer(handler: { [weak self] command in
            self?.handle(command) ?? DriverResponse(error: String(localized: "The driver is quitting."))
        }) else {
            // Another copy already owns the driver's connection for this session.
            NSApp.terminate(nil)
            return
        }
        self.server = server
        installStatusMenu()
        iconObservation = driver.$devices
            .map(AppIconChoice.connectedModel(for:))
            .removeDuplicates()
            .sink { [weak self] in self?.updateMenuBarIcon(for: $0) }
        hotKey.onPress = { [weak self] in self?.openSettings() }
        do {
            try hotKey.register(SharedDriverSettings.shortcut(in: defaults))
        } catch {
            shortcutError = error.localizedDescription
        }
        driver.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard server != nil else { return }
        hotKey.unregister()
        driver.stop()
        server = nil
    }

    @objc private func openSettings() {
        let url = SharedDriverSettings.containingApp(for: Bundle.main.bundleURL)
        NSWorkspace.shared.open(url)
    }

    private func handle(_ command: DriverCommand) -> DriverResponse {
        guard !stopping else { return DriverResponse(error: String(localized: "The driver is quitting.")) }
        switch command {
        case .status:
            return DriverResponse(snapshot: DriverSnapshot(
                devices: driver.devices, activity: driver.activity,
                detectedPID: driver.detectedApp?.processIdentifier,
                accessibilityGranted: driver.accessibilityGranted,
                hidError: driver.hidError, deviceErrors: driver.deviceErrors,
                shortcutError: shortcutError
            ))
        case .updateMappings(let settings):
            driver.replaceMappings(with: settings)
        case .reconnect:
            driver.reconnect()
        case .requestAccessibility:
            DispatchQueue.main.async { [weak self] in self?.driver.requestAccessibilityAccess() }
        case .watchAccessibility:
            driver.watchForAccessibilityGrant()
        case .restart:
            if driver.refreshAccessibility() { return DriverResponse() }
            do {
                try DriverRelaunch.scheduleOpen(at: Bundle.main.bundleURL)
                stopAfterReply()
            } catch {
                return DriverResponse(error: error.localizedDescription)
            }
        case .stop:
            stopAfterReply()
        case .setShortcut(let shortcut):
            do {
                try hotKey.register(shortcut)
                shortcutError = nil
            } catch {
                return DriverResponse(error: error.localizedDescription)
            }
        case .setMenuBarVisible(let visible):
            statusItem?.isVisible = visible
        }
        return DriverResponse()
    }

    private func stopAfterReply() {
        stopping = true
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    private func installStatusMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.setAccessibilityLabel("Shuttle OSS")
        item.button?.toolTip = "Shuttle OSS"
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(.sectionHeader(title: String(localized: "Connected Devices")))
        menu.addItem(.separator())
        let settings = NSMenuItem(title: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: String(localized: "Quit Driver"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        item.menu = menu
        item.isVisible = SharedDriverSettings.showsMenuBarIcon(in: defaults)
        statusItem = item
    }

    private func updateMenuBarIcon(for model: ShuttleModel) {
        let name = model == .proV2 ? "MenuBarIcon" : "MenuBarIconExpress"
        let icon = Bundle.main.url(forResource: name, withExtension: "pdf").flatMap(NSImage.init(contentsOf:))
            ?? NSImage(systemSymbolName: "circle.circle", accessibilityDescription: "Shuttle OSS")
        icon?.isTemplate = true
        icon?.size = NSSize(width: 18, height: 18)
        statusItem?.button?.image = icon
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in deviceStatusItems { menu.removeItem(item) }
        deviceStatusItems = connectedDeviceItems()
        for (index, item) in deviceStatusItems.enumerated() { menu.insertItem(item, at: index + 1) }
    }

    private func connectedDeviceItems() -> [NSMenuItem] {
        let devices = driver.devices.sorted {
            if $0.model == $1.model { return $0.id < $1.id }
            return $0.model.name.localizedStandardCompare($1.model.name) == .orderedAscending
        }
        guard !devices.isEmpty else {
            let item = NSMenuItem(title: String(localized: "No Shuttles Connected"), action: nil, keyEquivalent: "")
            item.isEnabled = false
            return [item]
        }
        let target = NSWorkspace.shared.frontmostApplication.flatMap {
            SharedDriverSettings.owns($0) ? driver.detectedApp : $0
        }
        let counts = Dictionary(grouping: devices, by: \.model).mapValues(\.count)
        var indices: [ShuttleModel: Int] = [:]
        return devices.map { device in
            let model = device.model
            indices[model, default: 0] += 1
            let title = (counts[model] ?? 0) > 1
                ? String(localized: "\(model.name) \(indices[model, default: 1])",
                         comment: "Numbered device name when several devices share a model.")
                : model.name
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let profile = driver.activeProfileName(for: device, target: target)
            item.subtitle = String(localized: "Profile: \(profile)")
            item.isEnabled = false
            return item
        }
    }
}

DriverRelaunch.runHelperIfRequested()

let app = NSApplication.shared
let delegate = DriverDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
