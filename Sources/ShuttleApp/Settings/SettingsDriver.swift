import AppKit
import Combine
import ServiceManagement

enum ActionTextField: Hashable {
    case typedText, description

    var undoName: String {
        switch self {
        case .typedText: String(localized: "Edit Typed Text")
        case .description: String(localized: "Edit Description")
        }
    }
}

/// Settings owns the saved configuration. The background app owns live device state.
final class SettingsDriver: ObservableObject {
    let history = SettingsHistory()
    @Published private(set) var settings: MappingSettings
    @Published private(set) var snapshot: DriverSnapshot?
    @Published private(set) var launchError: String?
    @Published private(set) var loginStatus: SMAppService.Status = .notRegistered

    var devices: [ShuttleDevice] { snapshot?.devices ?? [] }
    var activity: [UInt64: DeviceActivity] { snapshot?.activity ?? [:] }
    var detectedApp: NSRunningApplication? {
        snapshot?.detectedPID.flatMap { NSRunningApplication(processIdentifier: $0) }
    }
    var accessibilityGranted: Bool { snapshot?.accessibilityGranted ?? false }
    var accessibilityDriverURL: URL {
        let runningDriverURL = NSRunningApplication.runningApplications(withBundleIdentifier: SharedDriverSettings.driverIdentifier)
            .lazy.compactMap(\.bundleURL).first
        return (runningDriverURL ?? SharedDriverSettings.driverURL(in: Bundle.main.bundleURL)).resolvingSymlinksInPath()
    }
    var hidError: String? { launchError ?? snapshot?.hidError }
    var deviceErrors: [UInt64: DeviceOpenError] { snapshot?.deviceErrors ?? [:] }
    var shortcutError: String? { snapshot?.shortcutError }

    private let defaults: UserDefaults
    private let ipc = DriverIPCClient()
    private let queue = DispatchQueue(label: "Shuttle OSS settings connection")
    private var timer: Timer?
    private var refreshing = false
    private var launchInProgress = false
    private var driverRequested = true
    private var pendingMappings: MappingSettings?
    private var pendingMenuBarVisibility: Bool?
    private var needsReconnect = false
    private var mappingsChanged = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = SharedDriverSettings.mappings(in: defaults)
    }

    #if DOCUMENTATION_SCREENSHOTS
    convenience init(defaults: UserDefaults, settings: MappingSettings, snapshot: DriverSnapshot) {
        self.init(defaults: defaults)
        self.settings = settings
        self.snapshot = snapshot
    }
    #endif

    func startMonitoring() {
        guard timer == nil else { return }
        refreshPermissions()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.refreshStatus() }
        timer.tolerance = 0.01
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
        refreshStatus()
    }

    func stopMonitoring() {
        timer?.invalidate()
        timer = nil
        // A quit can follow immediately after an edit. Deliver the saved mapping
        // before exiting so the driver keeps using it for the rest of the session.
        if mappingsChanged, driverRequested {
            let settings = self.settings
            queue.sync { _ = try? ipc.send(.updateMappings(settings)) }
        }
    }

    func startDriver(completion: @escaping (Error?) -> Void = { _ in }) {
        driverRequested = true
        guard !launchInProgress else { return }
        launchInProgress = true
        launchError = nil
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        let url = SharedDriverSettings.driverURL(in: Bundle.main.bundleURL)
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] application, error in
            DispatchQueue.main.async {
                self?.launchInProgress = false
                self?.launchError = error?.localizedDescription
                self?.refreshStatus()
                if let application {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                        guard let self, driverRequested, snapshot == nil, application.isTerminated else { return }
                        launchError = String(localized: "Shuttle OSS Driver stopped before it could connect.")
                    }
                }
                completion(error)
            }
        }
    }

    func refreshPermissions() {
        loginStatus = SharedDriverSettings.loginItem.status
        refreshStatus()
    }

    func migrateLegacyLoginItem() {
        let legacy = SMAppService.mainApp
        guard legacy.status == .enabled || legacy.status == .requiresApproval else { return }
        let driver = SharedDriverSettings.loginItem
        do {
            if driver.status == .notRegistered { try driver.register() }
            if driver.status == .enabled || driver.status == .requiresApproval { try legacy.unregister() }
        } catch {
            launchError = error.localizedDescription
        }
        refreshPermissions()
    }

    func setLaunchAtLogin(_ enabled: Bool) throws {
        let previous = loginStatus == .enabled || loginStatus == .requiresApproval
        guard previous != enabled else { return }
        try applyLaunchAtLogin(enabled)
        history.record(String(localized: "Change Launch at Login"), from: previous, to: enabled) { [weak self] in
            try self?.applyLaunchAtLogin($0)
        }
    }

    private func applyLaunchAtLogin(_ enabled: Bool) throws {
        defer { refreshPermissions() }
        let driver = SharedDriverSettings.loginItem
        let status = driver.status
        guard (status == .enabled || status == .requiresApproval) != enabled else { return }
        if enabled {
            try driver.register()
        } else {
            let applications = NSRunningApplication.runningApplications(withBundleIdentifier: SharedDriverSettings.driverIdentifier)
            try driver.unregister()
            restartAfterUnregistering(applications)
        }
    }

    private func restartAfterUnregistering(_ applications: [NSRunningApplication], attempts: Int = 25) {
        guard driverRequested, !applications.isEmpty else { return }
        if applications.allSatisfy(\.isTerminated) {
            startDriver()
        } else if attempts > 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.restartAfterUnregistering(applications, attempts: attempts - 1)
            }
        }
    }

    func reconnect() {
        if snapshot != nil { send(.reconnect) }
        else {
            needsReconnect = true
            startDriver()
        }
    }

    func requestAccessibilityAccess(completion: @escaping (Error?) -> Void) {
        send(.requestAccessibility, completion: completion)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
            send(.watchAccessibility)
        }
    }

    func restart(completion: @escaping (Error?) -> Void) {
        send(.restart, completion: completion)
    }

    func stopDriver(completion: @escaping (Error?) -> Void) {
        send(.stop) { [weak self] error in
            if error == nil {
                self?.driverRequested = false
                self?.snapshot = nil
            }
            completion(error)
        }
    }

    func setMenuBarVisible(_ visible: Bool) {
        pendingMenuBarVisibility = visible
        flushPendingChanges()
    }

    func registerShortcut(_ shortcut: Shortcut) throws {
        try queue.sync { try Self.check(ipc.send(.setShortcut(shortcut))) }
    }

    func addProfile(bundleID: String, name: String) -> String {
        if let existing = settings.profiles(for: bundleID).first { return existing.id }
        let idInUse = settings.profile(withID: bundleID) != nil
        let id = idInUse ? UUID().uuidString : bundleID
        let devices = Dictionary(uniqueKeysWithValues: ShuttleModel.allCases.map {
            ($0.rawValue, settings.bindings(for: $0, profileID: nil))
        })
        var updated = settings
        updated.profiles.append(AppProfile(
            id: id, name: name, devices: devices, targetBundleID: idInUse ? bundleID : nil
        ))
        replaceMappings(with: updated, undoName: String(localized: "Add Profile"))
        return id
    }

    func rebindProfile(_ id: String, to bundleID: String) -> Bool {
        guard !bundleID.isEmpty,
              let index = settings.profiles.firstIndex(where: { $0.id == id }) else { return false }
        guard settings.profiles[index].bundleID.caseInsensitiveCompare(bundleID) != .orderedSame else { return true }

        // Switch Profile actions use the profile ID, independent of the app it targets.
        var updated = settings
        updated.profiles[index].targetBundleID = id.caseInsensitiveCompare(bundleID) == .orderedSame ? nil : bundleID
        replaceMappings(with: updated, undoName: String(localized: "Rebind Profile"))
        return true
    }

    func removeProfile(_ id: String) {
        var updated = settings
        updated.profiles.removeAll { $0.id == id }
        replaceMappings(with: updated, undoName: String(localized: "Delete Profile"))
    }

    func setAction(
        _ action: BindingAction, for control: ShuttleControl, model: ShuttleModel, profileID: String?,
        textField: ActionTextField? = nil
    ) {
        guard settings.bindings(for: model, profileID: profileID)[control] != action else { return }
        var updated = settings
        updated.set(action, for: control, model: model, profileID: profileID)
        let key = textField.map { MappingTextEdit(model: model, profileID: profileID, control: control, field: $0) }
        replaceMappings(with: updated, undoName: textField?.undoName ?? String(localized: "Change Mapping"), coalescingKey: key)
    }

    func replaceMappings(
        with settings: MappingSettings, undoName: String, coalescingKey: AnyHashable? = nil
    ) {
        let previous = self.settings
        guard previous != settings else { return }
        applyMappings(settings)
        history.record(undoName, from: previous, to: settings, coalescingKey: coalescingKey) { [weak self] in
            self?.applyMappings($0)
        }
    }

    private func applyMappings(_ settings: MappingSettings) {
        self.settings = settings
        saveMappings()
    }

    private struct MappingTextEdit: Hashable {
        let model: ShuttleModel
        let profileID: String?
        let control: ShuttleControl
        let field: ActionTextField
    }

    private func saveMappings() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: SharedDriverSettings.mappingsKey)
            mappingsChanged = true
            pendingMappings = settings
            flushPendingChanges()
        }
    }

    private func flushPendingChanges() {
        guard snapshot != nil else { return }
        if let mappings = pendingMappings {
            pendingMappings = nil
            send(.updateMappings(mappings)) { [weak self] error in
                guard let self, error != nil, self.settings == mappings else { return }
                self.pendingMappings = mappings
            }
        }
        if let visible = pendingMenuBarVisibility {
            pendingMenuBarVisibility = nil
            send(.setMenuBarVisible(visible))
        }
        if needsReconnect {
            needsReconnect = false
            send(.reconnect)
        }
    }

    private func refreshStatus() {
        guard !refreshing else { return }
        refreshing = true
        queue.async { [weak self] in
            guard let self else { return }
            let result = try? ipc.send(.status).snapshot
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.refreshing = false
                if let result {
                    if self.snapshot != result { self.snapshot = result }
                    self.flushPendingChanges()
                } else if self.snapshot != nil,
                          NSRunningApplication.runningApplications(withBundleIdentifier: SharedDriverSettings.driverIdentifier).isEmpty {
                    self.snapshot = nil
                }
            }
        }
    }

    private func send(_ command: DriverCommand, completion: @escaping (Error?) -> Void = { _ in }) {
        queue.async { [weak self] in
            guard let self else { return }
            do {
                try Self.check(ipc.send(command))
                DispatchQueue.main.async { completion(nil) }
            } catch {
                DispatchQueue.main.async { completion(error) }
            }
        }
    }

    private static func check(_ response: DriverResponse) throws {
        if let error = response.error { throw CommandError(message: error) }
    }

    private struct CommandError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
}
