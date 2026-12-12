import SwiftUI

struct SettingsImportView: View {
    struct Request: Identifiable {
        let id = UUID()
        let filename: String
        let format: SettingsFormat
        let imported: LegacyImport
    }

    private struct PendingImport {
        let merge: SettingsMerge
        let imported: LegacyImport
    }

    let request: Request
    let currentSettings: MappingSettings
    let onImport: (SettingsMerge, LegacyImport) -> Void

    @Environment(\.dismiss) private var dismiss
    @ViewState private var profileIDs: Set<String> = []
    @ViewState private var includeDefaults = false
    @ViewState private var search = ""
    @ViewState private var confirmation: PendingImport?

    #if DOCUMENTATION_SCREENSHOTS
    init(
        request: Request, currentSettings: MappingSettings, selectedProfileIDs: Set<String> = [],
        onImport: @escaping (SettingsMerge, LegacyImport) -> Void
    ) {
        self.request = request
        self.currentSettings = currentSettings
        self.onImport = onImport
        _profileIDs = ViewState(wrappedValue: selectedProfileIDs)
    }
    #endif

    private var settings: MappingSettings { request.imported.settings }

    private var visibleProfiles: [AppProfile] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return settings.profiles
            .filter { query.isEmpty || $0.name.localizedStandardContains(query) || $0.bundleID.localizedStandardContains(query) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var hasSettings: Bool {
        !settings.profiles.isEmpty || !settings.defaults.isEmpty || settings.macros?.isEmpty == false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Import \(request.format.name)").font(.headline)
                Text(verbatim: request.filename).foregroundStyle(.secondary).lineLimit(1)
            }
            if !settings.profiles.isEmpty { profileList }
            if !settings.defaults.isEmpty {
                Toggle("Include \(MappingSettings.defaultProfileDisplayName) mappings", isOn: $includeDefaults)
            }
            if let macros = settings.macros, !macros.isEmpty {
                Text("Import Everything includes all \(macros.count) macros. Import Selected includes the macros used by your selection.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !hasSettings {
                Text("This file contains no Shuttle settings.").foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Import Everything") { prepareImport(request.imported) }
                    .disabled(!hasSettings)
                Button("Import Selected") {
                    prepareImport(request.imported.selecting(profileIDs: profileIDs, includeDefaults: includeDefaults))
                }
                .keyboardShortcut(.defaultAction)
                .disabled(profileIDs.isEmpty && !includeDefaults)
            }
        }
        .nativeSettingsButton(fallback: .automatic)
        .padding(18)
        .frame(width: 550)
        .alert("Replace existing settings?", isPresented: Binding(
            get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
        ), presenting: confirmation) { pending in
            Button("Cancel", role: .cancel) { confirmation = nil }
            Button("Import") { apply(pending) }
        } message: { pending in
            Text(verbatim: confirmationMessage(for: pending.merge))
        }
    }

    private var profileList: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Filter profiles", text: $search)
                    .textFieldStyle(.roundedBorder)
                Button("Select All Profiles") { profileIDs = Set(settings.profiles.map(\.id)) }
                Button("Clear Selection") { profileIDs.removeAll() }
                    .disabled(profileIDs.isEmpty)
            }
            List(visibleProfiles) { profile in
                Toggle(isOn: Binding(
                    get: { profileIDs.contains(profile.id) },
                    set: { selected in
                        if selected { profileIDs.insert(profile.id) } else { profileIDs.remove(profile.id) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: profile.name)
                        Text(verbatim: profile.bundleID).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
            }
            .listStyle(.inset)
            .frame(height: 250)
            .overlay {
                if visibleProfiles.isEmpty {
                    Text("No profiles match your search.").foregroundStyle(.secondary)
                }
            }
            Text("\(profileIDs.count) of \(settings.profiles.count) profiles selected")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func prepareImport(_ imported: LegacyImport) {
        let merge = SettingsMerge(current: currentSettings, incoming: imported.settings)
        let pending = PendingImport(merge: merge, imported: imported)
        if merge.replacementCount > 0 || !merge.profileTargetChanges.isEmpty {
            confirmation = pending
        } else {
            apply(pending)
        }
    }

    private func confirmationMessage(for merge: SettingsMerge) -> String {
        var changes = merge.profileTargetChanges.map { change in
            let manualSelection = String(localized: "manual selection", comment: "A profile with no target application.")
            let oldApp = change.oldBundleID.isEmpty ? manualSelection : change.oldBundleID
            let newApp = change.newBundleID.isEmpty ? manualSelection : change.newBundleID
            return String(localized: "“\(change.name)” will change from \(oldApp) to \(newApp).",
                          comment: "The profile name, old target application, and new target application.")
        }
        if merge.replacementCount > 0 {
            changes.insert(
                String(localized: "Import will replace \(merge.replacementCount) matching device mappings or macros."), at: 0
            )
        }
        return changes.joined(separator: "\n")
    }

    private func apply(_ pending: PendingImport) {
        onImport(pending.merge, pending.imported)
        dismiss()
    }
}
