import AppKit
import Combine

final class AppPreferences: ObservableObject {
    @Published private(set) var showsMenuBarIcon: Bool {
        didSet {
            defaults.set(showsMenuBarIcon, forKey: SharedDriverSettings.menuBarKey)
            onMenuBarVisibilityChanged?(showsMenuBarIcon)
        }
    }
    @Published private(set) var appIconChoice: AppIconChoice {
        didSet { defaults.set(appIconChoice.rawValue, forKey: Self.appIconKey) }
    }
    @Published private(set) var hidesDisconnectedDevices: Bool {
        didSet { defaults.set(hidesDisconnectedDevices, forKey: Self.deviceFilterKey) }
    }
    @Published private(set) var hidesProfilesForMissingApps: Bool {
        didSet { defaults.set(hidesProfilesForMissingApps, forKey: Self.profileFilterKey) }
    }
    @Published private(set) var sidebarWidth: Double {
        didSet { defaults.set(sidebarWidth, forKey: Self.sidebarWidthKey) }
    }
    @Published private(set) var showsMappingsAsList: Bool {
        didSet { defaults.set(showsMappingsAsList, forKey: Self.mappingViewKey) }
    }
    @Published private(set) var settingsShortcut: Shortcut
    @Published private(set) var isInstalling = false
    @Published var showsDriverSettings = false
    @Published var showsAccessibilitySetup = false

    var onMenuBarVisibilityChanged: ((Bool) -> Void)?
    var onRegisterShortcut: ((Shortcut) throws -> Void)?
    var onOpenDriver: ((URL, @escaping (Error?) -> Void) -> Void)?

    var isDriverInstalled: Bool { installer.isRunningFromApplications }
    var hasOfferedAccessibilitySetup: Bool { defaults.bool(forKey: Self.accessibilitySetupKey) }

    private static let appIconKey = "AppIconChoice"
    private static let accessibilitySetupKey = "HasOfferedDriverAccessibilitySetup"
    private static let deviceFilterKey = "HidesDisconnectedDevices"
    private static let profileFilterKey = "HidesProfilesForMissingApps"
    private static let sidebarWidthKey = "ProfileSidebarWidth"
    private static let mappingViewKey = "ShowsMappingsAsList"
    private let defaults: UserDefaults
    private let installer: DriverInstaller
    private let history: SettingsHistory?

    init(defaults: UserDefaults = .standard, bundleURL: URL = Bundle.main.bundleURL, history: SettingsHistory? = nil) {
        self.defaults = defaults
        self.history = history
        installer = DriverInstaller(source: bundleURL)
        showsMenuBarIcon = SharedDriverSettings.showsMenuBarIcon(in: defaults)
        appIconChoice = defaults.string(forKey: Self.appIconKey).flatMap(AppIconChoice.init(rawValue:)) ?? .automatic
        hidesDisconnectedDevices = defaults.bool(forKey: Self.deviceFilterKey)
        hidesProfilesForMissingApps = defaults.bool(forKey: Self.profileFilterKey)
        sidebarWidth = defaults.object(forKey: Self.sidebarWidthKey) == nil ? 215 : defaults.double(forKey: Self.sidebarWidthKey)
        showsMappingsAsList = defaults.bool(forKey: Self.mappingViewKey)
        settingsShortcut = SharedDriverSettings.shortcut(in: defaults)
    }

    func setMenuBarIconVisible(_ visible: Bool) {
        change(visible, at: \.showsMenuBarIcon, named: "Change Menu Bar Visibility")
    }

    func setAppIconChoice(_ choice: AppIconChoice) {
        change(choice, at: \.appIconChoice, named: "Change Dock Icon")
    }

    func setHidesDisconnectedDevices(_ hidden: Bool) {
        change(hidden, at: \.hidesDisconnectedDevices, named: "Change Device Filter")
    }

    func setHidesProfilesForMissingApps(_ hidden: Bool) {
        change(hidden, at: \.hidesProfilesForMissingApps, named: "Change Profile Filter")
    }

    func setSidebarWidth(_ width: Double) {
        change(width, at: \.sidebarWidth, named: "Resize Sidebar")
    }

    func setShowsMappingsAsList(_ asList: Bool) {
        change(asList, at: \.showsMappingsAsList, named: "Change Mapping View")
    }

    private func change<Value: Equatable>(
        _ value: Value, at property: ReferenceWritableKeyPath<AppPreferences, Value>, named name: String
    ) {
        let previous = self[keyPath: property]
        guard previous != value else { return }
        self[keyPath: property] = value
        history?.record(name, from: previous, to: value) { [weak self] in self?[keyPath: property] = $0 }
    }

    func setSettingsShortcut(_ shortcut: Shortcut) throws {
        let previous = settingsShortcut
        guard previous != shortcut else { return }
        try applySettingsShortcut(shortcut)
        history?.record("Change Settings Shortcut", from: previous, to: shortcut) { [weak self] in
            try self?.applySettingsShortcut($0)
        }
    }

    private func applySettingsShortcut(_ shortcut: Shortcut) throws {
        let encoded = try JSONEncoder().encode(shortcut)
        try onRegisterShortcut?(shortcut)
        settingsShortcut = shortcut
        defaults.set(encoded, forKey: SharedDriverSettings.shortcutKey)
    }

    func resetSettingsShortcut() throws {
        try setSettingsShortcut(SharedDriverSettings.defaultShortcut)
    }

    func presentAccessibilitySetup() {
        defaults.set(true, forKey: Self.accessibilitySetupKey)
        showsAccessibilitySetup = true
    }

    func offerDriverInstallation() {
        guard !isDriverInstalled, !isInstalling else { return }

        let existing = installer.destinationExists
        let alert = NSAlert()
        if existing {
            alert.messageText = "An installed copy was found"
            alert.informativeText = "Shuttle OSS found an app at \(installer.destination.path). Open it if it has the same code identity as this build."
            alert.addButton(withTitle: "Open Installed Copy")
        } else {
            alert.messageText = "Install Shuttle OSS"
            alert.informativeText = """
                Install the signed app and its USB driver in your Applications folder. The installed copy will open Settings when it starts.
                """
            alert.addButton(withTitle: "Install")
        }
        alert.addButton(withTitle: "Cancel")
        present(alert) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            DispatchQueue.main.async { self?.installOrOpen(existing: existing) }
        }
    }

    private func installOrOpen(existing: Bool) {
        guard !isInstalling else { return }
        isInstalling = true
        let installer = self.installer
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try existing ? installer.existingDriver() : installer.install() }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success(let url):
                    guard let open = self.onOpenDriver else {
                        self.isInstalling = false
                        return
                    }
                    open(url) { error in
                        self.isInstalling = false
                        if let error { self.presentInstallationError(error) }
                    }
                case .failure(let error):
                    self.isInstalling = false
                    self.presentInstallationError(error)
                }
            }
        }
    }

    private func presentInstallationError(_ error: Error) {
        let alert = NSAlert(error: error)
        alert.messageText = "Couldn’t install or open the driver"
        alert.informativeText = error.localizedDescription
        present(alert) { _ in }
    }

    private func present(_ alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = NSApp.keyWindow, window.attachedSheet == nil, window.sheetParent == nil {
            alert.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(alert.runModal())
        }
    }
}
