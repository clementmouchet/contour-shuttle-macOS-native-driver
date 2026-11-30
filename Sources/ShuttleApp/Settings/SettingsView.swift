import AppKit
import Carbon.HIToolbox
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    static let windowIdentifier = NSUserInterfaceItemIdentifier("ContourShuttleSettings")
    private static let sidebarDividerWidth: CGFloat = 8

    @ObservedObject var driver: SettingsDriver
    @ObservedObject var desktop: AppPreferences
    @StateObject private var recorder = ShortcutRecorder()
    @GestureState private var sidebarDragOffset: CGFloat = 0
    @ViewState private var applicationIcons = ApplicationIconCache()
    @ViewState private var deleteProfileMonitor: Any?
    @ViewState private var model = ShuttleModel.express
    @ViewState private var profileID: String?
    @ViewState private var control = ShuttleControl.jog(1)
    @ViewState private var showAppPicker = false
    @ViewState private var appPickerProfileID: String?
    @ViewState private var showMacros = false
    @ViewState private var alert: String?
    @ViewState private var importRequest: SettingsImportView.Request?
    @ViewState private var importSummary: String?

    #if DOCUMENTATION_SCREENSHOTS
    init(driver: SettingsDriver, desktop: AppPreferences, model: ShuttleModel, profileID: String, control: ShuttleControl) {
        self.driver = driver
        self.desktop = desktop
        _model = ViewState(wrappedValue: model)
        _profileID = ViewState(wrappedValue: profileID)
        _control = ViewState(wrappedValue: control)
    }
    #endif

    private var accent: Color { .accentColor }

    private var modelDevices: [ShuttleDevice] { driver.devices.filter { $0.model == model } }

    private var liveActivity: DeviceActivity {
        let devices = modelDevices.compactMap { driver.activity[$0.id] }
        return DeviceActivity(
            buttons: devices.reduce(into: []) { $0.formUnion($1.buttons) },
            shuttlePosition: devices.first { $0.shuttlePosition != 0 }?.shuttlePosition ?? 0,
            jogDirection: devices.first { $0.jogDirection != 0 }?.jogDirection ?? 0,
            shuttleMovement: devices.compactMap(\.shuttleMovement).first,
            shuttleTransitions: devices.reduce(into: []) { $0.formUnion($1.shuttleTransitions) }
        )
    }

    private var selectedProfile: AppProfile? { driver.settings.profile(withID: profileID) }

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
        let profiles = driver.settings.profiles.filter(isVisible).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        GeometryReader { geometry in
            let minimum: CGFloat = 185
            let maximum = max(minimum, min(460, geometry.size.width - Self.sidebarDividerWidth - 600))
            let limits = minimum...maximum
            let baseWidth = constrainedSidebarWidth(desktop.sidebarWidth, limits: limits)
            let width = constrainedSidebarWidth(baseWidth + sidebarDragOffset, limits: limits)
            HStack(spacing: 0) {
                sidebar(profiles: profiles, devices: visibleModels, connectedModels: connectedModels).frame(width: width)
                sidebarDivider(baseWidth: baseWidth, width: width, limits: limits)
                settingsPane
            }
        }
        .frame(minWidth: 880, maxWidth: .infinity, minHeight: 610, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .fileImporter(
            isPresented: $showAppPicker, allowedContentTypes: [.applicationBundle],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first, let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else {
                    alert = String(localized: "This application has no bundle identifier.")
                    return
                }
                let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                    ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                    ?? url.deletingPathExtension().lastPathComponent
                selectApplication(id: id, name: name, rebinding: appPickerProfileID)
            case .failure(let error):
                alert = error.localizedDescription
            }
        }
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
        .onChange(of: profiles.map(\.id)) { _, ids in
            if let profileID, !ids.contains(profileID) { selectProfile(nil) }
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
        .sheet(isPresented: $desktop.showsDriverSettings) {
            DriverSettingsView(driver: driver, desktop: desktop)
        }
        .sheet(isPresented: $desktop.showsAccessibilitySetup) {
            AccessibilitySetupView(driver: driver)
        }
        .sheet(item: $importRequest, onDismiss: showImportSummary) { request in
            SettingsImportView(request: request, currentSettings: driver.settings, onImport: applyImport)
        }
    }

    private var settingsPane: some View {
        VStack(spacing: 0) {
            header
            if let message = driver.hidError { hidNotice(message) }
            ForEach(driver.deviceErrors.keys.sorted(), id: \.self) { id in
                if let error = driver.deviceErrors[id], error.model == model { hidNotice(error.message) }
            }
            if driver.snapshot != nil && !driver.accessibilityGranted { accessibilityNotice }
            Divider()
            HStack(spacing: 0) {
                if desktop.showsMappingsAsList {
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private func sidebar(profiles: [AppProfile], devices: [ShuttleModel], connectedModels: Set<ShuttleModel>) -> some View {
        VStack(spacing: 0) {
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
                        filterMenu("Profile Filters", toggleTitle: "Hide Profiles for Missing Apps", isEnabled: Binding(
                            get: { desktop.hidesProfilesForMissingApps }, set: desktop.setHidesProfilesForMissingApps
                        ))
                        Menu {
                            applicationChoices()
                        } label: {
                            Image(systemName: "plus")
                                .imageScale(.small)
                                .frame(width: 22, height: 22)
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Add application profile")
                        .help("Add application profile")
                    }
                    .padding(.top, 18)

                    SidebarRow(title: MappingSettings.defaultProfileDisplayName, icon: .symbol("square.grid.2x2"), selected: profileID == nil) {
                        selectProfile(nil)
                    }
                    .contextMenu {
                        Button("Duplicate as Manual Profile") { duplicateProfile(nil) }
                    }
                    ForEach(profiles) { profile in
                        SidebarRow(title: profile.name, icon: .application(applicationIcons.icon(for: profile.bundleID)),
                                   selected: profileID == profile.id) {
                            selectProfile(profile.id)
                        }
                        .contextMenu {
                            Button("Duplicate Profile") { duplicateProfile(profile) }
                            Button("Rename Profile…") { renameProfile(profile) }
                            Menu("Rebind to Application") {
                                applicationChoices(rebinding: profile)
                            }
                            Divider()
                            Button("Remove Profile", role: .destructive) {
                                removeProfile(profile)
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
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(title)
        .help(title)
    }

    private var settingsFilesMenu: some View {
        Menu {
            Menu("Import Settings") {
                Button("Any Supported Format…") { importSettings() }
                Divider()
                ForEach(SettingsFormat.allCases, id: \.self) { format in
                    Button("\(format.name)…") { importSettings(format) }
                }
            }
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
        .fixedSize()
    }

    private func exportFormats(profileOnly: Bool) -> some View {
        ForEach(SettingsFormat.allCases, id: \.self) { format in
            Button("\(format.name)…") { exportSettings(format, profileOnly: profileOnly) }
        }
    }

    private func importSettings(_ expectedFormat: SettingsFormat? = nil) {
        recorder.stop()
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.title = expectedFormat.map { String(localized: "Import \($0.name)") } ?? String(localized: "Import Settings")
        panel.allowedContentTypes = expectedFormat.map { [$0.contentType] } ?? SettingsFormat.allCases.map(\.contentType)
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            DispatchQueue.main.async {
                do {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let format = try SettingsFormat(url: url)
                    if let expectedFormat, format != expectedFormat { throw SettingsFileError.invalidFormat }
                    let imported = try format.decode(Data(contentsOf: url, options: .mappedIfSafe))
                    importRequest = SettingsImportView.Request(filename: url.lastPathComponent, format: format, imported: imported)
                } catch {
                    alert = error.localizedDescription
                }
            }
        }
    }

    private func applyImport(_ merge: SettingsMerge, _ imported: LegacyImport) {
        driver.replaceMappings(with: merge.settings, undoName: String(localized: "Import Settings"))
        if imported.settings.profiles.count == 1, let added = imported.settings.profiles.first,
           let profile = merge.settings.profile(withID: added.id), isVisible(profile) {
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
            settings = MappingSettings(profiles: settings.profiles.filter { $0.id == id })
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

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.name).font(.title2.weight(.semibold))
                Label {
                    Text(verbatim: profileName)
                } icon: {
                    ApplicationIcon(image: applicationIcons.icon(for: selectedProfile?.bundleID),
                                    fallback: selectedProfile == nil ? "square.grid.2x2" : "app")
                        .frame(width: 16, height: 16)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer()
            Picker("Mapping View", selection: Binding(get: { desktop.showsMappingsAsList }, set: desktop.setShowsMappingsAsList)) {
                Text("Diagram").tag(false)
                Text("List").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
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
        HStack {
            Label("Allow Accessibility to send keyboard and mouse input.", systemImage: "hand.raised")
                .font(.callout)
            Spacer()
            Button("Set Up Accessibility…") { desktop.presentAccessibilitySetup() }
                .nativeSettingsButton()
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.30))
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
                    controlChip(.jog(-1), icon: "arrow.counterclockwise", label: "Counterclockwise", live: activity.jogDirection < 0)
                    controlChip(.jog(1), icon: "arrow.clockwise", label: "Clockwise", live: activity.jogDirection > 0)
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
            label()
                .font(.caption.weight(highlighted || mapped ? .semibold : .regular))
                .foregroundStyle(highlighted ? Color.accentColor : (isPosition || mapped ? .primary : .secondary))
                .frame(width: size, height: size)
                .background {
                    if isPosition {
                        Capsule()
                            .fill(highlighted ? tint : Color.primary.opacity(item == .shuttle(0) ? 0.12 : 0.06))
                            .overlay {
                                if selected {
                                    Capsule().strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1)
                                }
                            }
                    } else if highlighted {
                        RoundedRectangle(cornerRadius: 5).fill(tint)
                    } else if mapped {
                        RoundedRectangle(cornerRadius: 5).fill(.quaternary)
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
        Button { selectControl(item) } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                Text(label)
            }
            .font(.caption.weight(control == item || live ? .semibold : .regular))
            .padding(.horizontal, 8)
            .frame(minHeight: 23)
            .foregroundStyle(control == item || live ? accent : Color.primary)
            .background(accent.opacity(live ? 0.30 : (control == item ? 0.16 : 0)), in: RoundedRectangle(cornerRadius: 5))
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
        Picker("Control", selection: Binding(get: { control }, set: selectControl)) {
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
        .pickerStyle(.menu)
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
            recorder.stop()
            appPickerProfileID = profile?.id
            showAppPicker = true
        }
        let excluded = profile.map { [$0.bundleID] } ?? driver.settings.profiles.map(\.bundleID)
        let excludedIDs = Set(excluded.map { $0.lowercased() })
        let apps = runningApps.filter { !excludedIDs.contains($0.id.lowercased()) }
        if !apps.isEmpty {
            Divider()
            ForEach(apps) { app in
                Button(app.name) { selectApplication(id: app.id, name: app.name, rebinding: profile?.id) }
            }
        }
    }

    private func selectApplication(id: String, name: String, rebinding profileID: String?) {
        if let profileID {
            if driver.rebindProfile(profileID, to: id) { selectProfile(profileID) }
        } else {
            selectProfile(driver.addProfile(bundleID: id, name: name))
        }
    }

    private func duplicateProfile(_ profile: AppProfile?) {
        var settings = driver.settings
        let id = UUID().uuidString
        let devices = Dictionary(uniqueKeysWithValues: ShuttleModel.allCases.map {
            ($0.rawValue, settings.bindings(for: $0, profileID: profile?.id))
        })
        let base = profile?.name ?? MappingSettings.fallbackProfileName
        settings.profiles.append(AppProfile(
            id: id, name: String(localized: "\(base) Copy", comment: "Default name for a duplicate profile."),
            devices: devices, targetBundleID: profile?.bundleID ?? ""
        ))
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
        profileID = driver.settings.profile(withID: id).flatMap { isVisible($0) ? $0.id : nil }
    }

    private func isVisible(_ profile: AppProfile) -> Bool {
        !desktop.hidesProfilesForMissingApps || profile.bundleID.isEmpty || applicationIcons.isAvailable(for: profile.bundleID)
    }

    private func removeProfile(_ profile: AppProfile) {
        if profileID == profile.id { selectProfile(nil) }
        driver.removeProfile(profile.id)
    }

    private func monitorProfileDeletion() {
        guard deleteProfileMonitor == nil else { return }
        deleteProfileMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard let window = event.window, window.identifier == Self.windowIdentifier,
                  window.attachedSheet == nil, !(window.firstResponder is NSText),
                  !recorder.isRecording, let profile = selectedProfile,
                  event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                  event.keyCode == kVK_Delete || event.keyCode == kVK_ForwardDelete else { return event }
            if !event.isARepeat { removeProfile(profile) }
            return nil
        }
    }

    private func selectControl(_ item: ShuttleControl) {
        recorder.stop()
        driver.history.finishCoalescing()
        control = item
    }
}

private struct SidebarRow: View {
    enum Icon {
        case device(ShuttleModel)
        case symbol(String)
        case application(NSImage?)
    }

    let title: String
    let icon: Icon
    let selected: Bool
    var connected: Bool? = nil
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
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background {
                if selected { RoundedRectangle(cornerRadius: 6).fill(.tint.opacity(0.13)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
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

private final class ApplicationIconCache {
    private struct Entry {
        let image: NSImage?
        let available: Bool
        let expiresAt: TimeInterval
    }

    private var entries: [String: Entry] = [:]

    func icon(for bundleID: String?) -> NSImage? {
        entry(for: bundleID)?.image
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
        let entry = Entry(image: image, available: running != nil || installed != nil, expiresAt: now + 60)
        entries[key] = entry
        return entry
    }
}
