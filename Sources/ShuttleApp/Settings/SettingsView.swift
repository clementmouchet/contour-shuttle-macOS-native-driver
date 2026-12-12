import AppKit
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    static let windowIdentifier = NSUserInterfaceItemIdentifier("ContourShuttleSettings")
    private static let sidebarDividerWidth: CGFloat = 8
    private static let draftSidebarWidth: CGFloat = 290

    private struct PreviewScope: Hashable {
        let model: ShuttleModel
        let profileID: String?
    }

    @ObservedObject var driver: SettingsDriver
    @ObservedObject var desktop: AppPreferences
    private let allowsAutomaticAccessibilitySetup: Bool
    @StateObject private var recorder = ShortcutRecorder()
    @GestureState private var sidebarDragOffset: CGFloat = 0
    @ViewState private var applicationIcons = ApplicationIconCache()
    @ViewState private var deleteProfileMonitor: Any?
    @ViewState private var model = ShuttleModel.express
    @ViewState private var profileSelection = ProfileSidebarSelection()
    @ViewState private var showsProfileSearch = false
    @ViewState private var profileSearch = ""
    @ViewState private var control = ShuttleControl.jog(1)
    @ViewState private var showMacros = false
    @ViewState private var showCombinations = false
    @ViewState private var alert: String?
    @ViewState private var importRequest: SettingsImportView.Request?
    @ViewState private var studioImportRequest: StudioPresetImportView.Request?
    @ViewState private var profileCreation: ProfileCreationRequest?
    @ViewState private var showsDraftSidebar = true
    @ViewState private var draftSessions: [String?: AppleIntelligenceDraftView.Session] = [:]
    @ViewState private var pendingDrafts: [String?: AppleIntelligenceDraftRevision] = [:]
    @ViewState private var draftFocus: [PreviewScope: DiagramPreview.Entry.ID] = [:]
    @ViewState private var choosingImportFile = false
    @ViewState private var readingStudioPreset = false
    @ViewState private var importSummary: String?

    init(driver: SettingsDriver, desktop: AppPreferences, allowsAutomaticAccessibilitySetup: Bool = true) {
        self.driver = driver
        self.desktop = desktop
        self.allowsAutomaticAccessibilitySetup = allowsAutomaticAccessibilitySetup
    }

    #if DOCUMENTATION_SCREENSHOTS
    init(driver: SettingsDriver, desktop: AppPreferences, model: ShuttleModel, profileID: String, control: ShuttleControl) {
        self.init(driver: driver, desktop: desktop, allowsAutomaticAccessibilitySetup: false)
        _model = ViewState(wrappedValue: model)
        _profileSelection = ViewState(wrappedValue: ProfileSidebarSelection(primaryID: profileID))
        _control = ViewState(wrappedValue: control)
    }
    #endif

    private var accent: Color { .accentColor }

    private var modelDevices: [ShuttleDevice] { driver.devices.filter { $0.model == model } }

    private var activeProfileIDs: Set<String?> {
        guard let snapshot = driver.snapshot else { return [] }
        let devices = modelDevices
        if let reportedProfiles = snapshot.activeProfileIDsByDevice, !devices.isEmpty {
            return Set(devices.map { reportedProfiles[$0.id] })
        }
        let target = driver.detectedApp.flatMap { $0.isTerminated ? nil : $0.bundleIdentifier }
        return [driver.settings.automaticProfile(for: target, model: model)?.id]
    }

    private var modelActivities: [DeviceActivity] { modelDevices.compactMap { driver.activity[$0.id] } }

    private var liveActivity: DeviceActivity {
        let devices = modelActivities
        return DeviceActivity(
            buttons: devices.reduce(into: []) { $0.formUnion($1.buttons) },
            shuttlePosition: devices.first { $0.shuttlePosition != 0 }?.shuttlePosition ?? 0,
            jogDirection: devices.first { $0.jogDirection != 0 }?.jogDirection ?? 0,
            shuttleMovement: devices.compactMap(\.shuttleMovement).first,
            shuttleTransitions: devices.reduce(into: []) { $0.formUnion($1.shuttleTransitions) }
        )
    }

    private var profileID: String? { profileSelection.primaryID }

    private var selectedProfile: AppProfile? { driver.settings.profile(withID: profileID) }

    private typealias ProfileGroup = (letter: String, profiles: [AppProfile])

    private var visibleProfileGroups: [ProfileGroup] {
        let activeProfiles = activeProfileIDs
        return profileGroups(driver.settings.profiles.filter { isVisible($0, activeProfiles: activeProfiles) }.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        })
    }

    private var profileSearchQuery: String { profileSearch.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func filterProfileGroups(_ groups: [ProfileGroup]) -> [ProfileGroup] {
        let query = profileSearchQuery
        guard !query.isEmpty else { return groups }
        return groups.compactMap { group in
            let matches = group.profiles.filter {
                $0.name.localizedStandardContains(query) || $0.bundleID.localizedStandardContains(query)
                    || applicationIcons.name(for: $0.bundleID)?.localizedStandardContains(query) == true
            }
            return matches.isEmpty ? nil : (group.letter, matches)
        }
    }

    private var filteredProfileIDs: [String] {
        filterProfileGroups(visibleProfileGroups).flatMap { $0.profiles.map(\.id) }
    }

    private var profileName: String { selectedProfile?.name ?? MappingSettings.defaultProfileDisplayName }

    private var deviceBindings: DeviceBindings {
        driver.settings.bindings(for: model, profileID: profileID)
    }

    private var action: Binding<BindingAction> {
        let (control, model, profileID) = (control, model, profileID)
        return Binding(
            get: { driver.settings.bindings(for: model, profileID: profileID)[control] },
            set: { driver.setAction($0, for: control, model: model, profileID: profileID) }
        )
    }

    var body: some View {
        let connectedModels = Set(driver.devices.map(\.model))
        let detectedModels = connectedModels.union(driver.deviceErrors.values.map(\.model))
        let visibleModels = desktop.hidesDisconnectedDevices
            ? ShuttleModel.allCases.filter(detectedModels.contains) : ShuttleModel.allCases
        let groups = visibleProfileGroups
        GeometryReader { geometry in
            let minimum: CGFloat = 185
            let mainWidth: CGFloat = desktop.mappingViewMode == .preview && showsDraftSidebar
                ? 470 + Self.draftSidebarWidth : 600
            let maximum = max(minimum, min(460, geometry.size.width - Self.sidebarDividerWidth - mainWidth))
            let limits = minimum...maximum
            let baseWidth = constrainedSidebarWidth(desktop.sidebarWidth, limits: limits)
            let width = constrainedSidebarWidth(baseWidth + sidebarDragOffset, limits: limits)
            HStack(spacing: 0) {
                sidebar(profileGroups: filterProfileGroups(groups), devices: visibleModels, connectedModels: connectedModels).frame(width: width)
                sidebarDivider(baseWidth: baseWidth, width: width, limits: limits)
                settingsPane
            }
        }
        .nativeSettingsButton(fallback: .automatic)
        .frame(minWidth: 880, maxWidth: .infinity, minHeight: 610, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .alert("Shuttle OSS", isPresented: Binding(
            get: { alert != nil }, set: { if !$0 { alert = nil } }
        )) {
            Button("OK", role: .cancel) { alert = nil }
        } message: {
            Text(verbatim: alert ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            recorder.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            applicationIcons = ApplicationIconCache()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { _ in
            reviewNextOpenedFile()
            offerAccessibilitySetupIfNeeded()
        }
        .onChange(of: canOfferAccessibilitySetup, initial: true) { _, _ in offerAccessibilitySetupIfNeeded() }
        .onChange(of: desktop.pendingImportURLs, initial: true) { _, _ in reviewNextOpenedFile() }
        .onChange(of: importPresentationBusy) { _, _ in reviewNextOpenedFile() }
        .onChange(of: groups.flatMap { $0.profiles.map(\.id) }) { _, ids in
            let previousID = profileID
            profileSelection.retainVisible(ids)
            if profileID != previousID {
                recorder.stop()
                driver.history.finishCoalescing()
            }
        }
        .onChange(of: visibleModels, initial: true) { _, models in
            if !models.contains(model), let replacement = models.first { selectModel(replacement) }
        }
        .onAppear(perform: monitorProfileDeletion)
        .onDisappear {
            recorder.stop()
            if let deleteProfileMonitor { NSEvent.removeMonitor(deleteProfileMonitor) }
            deleteProfileMonitor = nil
        }
        .sheet(isPresented: $showMacros) {
            MacroEditor(macros: driver.settings.macros ?? [], profiles: driver.settings.profiles) { macros in
                var settings = driver.settings
                settings.macros = macros.isEmpty ? nil : macros
                driver.replaceMappings(with: settings, undoName: String(localized: "Edit Macros"))
            }
        }
        .sheet(isPresented: $showCombinations) {
            ShuttleCombinationEditor(driver: driver, model: model, profileID: profileID)
        }
        .sheet(isPresented: $desktop.showsDriverSettings) {
            DriverSettingsView(driver: driver, desktop: desktop)
        }
        .sheet(isPresented: $desktop.showsAccessibilitySetup) {
            AccessibilitySetupView(driver: driver, desktop: desktop)
        }
        .sheet(item: $importRequest, onDismiss: showImportSummary) { request in
            SettingsImportView(request: request, currentSettings: driver.settings, onImport: applyImport)
        }
        .sheet(item: $studioImportRequest) { request in
            StudioPresetImportView(request: request) { plan, bundleID in
                applyStudioImport(plan, named: request.preset.name, applicationBundleID: bundleID)
            }
        }
        .sheet(item: $profileCreation) { request in
            ProfileCreationView(request: request) { name, startingPoint in
                selectProfile(driver.addProfile(bundleID: request.bundleID, name: name, startingPoint: startingPoint))
            }
        }
    }

    private var settingsPane: some View {
        let scope = PreviewScope(model: model, profileID: profileID)
        let draft = pendingDrafts[scope.profileID]
        let showsDraftPreview = desktop.mappingViewMode == .preview && showsDraftSidebar
        let newProfile = showsDraftPreview ? draftSessions[scope.profileID]?.newProfilePreview : nil
        let visibleDraft = showsDraftPreview && (newProfile != nil || draft?.review.models.contains(model) == true)
            && draft?.review.matches(driver.settings) == true ? draft : nil
        return VStack(spacing: 0) {
            header(draft: visibleDraft, newProfile: newProfile)
            if let message = driver.hidError { hidNotice(message) }
            ForEach(driver.deviceErrors.keys.sorted(), id: \.self) { id in
                if let error = driver.deviceErrors[id], error.model == model { hidNotice(error.message) }
            }
            if driver.snapshot != nil && !driver.accessibilityGranted { accessibilityNotice }
            Divider()
            if desktop.mappingViewMode == .preview {
                previewPane(scope: scope, draft: draft, visibleDraft: visibleDraft,
                            startingPoint: newProfile.map { $0.startingPoint ?? .blank })
            } else {
                HStack(spacing: 0) {
                    if desktop.mappingViewMode == .list {
                        MappingTable(
                            model: model, bindings: deviceBindings, activity: liveActivity,
                            transitions: clockwiseTransitions + counterclockwiseTransitions + directTransitions,
                            selection: Binding(get: { control }, set: { if let selected = $0 { selectControl(selected) } })
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        devicePanel
                    }
                    Divider()
                    inspector.frame(width: 265)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func previewPane(
        scope: PreviewScope, draft: AppleIntelligenceDraftRevision?, visibleDraft: AppleIntelligenceDraftRevision?,
        startingPoint: ProfileStartingPoint?
    ) -> some View {
        let current = driver.settings
        let previewSettings = visibleDraft.map {
            SettingsMerge(current: current, incoming: $0.imported.settings).settings
        } ?? current
        let previewProfileID = visibleDraft?.imported.settings.profiles.first?.id ?? profileID
        let seed = visibleDraft == nil ? startingPoint : nil
        let combinationProfileID = seed == nil ? previewProfileID : nil
        return HStack(spacing: 0) {
            DevicePreviewView(
                model: model, bindings: seed?.bindings(for: model, in: current)
                    ?? previewSettings.bindings(for: model, profileID: previewProfileID),
                activity: liveActivity, deviceActivities: modelActivities,
                combinations: seed?.combinations(for: model, in: current)
                    ?? previewSettings.combinationActions(for: model, profileID: previewProfileID),
                activeCombinations: seed == .blank ? []
                    : Set(previewSettings.activeCombinationActions(for: model, profileID: combinationProfileID).keys),
                onSelect: selectControl, onFocus: { draftFocus[scope] = $0 }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(scope)
            .onAppear { draftFocus[scope] = nil }
            if showsDraftSidebar {
                Divider()
                AppleIntelligenceDraftView(
                    model: model, profileID: profileID, profileName: profileName,
                    profileBundleID: selectedProfile?.bundleID,
                    session: Binding(get: { draftSessions[scope.profileID] ?? AppleIntelligenceDraftView.Session() },
                                     set: { draftSessions[scope.profileID] = $0 }),
                    draft: draft?.review,
                    browseApplication: chooseProfileApplication,
                    unavailableReason: { AppleIntelligenceDraftModel.unavailableReason },
                    generate: { messages, target, models, activity in
                        try await generateDraft(messages, target: target, models: models, scope: scope, activity: activity)
                    },
                    onDraft: { pendingDrafts[scope.profileID] = $0 },
                    onApplyDraft: { session in applySidebarDraft(for: scope.profileID, session: session) },
                    onDiscardDraft: { pendingDrafts[scope.profileID] = nil },
                    onClose: { showsDraftSidebar = false }
                )
                .frame(width: Self.draftSidebarWidth)
                .id(scope.profileID)
            }
        }
    }

    private func constrainedSidebarWidth(_ width: CGFloat, limits: ClosedRange<CGFloat>) -> CGFloat {
        min(max(width, limits.lowerBound), limits.upperBound)
    }

    private func sidebarDivider(baseWidth: CGFloat, width: CGFloat, limits: ClosedRange<CGFloat>) -> some View {
        Color.clear
            .overlay { Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1) }
            .frame(width: Self.sidebarDividerWidth)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .updating($sidebarDragOffset) { value, offset, _ in offset = value.translation.width }
                .onEnded { value in
                    desktop.setSidebarWidth(constrainedSidebarWidth(baseWidth + value.translation.width, limits: limits))
                })
            .accessibilityElement()
            .accessibilityLabel("Profile Sidebar Width")
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: desktop.setSidebarWidth(constrainedSidebarWidth(width + 24, limits: limits))
                case .decrement: desktop.setSidebarWidth(constrainedSidebarWidth(width - 24, limits: limits))
                @unknown default: break
                }
            }
    }

    private func sidebar(profileGroups: [ProfileGroup], devices: [ShuttleModel], connectedModels: Set<ShuttleModel>) -> some View {
        let selectedResults = profileSelection.ids.intersection(profileGroups.flatMap { $0.profiles.map(\.id) })
        let activeProfiles = activeProfileIDs
        let defaultName = MappingSettings.defaultProfileDisplayName
        let searchTitle: LocalizedStringKey = showsProfileSearch ? "Hide Profile Search" : "Search Profiles"
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        sectionLabel("Devices")
                        Spacer()
                        filterMenu("Device Filters", toggleTitle: "Hide Disconnected Devices", isEnabled: Binding(
                            get: { desktop.hidesDisconnectedDevices }, set: desktop.setHidesDisconnectedDevices
                        ))
                    }
                    .padding(.top, 8)
                    if devices.isEmpty {
                        Text("No devices connected")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 8)
                    }
                    ForEach(devices) { item in
                        SidebarRow(
                            title: item.name,
                            icon: .device(item),
                            selected: model == item, connected: connectedModels.contains(item)
                        ) { selectModel(item) }
                    }

                    HStack(spacing: 4) {
                        sectionLabel("Profiles")
                        Spacer()
                        Menu {
                            Button("New Manual Profile…") {
                                beginProfileCreation(bundleID: "", name: "")
                            }
                            Divider()
                            applicationChoices()
                        } label: {
                            Image(systemName: "plus")
                                .imageScale(.small)
                                .frame(width: 22, height: 22)
                        }
                        .nativeSettingsMenu(compact: true)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Add profile")
                        .help("Add profile")
                        filterMenu("Profile Filters", toggleTitle: "Hide Profiles for Missing Apps", isEnabled: Binding(
                            get: { desktop.hidesProfilesForMissingApps }, set: desktop.setHidesProfilesForMissingApps
                        ))
                        Button {
                            if showsProfileSearch { closeProfileSearch() }
                            else { showsProfileSearch = true }
                        } label: {
                            Label(searchTitle, systemImage: "magnifyingglass")
                                .labelStyle(.iconOnly)
                                .foregroundStyle(showsProfileSearch ? Color.accentColor : .secondary)
                                .frame(width: 21, height: 24)
                                .nativeSettingsGlass(in: Circle(),
                                                     tint: showsProfileSearch ? .accentColor.opacity(0.12) : nil)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(showsProfileSearch ? .isSelected : [])
                        .help(Text(searchTitle))
                    }
                    .padding(.top, 18)

                    SidebarRow(title: defaultName, icon: .symbol("square.grid.2x2"),
                               selected: profileID == nil, active: activeProfiles.contains(nil)) {
                        selectProfile(nil)
                    }
                    .contextMenu {
                        Button("Duplicate as Manual Profile") { duplicateProfile(nil) }
                    }
                    if showsProfileSearch {
                        ProfileSearchField(text: $profileSearch, onDismiss: closeProfileSearch)
                            .frame(height: 22)
                            .padding(.horizontal, SidebarRow.horizontalPadding)
                            .frame(height: SidebarRow.height)
                    }
                    if !profileSearchQuery.isEmpty && profileGroups.isEmpty && !defaultName.localizedStandardContains(profileSearchQuery) {
                        Text("No profiles match your filter.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 8)
                            .padding(.vertical, 4)
                    }
                    ForEach(profileGroups, id: \.letter) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            sectionLabel(LocalizedStringKey(group.letter))
                                .padding(.top, 6)
                                .accessibilityAddTraits(.isHeader)

                            ForEach(group.profiles) { profile in
                                profileRow(profile, selectedResults: selectedResults, active: activeProfiles.contains(profile.id))
                            }
                        }
                    }
                }
                .padding(12)
            }

            Divider().padding(.horizontal, 13)
            VStack(alignment: .leading, spacing: 9) {
                settingsFilesMenu
                Button("Macros…", systemImage: "list.bullet.rectangle") { showMacros = true }
                    .nativeSettingsButton()
                Button("Driver Settings…", systemImage: "gearshape") { desktop.showsDriverSettings = true }
                    .nativeSettingsButton()
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(.regularMaterial)
    }

    private func closeProfileSearch() {
        profileSearch = ""
        showsProfileSearch = false
    }

    private func profileGroups(_ profiles: [AppProfile]) -> [ProfileGroup] {
        let locale = Locale(identifier: "en_US_POSIX")
        let grouped = Dictionary(grouping: profiles) { profile in
            let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: locale)
            guard let initial = name.uppercased().first, initial.isASCII, initial.isLetter else { return "#" }
            return String(initial)
        }
        return "ABCDEFGHIJKLMNOPQRSTUVWXYZ#".compactMap { initial in
            let letter = String(initial)
            return grouped[letter].map { (letter, $0) }
        }
    }

    private func profileRow(_ profile: AppProfile, selectedResults: Set<String>, active: Bool) -> some View {
        let hasAlternates = driver.settings.profiles(for: profile.bundleID).count > 1
        let automaticDefault = hasAlternates && driver.settings.automaticProfile(for: profile.bundleID)?.id == profile.id
        let selected = profileSelection.ids.contains(profile.id)
        let removeSelection = selectedResults.contains(profile.id) && selectedResults.count > 1
        let removeTitle: LocalizedStringKey = removeSelection ? "Delete Selected Profiles" : "Remove Profile"
        return SidebarRow(title: profile.name, icon: .application(applicationIcons.icon(for: profile.bundleID)),
                          selected: selected, automaticDefault: automaticDefault, active: active) {
            clickProfile(profile.id)
        }
        .contextMenu {
            if !removeSelection {
                if hasAlternates {
                    Button("Set as Automatic Default") { driver.setAutomaticProfile(profile.id) }
                        .disabled(profile.isAutomaticDefault == true)
                }
                Button("Duplicate Profile") { duplicateProfile(profile) }
                Button("Rename Profile…") { renameProfile(profile) }
                Menu("Rebind to Application") {
                    applicationChoices(rebinding: profile)
                }
                Divider()
            }
            Button(removeTitle, role: .destructive) {
                removeProfiles(removeSelection ? selectedResults : [profile.id])
            }
        }
    }

    private func sectionLabel(_ label: LocalizedStringKey) -> some View {
        Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 8)
    }

    private func filterMenu(_ title: LocalizedStringKey, toggleTitle: LocalizedStringKey, isEnabled: Binding<Bool>) -> some View {
        Menu {
            Toggle(toggleTitle, isOn: isEnabled)
        } label: {
            Image(systemName: isEnabled.wrappedValue ? "line.3.horizontal.decrease.circle.fill"
                                                    : "line.3.horizontal.decrease.circle")
                .frame(width: 22, height: 22)
        }
        .nativeSettingsMenu(compact: true)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(title)
        .help(title)
    }

    private var settingsFilesMenu: some View {
        Menu {
            Button("Agents and Apple Intelligence…", systemImage: "sparkles") {
                openDraftSidebar()
            }
            Divider()
            Menu("Import Settings") {
                Button("Any Supported Format…") { importSettings() }
                Divider()
                ForEach(SettingsFormat.allCases, id: \.self) { format in
                    Button("\(format.name)…") { importSettings(format) }
                }
                Button("Ulanzi Studio Preset…") { importSettings(studioOnly: true) }
            }
            .disabled(readingStudioPreset)
            Divider()
            Menu("Export All Settings") {
                exportFormats(profileOnly: false)
            }
            Menu("Export Current Profile") {
                exportFormats(profileOnly: true)
            }
        } label: {
            Label("Settings Files", systemImage: "folder")
        }
        .nativeSettingsMenu()
        .fixedSize()
    }

    private func exportFormats(profileOnly: Bool) -> some View {
        ForEach(SettingsFormat.allCases, id: \.self) { format in
            Button("\(format.name)…") { exportSettings(format, profileOnly: profileOnly) }
        }
    }

    private static let studioExtensions = ["ulanzideckprofile", "zip"]

    private var importPresentationBusy: Bool {
        choosingImportFile || readingStudioPreset || importRequest != nil || studioImportRequest != nil
            || importSummary != nil || alert != nil || profileCreation != nil || showMacros || showCombinations
            || desktop.showsDriverSettings || desktop.showsAccessibilitySetup
    }

    private var visibleSettingsWindow: NSWindow? {
        NSApp.windows.first { $0.identifier == Self.windowIdentifier && $0.isVisible }
    }

    private var canOfferAccessibilitySetup: Bool {
        allowsAutomaticAccessibilitySetup && driver.snapshot != nil && !driver.accessibilityGranted
            && !desktop.hasOfferedAccessibilitySetup && desktop.pendingImportURLs.isEmpty && !importPresentationBusy
    }

    private func offerAccessibilitySetupIfNeeded() {
        guard canOfferAccessibilitySetup else { return }
        DispatchQueue.main.async {
            guard canOfferAccessibilitySetup, let window = visibleSettingsWindow, window.attachedSheet == nil else { return }
            desktop.presentAccessibilitySetup()
        }
    }

    private func reviewNextOpenedFile() {
        guard !desktop.pendingImportURLs.isEmpty else { return }
        DispatchQueue.main.async {
            guard !importPresentationBusy, !desktop.pendingImportURLs.isEmpty,
                  let window = visibleSettingsWindow,
                  window.attachedSheet == nil else { return }
            recorder.stop()
            reviewSettingsFile(desktop.pendingImportURLs.removeFirst())
        }
    }

    private func importSettings(_ expectedFormat: SettingsFormat? = nil, studioOnly: Bool = false) {
        recorder.stop()
        guard !importPresentationBusy, let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        let studioTypes = [UTType(filenameExtension: "ulanziDeckProfile")
            ?? UTType(importedAs: "io.github.clementmouchet.dial-oss.ulanzi-studio-preset", conformingTo: .archive), .zip]
        panel.title = studioOnly ? String(localized: "Import Ulanzi Studio Preset")
            : expectedFormat.map { String(localized: "Import \($0.name)") } ?? String(localized: "Import Settings")
        panel.allowedContentTypes = studioOnly ? studioTypes
            : expectedFormat.map { [$0.contentType] } ?? (SettingsFormat.allCases.map(\.contentType) + studioTypes)
        panel.canChooseDirectories = false
        choosingImportFile = true
        panel.beginSheetModal(for: window) { response in
            DispatchQueue.main.async {
                defer { choosingImportFile = false }
                guard response == .OK, let url = panel.url else { return }
                if studioOnly || (expectedFormat == nil && Self.studioExtensions.contains(url.pathExtension.lowercased())) {
                    readStudioPreset(url)
                } else {
                    reviewSettingsFile(url, expectedFormat: expectedFormat)
                }
            }
        }
    }

    private func reviewSettingsFile(_ url: URL, expectedFormat: SettingsFormat? = nil) {
        do {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let format = try SettingsFormat(url: url)
            if let expectedFormat, format != expectedFormat { throw SettingsFileError.invalidFormat }
            let imported = try format.decode(Data(contentsOf: url, options: .mappedIfSafe))
            importRequest = SettingsImportView.Request(filename: url.lastPathComponent, format: format, imported: imported)
        } catch {
            alert = String(localized: "Couldn’t open “\(url.lastPathComponent)”. \(error.localizedDescription)")
        }
    }

    private func readStudioPreset(_ url: URL) {
        readingStudioPreset = true
        let initialModel = model
        let loading = Task.detached(priority: .userInitiated) {
            let archive = try UlanziPresetArchive.read(url)
            return try UlanziStudioPreset.decode(
                profileManifest: archive.profileManifest, pageManifest: archive.pageManifest,
                fallbackName: url.deletingPathExtension().lastPathComponent
            )
        }
        Task { @MainActor in
            defer { readingStudioPreset = false }
            do {
                studioImportRequest = StudioPresetImportView.Request(
                    filename: url.lastPathComponent, preset: try await loading.value, initialModel: initialModel
                )
            } catch {
                alert = error.localizedDescription
            }
        }
    }

    private func applyStudioImport(_ plan: StudioShuttleImport, named name: String, applicationBundleID: String?) {
        let current = driver.settings
        let incoming = plan.makeSettings(name: current.uniqueProfileName(name),
                                         applicationBundleID: applicationBundleID)
        let merge = SettingsMerge(current: current, incoming: incoming)
        driver.replaceMappings(with: merge.settings, undoName: String(localized: "Import Ulanzi Studio Preset"))
        selectModel(plan.model)
        selectProfile(incoming.profiles.first?.id)
        if let first = plan.rows.first { selectControl(first.destination) }
    }

    private func generateDraft(
        _ messages: [AppleIntelligenceDraftMessage], target: AppleIntelligenceDraftTarget, models: [ShuttleModel],
        scope: PreviewScope, activity: @escaping AppleIntelligenceDraftActivity.Reporter
    ) async throws -> AppleIntelligenceDraftView.Response {
        let saved = driver.settings
        let assistantStrategy = AppleIntelligenceDraftModel.Strategy.configured
        let focusAtStart = draftFocus[scope]
        let pending = pendingDrafts[scope.profileID]
        if let review = pending?.review, !review.matches(saved) { throw DraftWorkspaceError.changedMappings }
        let working = pending.map { SettingsMerge(current: saved, incoming: $0.imported.settings).settings } ?? saved
        let stagedProfileID = pending?.imported.settings.profiles.first?.id
        let targetName: String = switch target {
        case .existing(let id): saved.profile(withID: id)?.name ?? MappingSettings.defaultProfileDisplayName
        case .newProfile(let name, _, _): name
        }
        let targetBundleID: String? = switch target {
        case .existing(let id): saved.profile(withID: id)?.bundleID
        case .newProfile(_, let bundleID, _): bundleID
        }
        let workingProfileID: String? = switch target {
        case .existing(let id): id
        case .newProfile: stagedProfileID
        }
        let startingPoint: ProfileStartingPoint? = if case .newProfile(_, _, let point) = target { point } else { nil }
        let editTarget = stagedProfileID.map { AppleIntelligenceDraftTarget.existing(profileID: $0) } ?? target
        let original = pending.map { pending in
            var baseline = saved
            if let startingPoint, var profile = pending.imported.settings.profiles.first, saved.profile(withID: profile.id) == nil {
                profile.devices = Dictionary(uniqueKeysWithValues: ShuttleModel.allCases.map {
                    ($0.rawValue, startingPoint.bindings(for: $0, in: saved))
                })
                baseline.profiles.append(profile)
            }
            return baseline
        }
        let contextSeed = stagedProfileID == nil ? startingPoint : nil
        let baselineModels = startingPoint == .allApplications ? ShuttleModel.allCases : models
        let baselines = baselineModels.map {
            AppleIntelligenceDraftReview.Baseline(settings: saved, model: $0, profileID: workingProfileID, startingPoint: startingPoint)
        }
        let devices = models.map { model in
            AppleIntelligenceDraftModel.DeviceContext(
                model: model, bindings: contextSeed?.bindings(for: model, in: working)
                    ?? working.bindings(for: model, profileID: workingProfileID),
                combinations: contextSeed?.combinations(for: model, in: working)
                    ?? working.combinationActions(for: model, profileID: workingProfileID),
                changedTriggers: pending?.review.rows(for: model).map { AppleIntelligenceDraftReview.triggerKey($0.id) } ?? [],
                focusedTrigger: model == scope.model ? focusAtStart.map(AppleIntelligenceDraftReview.triggerKey) : nil
            )
        }
        let plan = try await AppleIntelligenceDraftModel.generate(
            messages: messages, devices: devices, targetName: targetName, targetBundleID: targetBundleID, current: working,
            referenceModel: scope.model, activity: activity, target: editTarget, restoringFrom: original, strategy: assistantStrategy
        )
        if plan.hasChanges {
            await activity(.init(.preparingPreview))
        }
        try Task.checkCancellation()
        let current = driver.settings
        let currentBaselines = baselineModels.map {
            AppleIntelligenceDraftReview.Baseline(settings: current, model: $0, profileID: workingProfileID, startingPoint: startingPoint)
        }
        guard pending?.id == pendingDrafts[scope.profileID]?.id, baselines == currentBaselines
        else { throw DraftWorkspaceError.changedMappings }
        if assistantStrategy == .specialists, plan.hasChanges,
           saved != current || focusAtStart != draftFocus[scope] {
            throw DraftWorkspaceError.changedMappings
        }
        if let question = plan.clarificationQuestion { return .reply(question, plan.shortcutAnswer) }
        if !plan.hasChanges, !plan.shortcutAnswer.isEmpty { return .reply(nil, plan.shortcutAnswer) }
        let editing = pending.map { SettingsMerge(current: current, incoming: $0.imported.settings).settings } ?? current
        let (imported, sources) = try AppleIntelligenceDraft.makeAttributedImport(
            plan: plan, models: models, target: editTarget, current: editing, sources: pending?.shortcutSources ?? [:],
            restoringFrom: original
        )
        let revision = AppleIntelligenceDraftRevision(
            models: models, current: current, imported: imported, previous: pending, shortcutSources: sources,
            startingPoint: startingPoint
        )
        if revision.review.rows.isEmpty, pending != nil { return .reverted }
        guard !revision.review.rows.isEmpty else { throw AppleIntelligenceDraft.DraftError.noChanges }
        return .draft(revision)
    }

    private enum DraftWorkspaceError: LocalizedError {
        case changedMappings

        var errorDescription: String? {
            String(localized: "These mappings changed while the draft was open. Discard the draft to start from the current mappings.")
        }
    }

    private func applySidebarDraft(for profileID: String?, session: AppleIntelligenceDraftView.Session) -> Bool {
        guard let draft = pendingDrafts[profileID] else { return false }
        let current = driver.settings
        guard draft.review.matches(current) else {
            alert = DraftWorkspaceError.changedMappings.localizedDescription
            return false
        }
        let merge = SettingsMerge(current: current, incoming: draft.imported.settings)
        driver.replaceMappings(with: merge.settings, undoName: String(localized: "Apply Apple Intelligence Draft"))
        let appliedProfileID = draft.imported.settings.profiles.first?.id ?? profileID
        pendingDrafts[profileID] = nil
        draftSessions[profileID] = nil
        draftSessions[appliedProfileID] = session
        if appliedProfileID != profileID {
            selectProfile(appliedProfileID)
        }
        return true
    }

    private func openDraftSidebar() {
        recorder.stop()
        desktop.setMappingViewMode(.preview)
        showsDraftSidebar = true
    }

    private func applyImport(_ merge: SettingsMerge, _ imported: LegacyImport) {
        driver.replaceMappings(with: merge.settings, undoName: String(localized: "Import Settings"))
        if imported.settings.profiles.count == 1, let added = imported.settings.profiles.first,
           let profile = merge.settings.profile(withID: added.id), isVisible(profile, activeProfiles: activeProfileIDs) {
            selectProfile(profile.id)
        }
        let summary = String(localized: "Imported \(merge.profileCount) profiles, \(merge.defaultCount) default device mappings, and \(merge.macroCount) macros.")
        importSummary = imported.omitted > 0
            ? [summary, String(localized: "The file contained \(imported.omitted) skipped or simplified vendor entries.")].joined(separator: "\n\n")
            : summary
    }

    private func showImportSummary() {
        guard let importSummary else { return }
        self.importSummary = nil
        alert = importSummary
    }

    private func exportSettings(_ format: SettingsFormat, profileOnly: Bool) {
        recorder.stop()
        guard let window = NSApp.keyWindow else { return }
        var settings = driver.settings
        if profileOnly, let id = profileID {
            settings = settings.profileExportSettings(id, includeCombinationDependencies: format == .native)
        } else {
            settings.defaults = Dictionary(uniqueKeysWithValues: ShuttleModel.allCases.map {
                ($0.rawValue, settings.bindings(for: $0, profileID: nil))
            })
            if profileOnly { settings.profiles = [] }
        }
        if profileOnly {
            let referenced = settings.referencedMacroIDs
            settings.macros = driver.settings.macros?.filter { referenced.contains($0.id) }
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.contentType]
        panel.canCreateDirectories = true
        let filename = profileOnly ? profileName : String(localized: "Shuttle OSS Settings")
        panel.nameFieldStringValue = "\(filename.replacingOccurrences(of: "/", with: "-")).\(format.rawValue)"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            DispatchQueue.main.async {
                do {
                    let exported = try format.encode(settings)
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    try exported.data.write(to: url, options: .atomic)
                    if exported.omitted > 0 {
                        alert = String(localized: "Settings exported. The selected format could not represent \(exported.omitted) mappings or options.")
                    }
                } catch {
                    alert = error.localizedDescription
                }
            }
        }
    }

    private func header(
        draft: AppleIntelligenceDraftRevision?, newProfile: (name: String, bundleID: String?, startingPoint: ProfileStartingPoint?)?
    ) -> some View {
        let displayedProfile = draft?.imported.settings.profiles.first ?? (newProfile == nil ? selectedProfile : nil)
        let bundleID = displayedProfile?.bundleID ?? newProfile?.bundleID
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.name).font(.title2.weight(.semibold))
                Label {
                    if let draft {
                        Text("Draft for \(draft.review.profileName)")
                    } else if let newProfile {
                        Text(verbatim: newProfile.name)
                    } else {
                        Text(verbatim: profileName)
                    }
                } icon: {
                    ApplicationIcon(image: applicationIcons.icon(for: bundleID),
                                    fallback: displayedProfile == nil && newProfile == nil ? "square.grid.2x2" : "app")
                        .frame(width: 16, height: 16)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer()
            MappingViewPicker(selection: Binding(get: { desktop.mappingViewMode }, set: desktop.setMappingViewMode))
            ZStack {
                if desktop.mappingViewMode == .preview {
                    Button {
                        showsDraftSidebar.toggle()
                    } label: {
                        Image(systemName: "sparkles")
                            .foregroundStyle(showsDraftSidebar ? Color.accentColor : Color.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .nativeSettingsGlass(in: RoundedRectangle(cornerRadius: 6),
                                                 tint: showsDraftSidebar ? .accentColor.opacity(0.12) : nil,
                                                 fallback: showsDraftSidebar ? Color.accentColor.opacity(0.12) : .clear)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Agents and Apple Intelligence Sidebar")
                    .accessibilityAddTraits(showsDraftSidebar ? .isSelected : [])
                    .help("Agents and Apple Intelligence Sidebar")
                }
            }
            .frame(width: 30, height: MappingViewPicker.segmentHeight)
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                HStack {
                    Label(
                        connectionStatus,
                        systemImage: modelDevices.isEmpty ? "circle.dashed" : "circle.fill"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(modelDevices.isEmpty ? Color.secondary : Color.green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .nativeSettingsBadge()
                    Button {
                        driver.reconnect()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Reconnect devices")
                    .help("Reconnect devices")
                    .nativeSettingsButton()
                }
                if let active = driver.detectedApp, !active.isTerminated {
                    let name = active.localizedName ?? active.bundleIdentifier ?? String(localized: "Application")
                    Label {
                        Text("Active App: \(name)")
                    } icon: {
                        ApplicationIcon(image: active.icon ?? applicationIcons.icon(for: active.bundleIdentifier),
                                        fallback: "macwindow")
                            .frame(width: 15, height: 15)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: 190, alignment: .trailing)
                    .help(name)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 15)
    }

    private var connectionStatus: String {
        switch modelDevices.count {
        case 0: String(localized: "Disconnected")
        case 1: String(localized: "Connected")
        default: String(localized: "\(modelDevices.count) connected", comment: "Number of connected devices of the selected model.")
        }
    }

    private func hidNotice(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.orange.opacity(0.12))
    }

    private var accessibilityNotice: some View {
        HStack(spacing: 9) {
            Image(systemName: "accessibility").foregroundStyle(.secondary)
            Text("Allow Accessibility to send shortcuts, scroll, and other system events.")
                .font(.callout)
            Spacer(minLength: 8)
            Button("Set Up…") { desktop.presentAccessibilitySetup() }
                .controlSize(.small)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(Color.accentColor.opacity(0.07))
    }

    private var devicePanel: some View {
        VStack(spacing: 12) {
            let activity = liveActivity
            DeviceIllustration(
                model: model, selected: control, pressedButtons: activity.buttons,
                shuttlePosition: activity.shuttlePosition, jogDirection: activity.jogDirection,
                onSelect: selectControl
            )
            .id(model)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)

            Divider()
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Text("Jog").font(.callout.weight(.semibold)).frame(minWidth: 49, alignment: .leading)
                    controlChip(.jog(-1), icon: "arrow.counterclockwise", label: "Left", live: activity.jogDirection < 0)
                    controlChip(.jog(1), icon: "arrow.clockwise", label: "Right", live: activity.jogDirection > 0)
                }
                shuttleTrack(activity: activity)
            }
            .environment(\.layoutDirection, .leftToRight)
            .frame(maxWidth: .infinity)
        }
        .padding(14)
    }

    private func shuttleTrack(activity: DeviceActivity) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("Shuttle").font(.callout.weight(.semibold))
                if let movement = activity.shuttleMovement {
                    Text("\(ShuttleControl.detentLabel(movement.from)) → \(ShuttleControl.detentLabel(movement.to))")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.tint)
                        .accessibilityLabel("Shuttle moved from \(ShuttleControl.positionLabel(movement.from)) to \(ShuttleControl.positionLabel(movement.to))")
                }
            }

            GeometryReader { geometry in
                let step = geometry.size.width / 15
                let positionSize = max(0, min(24, step - 2))
                let bindings = deviceBindings
                ZStack(alignment: .topLeading) {
                    ForEach(-7..<7, id: \.self) { left in
                        let x = CGFloat(left + 8) * step
                        let increasing = ShuttleControl.shuttleTransition(from: left, to: left + 1)
                        let decreasing = ShuttleControl.shuttleTransition(from: left + 1, to: left)

                        Capsule()
                            .fill(.quaternary)
                            .frame(width: max(0, step - 20), height: 1)
                            .position(x: x, y: 30)
                            .accessibilityHidden(true)

                        trackButton(increasing, size: 18, live: activity.shuttleTransitions.contains(increasing),
                                    mapped: bindings[increasing].isAssigned) {
                            Image(systemName: "arrow.right")
                        }
                        .position(x: x, y: 10)

                        trackButton(decreasing, size: 18, live: activity.shuttleTransitions.contains(decreasing),
                                    mapped: bindings[decreasing].isAssigned) {
                            Image(systemName: "arrow.left")
                        }
                        .position(x: x, y: 50)
                    }

                    ForEach(-7...7, id: \.self) { detent in
                        let live = activity.shuttlePosition == detent && (detent != 0 || activity.shuttleMovement != nil)
                        trackButton(.shuttle(detent), size: positionSize, live: live) {
                            Text(abs(detent), format: .number)
                                .font(.system(.caption, design: .rounded, weight: .semibold))
                                .monospacedDigit()
                        }
                        .position(x: CGFloat(detent + 7) * step + step / 2, y: 30)
                    }
                }
                .nativeSettingsGlassContainer()
            }
            .frame(height: 60)

            HStack {
                Text("Left")
                Spacer()
                Text("Right")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
        }
    }

    private func trackButton<Label: View>(
        _ item: ShuttleControl, size: CGFloat, live: Bool = false, mapped: Bool = false,
        @ViewBuilder label: () -> Label
    ) -> some View {
        let selected = control == item
        let highlighted = selected || live
        let tint = Color.accentColor.opacity(live ? 0.30 : 0.17)
        let isPosition = if case .shuttle = item { true } else { false }
        let description = switch item {
        case .shuttleTransition(let from, let to):
            String(localized: "Shuttle transition from \(ShuttleControl.positionLabel(from)) to \(ShuttleControl.positionLabel(to))")
        default:
            item.title
        }
        return Button { selectControl(item) } label: {
            let content = label()
                .font(.caption.weight(highlighted || mapped ? .semibold : .regular))
                .foregroundStyle(highlighted ? Color.accentColor : (isPosition || mapped ? .primary : .secondary))
                .frame(width: size, height: size)
            Group {
                if isPosition {
                    content
                        .nativeSettingsGlass(in: Capsule(), tint: highlighted ? tint : nil,
                                             fallback: highlighted ? tint : .primary.opacity(item == .shuttle(0) ? 0.12 : 0.06))
                        .overlay {
                            if selected {
                                Capsule().strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1)
                            }
                        }
                } else {
                    content
                        .nativeSettingsGlass(in: RoundedRectangle(cornerRadius: 5), tint: highlighted ? tint : nil,
                                             fallback: highlighted ? AnyShapeStyle(tint) : AnyShapeStyle(.quaternary),
                                             visible: highlighted || mapped)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(description)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .help(description)
    }

    private func detentPicker(
        _ title: LocalizedStringKey, position: Int, excluding other: Int, onSelect: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 7) {
            Text(title).frame(minWidth: 35, alignment: .leading)
            Picker(title, selection: Binding(get: { position }, set: onSelect)) {
                ForEach((-7...7).filter { $0 != other }, id: \.self) { detent in
                    Text(ShuttleControl.positionLabel(detent)).tag(detent)
                }
            }
            .nativeSettingsPicker()
            .labelsHidden()
        }
    }

    private func transitionEditor(from: Int, to: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            detentPicker("From", position: from, excluding: to) { position in
                selectControl(.shuttleTransition(from: position, to: to))
            }
            detentPicker("To", position: to, excluding: from) { position in
                selectControl(.shuttleTransition(from: from, to: position))
            }
            Button("Swap", systemImage: "arrow.left.arrow.right") {
                selectControl(.shuttleTransition(from: to, to: from))
            }
            .nativeSettingsButton()
            .help("Reverse the selected transition")
            if abs(to - from) > 1 {
                Text("Runs when the ring jumps directly between these positions.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func controlChip(_ item: ShuttleControl, icon: String, label: LocalizedStringKey, live: Bool) -> some View {
        let tint = accent.opacity(live ? 0.30 : (control == item ? 0.16 : 0))
        return Button { selectControl(item) } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(label)
            }
            .font(.caption.weight(control == item || live ? .semibold : .regular))
            .padding(.horizontal, 12)
            .frame(minWidth: 67, minHeight: 28)
            .foregroundStyle(control == item || live ? accent : Color.primary)
            .nativeSettingsGlass(in: RoundedRectangle(cornerRadius: 5),
                                 tint: live || control == item ? tint : nil, fallback: tint)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(control == item ? [.isSelected] : [])
        .help(item.title)
    }

    private var inspector: some View {
        let (control, model, profileID) = (control, model, profileID)
        return ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                controlPicker
                Button("Combinations…", systemImage: "keyboard") { showCombinations = true }
                    .nativeSettingsButton()
                Divider()

                VStack(alignment: .leading, spacing: 5) {
                    Text("Mapping").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(control.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(liveActivity.shuttleTransitions.contains(control) ? Color.accentColor : .primary)
                }
                if case let .shuttleTransition(from, to) = control {
                    transitionEditor(from: from, to: to)
                } else if control == .shuttle(0) {
                    Text("Runs once when the outer ring returns to center. Test with an app that uses this profile in front.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ActionFields(
                    action: action, recorder: recorder, control: control,
                    profiles: driver.settings.profiles, macros: driver.settings.macros ?? [],
                    onEditText: { action, field in
                        driver.setAction(action, for: control, model: model, profileID: profileID, textField: field)
                    },
                    onFinishTextEdit: driver.history.finishCoalescing
                )
            }
            .padding(17)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.background.secondary)
    }

    private var controlPicker: some View {
        NativeSettingsPicker("Control", selection: Binding(get: { control }, set: selectControl), fallback: .menu) {
            Section("Buttons") {
                ForEach(1...model.buttonCount, id: \.self) { index in
                    Text(ShuttleControl.button(index).title).tag(ShuttleControl.button(index))
                }
            }
            Section("Jog") {
                ForEach([-1, 1], id: \.self) { direction in
                    Text(ShuttleControl.jog(direction).title).tag(ShuttleControl.jog(direction))
                }
            }
            Section("Shuttle Positions") {
                ForEach(-7...7, id: \.self) { position in
                    Text(ShuttleControl.positionLabel(position)).tag(ShuttleControl.shuttle(position))
                }
            }
            Section("Clockwise Transitions") {
                ForEach(clockwiseTransitions, id: \.self) { transition in
                    Text(transition.title).tag(transition)
                }
            }
            Section("Counterclockwise Transitions") {
                ForEach(counterclockwiseTransitions, id: \.self) { transition in
                    Text(transition.title).tag(transition)
                }
            }
            if !directTransitions.isEmpty {
                Section("Direct Transitions") {
                    ForEach(directTransitions, id: \.self) { transition in
                        Text(transition.title).tag(transition)
                    }
                }
            }
        }
    }

    private var clockwiseTransitions: [ShuttleControl] {
        (-7..<7).map { .shuttleTransition(from: $0, to: $0 + 1) }
    }

    private var counterclockwiseTransitions: [ShuttleControl] {
        (-7..<7).reversed().map { .shuttleTransition(from: $0 + 1, to: $0) }
    }

    private var directTransitions: [ShuttleControl] {
        var transitions = deviceBindings.assignedTransitions.filter { item in
            guard case let .shuttleTransition(from, to) = item else { return false }
            return abs(to - from) > 1
        }
        if case let .shuttleTransition(from, to) = control,
           abs(to - from) > 1, !transitions.contains(control) {
            transitions.append(control)
        }
        return transitions
    }

    private struct RunningApp: Identifiable {
        let id: String
        let name: String
    }

    private var runningApps: [RunningApp] {
        var apps: [String: RunningApp] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, let name = app.localizedName,
                  id != Bundle.main.bundleIdentifier else { continue }
            apps[id.lowercased()] = RunningApp(id: id, name: name)
        }
        return apps.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    @ViewBuilder
    private func applicationChoices(rebinding profile: AppProfile? = nil) -> some View {
        Button("Choose Application…") {
            chooseProfileApplication { id, name in
                selectApplication(id: id, name: name, rebinding: profile?.id)
            }
        }
        let apps = runningApps.filter { app in
            profile?.bundleID.caseInsensitiveCompare(app.id) != .orderedSame
        }
        if !apps.isEmpty {
            Divider()
            ForEach(apps) { app in
                Button(app.name) { selectApplication(id: app.id, name: app.name, rebinding: profile?.id) }
            }
        }
    }

    private func chooseProfileApplication(_ onChoose: @escaping (_ id: String, _ name: String) -> Void) {
        recorder.stop()
        guard let window = NSApp.windows.first(where: { $0.identifier == Self.windowIdentifier && $0.isVisible })
            ?? NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose Application")
        panel.prompt = String(localized: "Choose")
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        panel.allowedContentTypes = [.applicationBundle]
        panel.treatsFilePackagesAsDirectories = false
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier, !id.isEmpty else {
                DispatchQueue.main.async { alert = String(localized: "This application has no bundle identifier.") }
                return
            }
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            onChoose(id, name)
        }
    }

    private func selectApplication(id: String, name: String, rebinding profileID: String?) {
        if let profileID {
            if driver.rebindProfile(profileID, to: id) { selectProfile(profileID) }
        } else {
            beginProfileCreation(bundleID: id, name: name)
        }
    }

    private func beginProfileCreation(bundleID: String, name: String) {
        recorder.stop()
        DispatchQueue.main.async {
            profileCreation = ProfileCreationRequest(bundleID: bundleID, name: name)
        }
    }

    private func duplicateProfile(_ profile: AppProfile?) {
        var settings = driver.settings
        let id = UUID().uuidString
        let devices = Dictionary(uniqueKeysWithValues: ShuttleModel.allCases.map {
            ($0.rawValue, settings.bindings(for: $0, profileID: profile?.id))
        })
        let base = profile?.name ?? MappingSettings.fallbackProfileName
        let name = settings.uniqueProfileName(String(localized: "\(base) Copy", comment: "Default name for a duplicate profile."))
        settings.profiles.append(AppProfile(id: id, name: name, devices: devices, targetBundleID: profile?.bundleID ?? ""))
        driver.replaceMappings(with: settings, undoName: String(localized: "Duplicate Profile"))
        selectProfile(id)
    }

    private func renameProfile(_ profile: AppProfile) {
        recorder.stop()
        guard let window = NSApp.keyWindow else { return }
        let dialog = NSAlert()
        dialog.messageText = String(localized: "Rename Profile")
        dialog.addButton(withTitle: String(localized: "Rename"))
        dialog.addButton(withTitle: String(localized: "Cancel"))
        let field = NSTextField(string: profile.name)
        field.frame.size = NSSize(width: 260, height: 24)
        dialog.accessoryView = field
        dialog.window.initialFirstResponder = field
        dialog.beginSheetModal(for: window) { response in
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard response == .alertFirstButtonReturn, !name.isEmpty else { return }
            var settings = driver.settings
            guard let index = settings.profiles.firstIndex(where: { $0.id == profile.id }) else { return }
            settings.profiles[index].name = name
            driver.replaceMappings(with: settings, undoName: String(localized: "Rename Profile"))
        }
    }

    private func selectModel(_ item: ShuttleModel) {
        recorder.stop()
        driver.history.finishCoalescing()
        model = item
        if case .button(let index) = control, index > item.buttonCount { control = .button(1) }
    }

    private func selectProfile(_ id: String?) {
        recorder.stop()
        driver.history.finishCoalescing()
        profileSelection.select(driver.settings.profile(withID: id).flatMap { isVisible($0, activeProfiles: activeProfileIDs) ? $0.id : nil })
    }

    private func clickProfile(_ id: String) {
        let modifiers: NSEvent.ModifierFlags
        if let event = NSApp.currentEvent, event.type == .leftMouseDown || event.type == .leftMouseUp {
            modifiers = event.modifierFlags
        } else {
            modifiers = []
        }
        recorder.stop()
        driver.history.finishCoalescing()
        profileSelection.click(id, extending: modifiers.contains(.shift), toggling: modifiers.contains(.command),
                               order: filteredProfileIDs)
    }

    private func isVisible(_ profile: AppProfile, activeProfiles: Set<String?>) -> Bool {
        !desktop.hidesProfilesForMissingApps || profile.bundleID.isEmpty || applicationIcons.isAvailable(for: profile.bundleID)
            || activeProfiles.contains(profile.id)
    }

    private func removeProfiles(_ ids: Set<String>) {
        let visibleIDs = visibleProfileGroups.flatMap { $0.profiles.map(\.id) }
        let removedIDs = ids.intersection(filteredProfileIDs)
        guard !removedIDs.isEmpty else { return }
        recorder.stop()
        driver.history.finishCoalescing()
        driver.removeProfiles(removedIDs)
        profileSelection.retainVisible(visibleIDs.filter { !removedIDs.contains($0) })
    }

    private func monitorProfileDeletion() {
        guard deleteProfileMonitor == nil else { return }
        deleteProfileMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let window = event.window, window.identifier == Self.windowIdentifier,
                  window.attachedSheet == nil, !(window.firstResponder is NSText),
                  !recorder.isRecording, !profileSelection.ids.isEmpty,
                  event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                  event.keyCode == kVK_Delete || event.keyCode == kVK_ForwardDelete,
                  !profileSelection.ids.isDisjoint(with: filteredProfileIDs) else { return event }
            if !event.isARepeat { removeProfiles(profileSelection.ids) }
            return nil
        }
    }

    private func selectControl(_ item: ShuttleControl) {
        recorder.stop()
        driver.history.finishCoalescing()
        control = item
    }
}

private struct ProfileCreationRequest: Identifiable {
    let id = UUID()
    let bundleID: String
    let name: String
}

private struct ProfileCreationView: View {
    let request: ProfileCreationRequest
    let onCreate: (String, ProfileStartingPoint) -> Void

    @Environment(\.dismiss) private var dismiss
    @ViewState private var name: String
    @ViewState private var startingPoint: ProfileStartingPoint?

    init(request: ProfileCreationRequest, onCreate: @escaping (String, ProfileStartingPoint) -> Void) {
        self.request = request
        self.onCreate = onCreate
        _name = ViewState(wrappedValue: request.name)
    }

    private var isManualProfile: Bool { request.bundleID.isEmpty }

    private var profileName: String {
        let resolved = (isManualProfile ? name : request.name).trimmingCharacters(in: .whitespacesAndNewlines)
        return resolved.isEmpty ? request.bundleID : resolved
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isManualProfile ? "New Manual Profile" : "New Application Profile")
                .font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                if isManualProfile {
                    GridRow {
                        Text("Name").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        TextField("Name", text: $name, prompt: Text("Profile Name"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                    }
                } else {
                    GridRow {
                        Text("Application").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                        Text(verbatim: profileName)
                    }
                }
                GridRow {
                    Text("Start With").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                    Picker("Start With", selection: $startingPoint) {
                        Text("Choose…").tag(nil as ProfileStartingPoint?)
                        ForEach(ProfileStartingPoint.allCases, id: \.self) { point in
                            Text(verbatim: point.title).tag(Optional(point))
                        }
                    }
                    .nativeSettingsPicker()
                    .labelsHidden()
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Create Profile") {
                    guard let startingPoint, !profileName.isEmpty else { return }
                    onCreate(profileName, startingPoint)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(startingPoint == nil || profileName.isEmpty)
            }
        }
        .nativeSettingsButton(fallback: .automatic)
        .padding(20)
        .frame(width: 400)
    }
}

private struct SidebarRow: View {
    static let horizontalPadding: CGFloat = 8
    static let height: CGFloat = 30

    enum Icon {
        case device(ShuttleModel)
        case symbol(String)
        case application(NSImage?)
    }

    let title: String
    let icon: Icon
    let selected: Bool
    var connected: Bool? = nil
    var automaticDefault = false
    var active = false
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                iconView
                    .frame(width: 22, height: 22)
                    .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                Text(verbatim: title).lineLimit(1)
                Spacer(minLength: 2)
                if let connected {
                    Circle().fill(connected ? Color.green : Color.secondary.opacity(0.3)).frame(width: 6, height: 6)
                        .accessibilityLabel(connected ? String(localized: "Connected") : String(localized: "Disconnected"))
                }
                if automaticDefault {
                    Image(systemName: "star.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Automatic Default")
                        .help("Automatic Default")
                }
                if active {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Self.horizontalPadding)
            .frame(height: Self.height)
            .nativeSettingsGlass(in: RoundedRectangle(cornerRadius: 6), tint: .accentColor.opacity(0.13),
                                 fallback: .tint.opacity(0.13), visible: selected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityValue(active ? String(localized: "Active Profile") : "")
        .help(title)
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .device(let model):
            DeviceSidebarIcon(model: model)
        case .symbol(let name):
            Image(systemName: name)
        case .application(let image):
            ApplicationIcon(image: image, fallback: "app")
        }
    }
}

private struct ApplicationIcon: View {
    let image: NSImage?
    let fallback: String

    var body: some View {
        if let image {
            Image(nsImage: image)
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .accessibilityHidden(true)
        } else {
            Image(systemName: fallback)
                .accessibilityHidden(true)
        }
    }
}

private struct ProfileSearchField: NSViewRepresentable {
    @Binding var text: String
    let onDismiss: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, onDismiss: onDismiss) }

    func makeNSView(context: Context) -> NSSearchField {
        let field = SearchField()
        let title = String(localized: "Search Profiles")
        field.placeholderString = title
        field.setAccessibilityLabel(title)
        field.controlSize = .small
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.updateText(_:))
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onDismiss = onDismiss
        if field.stringValue != text { field.stringValue = text }
    }

    private final class SearchField: NSSearchField {
        private var requestedFocus = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !requestedFocus else { return }
            requestedFocus = true
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                window.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var text: Binding<String>
        var onDismiss: () -> Void

        init(text: Binding<String>, onDismiss: @escaping () -> Void) {
            self.text = text
            self.onDismiss = onDismiss
        }

        @objc func updateText(_ field: NSSearchField) {
            if text.wrappedValue != field.stringValue { text.wrappedValue = field.stringValue }
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { updateText(field) }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            onDismiss()
            return true
        }
    }
}

private final class ApplicationIconCache {
    private struct Entry {
        let image: NSImage?
        let name: String?
        let available: Bool
        let expiresAt: TimeInterval
    }

    private var entries: [String: Entry] = [:]

    func icon(for bundleID: String?) -> NSImage? {
        entry(for: bundleID)?.image
    }

    func name(for bundleID: String) -> String? {
        entry(for: bundleID)?.name
    }

    func isAvailable(for bundleID: String) -> Bool {
        entry(for: bundleID)?.available == true
    }

    private func entry(for bundleID: String?) -> Entry? {
        guard let bundleID, !bundleID.isEmpty else { return nil }
        let key = bundleID.lowercased()
        let now = ProcessInfo.processInfo.systemUptime
        if let entry = entries[key], entry.expiresAt > now { return entry }

        let workspace = NSWorkspace.shared
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first
        let installed = workspace.urlForApplication(withBundleIdentifier: bundleID).flatMap {
            FileManager.default.fileExists(atPath: $0.path) ? $0 : nil
        }
        let image = running?.icon ?? installed.map { workspace.icon(forFile: $0.path) }
        // Device movement redraws Settings often, so avoid repeating Launch Services lookups.
        let name = running?.localizedName ?? installed.map { FileManager.default.displayName(atPath: $0.path) }
        let entry = Entry(image: image, name: name, available: running != nil || installed != nil, expiresAt: now + 60)
        entries[key] = entry
        return entry
    }
}
