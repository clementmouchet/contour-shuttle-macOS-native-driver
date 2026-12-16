import AppKit
import Combine
import ServiceManagement

enum ActionTextField: Hashable {
    case typedText, description, websiteAddress

    var undoName: String {
        switch self {
        case .typedText: String(localized: "Edit Typed Text")
        case .description: String(localized: "Edit Description")
        case .websiteAddress: String(localized: "Edit Website URL")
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
    @Published private(set) var capturedCombination: ShuttleCombination?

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
    private let statusMonitor = SettingsStatusMonitor()
    private var refreshQueued = false
    private var refreshing = false
    private var launchInProgress = false
    private var driverRequested = true
    private var pendingMappings: MappingSettings?
    private var mappingRefreshInFlight = false
    private var pendingMenuBarVisibility: MenuBarVisibility?
    private var pendingProfileSwitchOverlay: Bool?
    private var needsReconnect = false
    private var mappingsChanged = false
    private var profileSwitchOverlayChanged = false
    private var combinationCaptureToken: UUID?
    private var preparedPresetEdits: [UUID: PreparedPresetEdit] = [:]
    private var presetEditJournal: PresetEditJournal

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.data(forKey: SharedDriverSettings.mappingsKey)
            .flatMap { try? JSONDecoder().decode(PresetEditStorage.self, from: $0) }
        settings = stored?.settings ?? SharedDriverSettings.mappings(in: defaults)
        presetEditJournal = stored?.journal ?? PresetEditJournal()
        // An edit may have reached preferences while the driver was unavailable.
        pendingMappings = settings
    }

    #if DOCUMENTATION_SCREENSHOTS
    convenience init(defaults: UserDefaults, settings: MappingSettings, snapshot: DriverSnapshot) {
        self.init(defaults: defaults)
        self.settings = settings
        self.snapshot = snapshot
    }
    #endif

    func startMonitoring() {
        guard !statusMonitor.isRunning else { return }
        statusMonitor.start(visible: NSApp.occlusionState.contains(.visible), pendingChanges: { [weak self] in
            guard let self, self.driverRequested else { return false }
            return (self.mappingsChanged && self.pendingMappings != nil) || self.pendingMenuBarVisibility != nil
                || self.pendingProfileSwitchOverlay != nil || self.needsReconnect
        }) { [weak self] in
            self?.refreshStatus()
        }
        refreshPermissions()
    }

    func setSettingsVisible(_ visible: Bool) {
        statusMonitor.setVisible(visible)
    }

    func stopMonitoring() {
        statusMonitor.stop()
        endCombinationCapture()
        // A quit can follow immediately after an edit. Deliver the saved mapping
        // before exiting so the driver keeps using it for the rest of the session.
        if mappingsChanged, driverRequested {
            let settings = self.settings
            queue.sync { _ = try? ipc.send(.updateMappings(settings)) }
        }
        if driverRequested, profileSwitchOverlayChanged {
            let enabled = defaults.bool(forKey: SharedDriverSettings.profileSwitchOverlayKey)
            queue.sync { _ = try? ipc.send(.setProfileSwitchOverlay(enabled)) }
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
        sendAccessibilityCommand(.requestAccessibility) { [weak self] error in
            if error != nil { self?.openAccessibilitySettings() }
            completion(error)
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func restartForAccessibility(completion: @escaping (Error?) -> Void) {
        sendAccessibilityCommand(.restart, completion: completion)
    }

    private func sendAccessibilityCommand(_ command: DriverCommand, completion: @escaping (Error?) -> Void) {
        send(command) { [weak self] error in
            self?.refreshStatus()
            completion(error)
        }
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

    func setMenuBarVisibility(_ visibility: MenuBarVisibility) {
        pendingMenuBarVisibility = visibility
        flushPendingChanges()
    }

    func setProfileSwitchOverlay(_ enabled: Bool) {
        profileSwitchOverlayChanged = true
        pendingProfileSwitchOverlay = enabled
        flushPendingChanges()
    }

    func registerShortcut(_ shortcut: Shortcut) throws {
        try queue.sync { try Self.check(ipc.send(.setShortcut(shortcut))) }
    }

    func addProfile(bundleID: String, name: String, startingPoint: ProfileStartingPoint) -> String {
        let usesBundleID = !bundleID.isEmpty && settings.profiles(for: bundleID).isEmpty
            && settings.profile(withID: bundleID) == nil
        let id = usesBundleID ? bundleID : UUID().uuidString
        let devices = Dictionary(uniqueKeysWithValues: ShuttleModel.allCases.map {
            ($0.rawValue, startingPoint.bindings(for: $0, in: settings))
        })
        var updated = settings
        updated.profiles.append(AppProfile(
            id: id, name: settings.uniqueProfileName(name), devices: devices,
            targetBundleID: usesBundleID ? nil : bundleID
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
        updated.profiles[index].isAutomaticDefault = nil
        replaceMappings(with: updated, undoName: String(localized: "Rebind Profile"))
        return true
    }

    func setAutomaticProfile(_ id: String) {
        var updated = settings
        guard updated.setAutomaticProfile(id) else { return }
        replaceMappings(with: updated, undoName: String(localized: "Set Automatic Default"))
    }

    func removeProfiles(_ ids: Set<String>) {
        var updated = settings
        updated.profiles.removeAll { ids.contains($0.id) }
        let count = settings.profiles.count - updated.profiles.count
        guard count > 0 else { return }
        let undoName = count == 1 ? String(localized: "Delete Profile") : String(localized: "Delete Profiles")
        replaceMappings(with: updated, undoName: undoName)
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

    func setCombinationAction(
        _ action: BindingAction?, for combination: ShuttleCombination, model: ShuttleModel, profileID: String?,
        textField: ActionTextField? = nil
    ) {
        var updated = settings
        updated.setCombinationAction(action, for: combination, model: model, profileID: profileID)
        let key = textField.map { CombinationTextEdit(model: model, profileID: profileID, combination: combination, field: $0) }
        let undoName = action == nil ? String(localized: "Reset Combination") : String(localized: "Change Combination")
        replaceMappings(with: updated, undoName: textField?.undoName ?? undoName, coalescingKey: key)
    }

    @discardableResult
    func beginCombinationCapture(for model: ShuttleModel) -> Bool {
        guard devices.contains(where: { $0.model == model }) else { return false }
        let token = UUID()
        capturedCombination = nil
        do {
            try queue.sync { try Self.check(ipc.send(.setCombinationCapture(token: token, model: model))) }
            combinationCaptureToken = token
            return true
        } catch {
            return false
        }
    }

    func endCombinationCapture() {
        guard combinationCaptureToken != nil else { return }
        combinationCaptureToken = nil
        capturedCombination = nil
        send(.setCombinationCapture(token: nil, model: nil))
    }

    func replaceMappings(
        with settings: MappingSettings, undoName: String, coalescingKey: AnyHashable? = nil
    ) {
        let previous = self.settings
        guard previous != settings else { return }
        do {
            try applyMappings(settings)
            history.record(undoName, from: previous, to: settings, coalescingKey: coalescingKey) { [weak self] in
                try self?.applyMappings($0)
            }
        } catch {
            NSApp?.presentError(error)
        }
    }

    func preparePresetEdit(_ proposal: PresetEditProposal, verifiedShortcuts: Bool = false,
                           physicalTransfers: [ShuttlePhysicalBindingTransfer] = [],
                           usesRequestedNotesOnly: Bool = false) throws -> PresetEditReview {
        let draft = try PreparedPresetEdit(proposal, current: settings, verifiedShortcuts: verifiedShortcuts,
                                           physicalTransfers: physicalTransfers, usesRequestedNotesOnly: usesRequestedNotesOnly)
        preparedPresetEdits[draft.review.id] = draft
        return draft.review
    }

    func discardPresetEdit(_ id: UUID) {
        preparedPresetEdits.removeValue(forKey: id)
    }

    func applyPresetEdit(_ id: UUID) throws -> PresetEditReceipt {
        if let entry = presetEditJournal.entries.first(where: { $0.receipt.id == id }) {
            return .init(id: id, changedRows: entry.receipt.changedRows, driverRefreshPending: isMappingRefreshPending)
        }
        guard let draft = preparedPresetEdits[id] else { throw PresetEditTransactionError.unavailableProposal }
        let refreshed = try draft.revalidated(in: settings)
        let receipt = PresetEditReceipt(id: id, changedRows: draft.review.rows.count, driverRefreshPending: true)
        var journal = presetEditJournal
        journal.record(.init(receipt: receipt, changes: refreshed.changes, applied: true))
        try applyMappings(refreshed.settings, journal: journal)
        preparedPresetEdits.removeValue(forKey: id)
        history.record(Self.presetEditUndoName, from: false, to: true) { [weak self] applied in
            try self?.setPresetEditApplied(applied, id: id)
        }
        return receipt
    }

    var settingsUndoName: String? {
        history.undoName ?? (latestAppliedPresetEdit != nil ? Self.presetEditUndoName : nil)
    }

    func undoSettingsChange() throws {
        if history.undoName != nil {
            try history.undo()
        } else if let entry = latestAppliedPresetEdit {
            try setPresetEditApplied(false, id: entry.receipt.id)
            // An old redo closure can carry a full mapping snapshot that includes this edit.
            history.discardRedo()
        }
    }

    private static var presetEditUndoName: String { String(localized: "Approved Preset Edits") }

    private var latestAppliedPresetEdit: PresetEditJournal.Entry? {
        presetEditJournal.entries.last(where: \.applied)
    }

    private var isMappingRefreshPending: Bool {
        pendingMappings != nil || mappingRefreshInFlight
    }

    private func setPresetEditApplied(_ applied: Bool, id: UUID) throws {
        var journal = presetEditJournal
        guard let index = journal.entries.firstIndex(where: { $0.receipt.id == id }),
              journal.entries[index].applied != applied else { throw PresetEditTransactionError.changedMappings }
        let updated = try journal.entries[index].changes.applying(to: settings, undo: !applied)
        journal.entries[index].applied = applied
        try applyMappings(updated, journal: journal)
    }

    private func applyMappings(_ settings: MappingSettings, journal: PresetEditJournal? = nil) throws {
        let journalToSave = journal ?? presetEditJournal
        let data = try JSONEncoder().encode(PresetEditStorage(settings: settings, journal: journalToSave))
        let key = SharedDriverSettings.mappingsKey
        if journal != nil {
            let previous = defaults.data(forKey: key)
            defaults.set(data, forKey: key)
            guard defaults.synchronize(), defaults.data(forKey: key) == data else {
                defaults.set(previous, forKey: key)
                defaults.synchronize()
                throw PresetEditTransactionError.unableToSave
            }
        } else {
            defaults.set(data, forKey: key)
        }
        self.settings = settings
        presetEditJournal = journalToSave
        mappingsChanged = true
        pendingMappings = settings
        flushPendingChanges()
    }

    private struct MappingTextEdit: Hashable {
        let model: ShuttleModel
        let profileID: String?
        let control: ShuttleControl
        let field: ActionTextField
    }

    private struct CombinationTextEdit: Hashable {
        let model: ShuttleModel
        let profileID: String?
        let combination: ShuttleCombination
        let field: ActionTextField
    }

    private func flushPendingChanges() {
        guard snapshot != nil else {
            statusMonitor.retryPendingChanges()
            return
        }
        if let mappings = pendingMappings, !mappingRefreshInFlight {
            pendingMappings = nil
            mappingRefreshInFlight = true
            send(.updateMappings(mappings)) { [weak self] error in
                guard let self else { return }
                self.mappingRefreshInFlight = false
                if error != nil, self.settings == mappings {
                    self.pendingMappings = mappings
                    self.statusMonitor.retryPendingChanges()
                } else if self.pendingMappings != nil {
                    self.flushPendingChanges()
                }
            }
        }
        if let visibility = pendingMenuBarVisibility {
            pendingMenuBarVisibility = nil
            send(.setMenuBarVisibility(visibility)) { [weak self] error in
                guard let self, error != nil, self.pendingMenuBarVisibility == nil,
                      SharedDriverSettings.menuBarVisibility(in: self.defaults) == visibility else { return }
                self.pendingMenuBarVisibility = visibility
                self.statusMonitor.retryPendingChanges()
            }
        }
        if let enabled = pendingProfileSwitchOverlay {
            pendingProfileSwitchOverlay = nil
            send(.setProfileSwitchOverlay(enabled)) { [weak self] error in
                guard let self, error != nil, self.pendingProfileSwitchOverlay == nil,
                      self.defaults.bool(forKey: SharedDriverSettings.profileSwitchOverlayKey) == enabled else { return }
                self.pendingProfileSwitchOverlay = enabled
                self.statusMonitor.retryPendingChanges()
            }
        }
        if needsReconnect {
            needsReconnect = false
            send(.reconnect)
        }
    }

    private func refreshStatus() {
        guard !refreshing else {
            refreshQueued = true
            return
        }
        statusMonitor.requesting()
        refreshing = true
        queue.async { [weak self] in
            guard let self else { return }
            let response = try? ipc.send(.status)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                defer {
                    self.refreshing = false
                    if self.refreshQueued {
                        self.refreshQueued = false
                        self.refreshStatus()
                    }
                }
                self.statusMonitor.received(response)
                if let result = response?.snapshot {
                    if self.snapshot != result { self.snapshot = result }
                    let capture = result.recordedCombination.flatMap { $0.token == self.combinationCaptureToken ? $0.combination : nil }
                    if self.capturedCombination != capture { self.capturedCombination = capture }
                    self.flushPendingChanges()
                } else if self.snapshot != nil,
                          NSRunningApplication.runningApplications(withBundleIdentifier: SharedDriverSettings.driverIdentifier).isEmpty {
                    self.snapshot = nil
                    self.endCombinationCapture()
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
