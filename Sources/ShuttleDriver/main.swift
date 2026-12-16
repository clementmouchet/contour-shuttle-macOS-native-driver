import AppKit
import Combine

final class DriverDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private struct ProfileChoice {
        enum Selection {
            case automatic
            case manual(String)
            case application(String, NSRunningApplication)
        }

        let device: ShuttleDevice
        let selection: Selection
    }

    private let driver = Driver()
    private let hotKey = SettingsHotKey()
    private let defaults = SharedDriverSettings.defaults
    private var server: DriverIPCServer?
    private var menuShortcutServer: DriverIPCServer?
    private var statusItem: NSStatusItem?
    private lazy var menuBarVisibility = SharedDriverSettings.menuBarVisibility(in: defaults)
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
        menuShortcutServer = DriverIPCServer.menuShortcuts(handler: AppMenuShortcuts.read(bundleID:))
        installStatusMenu()
        iconObservation = driver.$devices
            .map { devices -> ShuttleModel? in
                devices.isEmpty ? nil : AppIconChoice.connectedModel(for: devices)
            }
            .removeDuplicates()
            .sink { [weak self] model in
                self?.updateMenuBarIcon(for: model ?? .proV2)
                self?.updateMenuBarVisibility(hasConnectedDevice: model != nil)
            }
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
        menuShortcutServer = nil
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
            let nextCheck = driver.prepareSnapshot()
            return DriverResponse(snapshot: DriverSnapshot(
                devices: driver.devices, activity: driver.activity,
                detectedPID: driver.detectedApp?.processIdentifier,
                accessibilityGranted: driver.accessibilityGranted,
                hidError: driver.hidError, deviceErrors: driver.deviceErrors,
                shortcutError: shortcutError, recordedCombination: driver.recordedCombination,
                activeProfileIDsByDevice: driver.activeProfileIDsByDevice
            ), nextStatusCheck: nextCheck)
        case .updateMappings(let settings):
            driver.replaceMappings(with: settings)
        case .reconnect:
            driver.reconnect()
        case .requestAccessibility:
            DispatchQueue.main.async { [weak self] in self?.driver.requestAccessibilityAccess() }
        case .watchAccessibility:
            driver.refreshAccessibility()
        case .restart:
            if driver.refreshAccessibility() { return DriverResponse() }
            do {
                try DriverRelaunch.scheduleOpen(at: Bundle.main.bundleURL, inBackground: true)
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
            setMenuBarVisibility(visible ? .always : .never)
        case .setAlwaysShowMenuBarIcon(let alwaysShow):
            setMenuBarVisibility(alwaysShow ? .always : .whenConnected)
        case .setMenuBarVisibility(let visibility):
            setMenuBarVisibility(visibility)
        case .setProfileSwitchOverlay(let enabled):
            driver.setProfileSwitchOverlay(enabled)
        case .setCombinationCapture(let token, let model):
            driver.setCombinationCapture(token, model: model)
        case .appMenuShortcuts:
            return DriverResponse(error: String(localized: "App menus use a separate driver connection."))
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
        item.isVisible = false
        statusItem = item
    }

    private func setMenuBarVisibility(_ visibility: MenuBarVisibility) {
        menuBarVisibility = visibility
        updateMenuBarVisibility(hasConnectedDevice: !driver.devices.isEmpty)
    }

    private func updateMenuBarVisibility(hasConnectedDevice: Bool) {
        statusItem?.isVisible = menuBarVisibility.showsIcon(hasConnectedDevice: hasConnectedDevice)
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
        let target = driver.profileMenuTarget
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
            let appProfiles = target.map { driver.profiles(for: device, target: $0) } ?? []
            let manualProfiles = driver.manualProfiles(for: device)
            let followsAutomatically = driver.followsAutomaticProfiles(for: device, target: target)
            if !manualProfiles.isEmpty || appProfiles.count > 1 || !followsAutomatically {
                item.submenu = profileMenu(for: device, target: target, manualProfiles: manualProfiles,
                                           appProfiles: appProfiles, followsAutomatically: followsAutomatically)
            }
            item.isEnabled = item.submenu != nil
            return item
        }
    }

    private func profileMenu(for device: ShuttleDevice, target: NSRunningApplication?, manualProfiles: [AppProfile],
                             appProfiles: [AppProfile], followsAutomatically: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(profileItem(String(localized: "Resume Automatic Selection"), for: device,
                                 selection: .automatic, selected: followsAutomatically))
        if !manualProfiles.isEmpty {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: String(localized: "Manual Profiles")))
            let selectedID = driver.selectedManualProfileID(for: device)
            for profile in manualProfiles {
                menu.addItem(profileItem(profile.name, for: device, selection: .manual(profile.id),
                                         selected: profile.id == selectedID))
            }
        }
        if let target, appProfiles.count > 1 {
            menu.addItem(.separator())
            if let name = target.localizedName { menu.addItem(.sectionHeader(title: name)) }
            let activeID = driver.activeProfileID(for: device, target: target)
            for profile in appProfiles {
                menu.addItem(profileItem(profile.name, for: device, selection: .application(profile.id, target),
                                         selected: profile.id == activeID))
            }
        }
        return menu
    }

    private func profileItem(_ title: String, for device: ShuttleDevice, selection: ProfileChoice.Selection,
                             selected: Bool) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(selectProfile(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = ProfileChoice(device: device, selection: selection)
        item.state = selected ? .on : .off
        return item
    }

    @objc private func selectProfile(_ item: NSMenuItem) {
        guard let choice = item.representedObject as? ProfileChoice else { return }
        switch choice.selection {
        case .automatic:
            driver.resumeAutomaticProfilesFromMenu(for: choice.device)
        case .manual(let id):
            driver.selectManualProfileFromMenu(id, for: choice.device)
        case .application(let id, let target):
            driver.selectProfileFromMenu(id, for: choice.device, target: target)
        }
    }
}

DriverRelaunch.runHelperIfRequested()

let app = NSApplication.shared
let delegate = DriverDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
