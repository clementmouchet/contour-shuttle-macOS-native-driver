import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct StudioPresetImportView: View {
    struct Request: Identifiable {
        let id = UUID()
        let filename: String
        let preset: UlanziStudioPreset
        let initialModel: ShuttleModel
    }

    private enum ReviewItem: Hashable {
        case mapping(StudioControl)
        case issue(Int)
    }

    private struct Application {
        let id: String
        let name: String

        init?(url: URL) {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  id != SharedDriverSettings.appIdentifier, id != SharedDriverSettings.driverIdentifier else { return nil }
            self.id = id
            name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
        }
    }

    let request: Request
    let onImport: (StudioShuttleImport, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @ViewState private var model: ShuttleModel
    @ViewState private var application: Application?
    @ViewState private var xpressSides: [StudioShuttleImport.XpressSide: StudioControl] = [:]
    @ViewState private var focus: StudioShuttleImport.Focus?
    @ViewState private var choosingApplication = false
    @ViewState private var applicationError: String?

    init(request: Request, onImport: @escaping (StudioShuttleImport, String?) -> Void) {
        self.request = request
        self.onImport = onImport
        _model = ViewState(wrappedValue: request.initialModel)
        let suggested = request.preset.applicationBundleID.flatMap { id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).flatMap(Application.init(url:))
        }
        _application = ViewState(wrappedValue: suggested)
    }

    var body: some View {
        let plan = StudioShuttleImport(preset: request.preset, model: model, xpressSides: xpressSides)
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Import Ulanzi Studio Preset").font(.headline)
                Text(verbatim: request.preset.name)
                Text(verbatim: request.filename).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack {
                NativeSettingsPicker("Shuttle Model", selection: $model) {
                    ForEach(ShuttleModel.allCases) { item in
                        Text(verbatim: item.name).tag(item)
                    }
                }
                .fixedSize()
                Spacer()
                Menu {
                    Button("Use Manual Profile") { application = nil }
                    Button("Choose Application…") { choosingApplication = true }
                } label: {
                    if let application { Text(verbatim: application.name) } else { Text("Manual Profile") }
                }
                .nativeSettingsMenu()
                .fixedSize()
                .accessibilityLabel("Profile Application")
            }
            if model == .express, StudioShuttleImport.XpressSide.allCases.contains(where: { side in
                side.choices(in: request.preset).count > 1
            }) {
                sideChoices
            }
            diagrams(plan)
            review(plan)
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Import Profile") {
                    onImport(plan, application?.id)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!plan.hasActions)
            }
        }
        .nativeSettingsButton(fallback: .automatic)
        .padding(18)
        .frame(width: 580)
        .fileImporter(isPresented: $choosingApplication, allowedContentTypes: [.applicationBundle]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let selected = Application(url: url) else {
                    applicationError = String(localized: "Choose a macOS application with a bundle identifier.")
                    return
                }
                application = selected
            } catch let error as CocoaError where error.code == .userCancelled {
                return
            } catch {
                applicationError = error.localizedDescription
            }
        }
        .alert("Shuttle OSS", isPresented: Binding(get: { applicationError != nil }, set: {
            if !$0 { applicationError = nil }
        })) {
            Button("OK", role: .cancel) { applicationError = nil }
        } message: {
            Text(verbatim: applicationError ?? "")
        }
    }

    private var sideChoices: some View {
        HStack(spacing: 16) {
            ForEach(StudioShuttleImport.XpressSide.allCases) { side in
                let controls = side.choices(in: request.preset)
                if let preferred = controls.first, controls.count > 1 {
                    NativeSettingsPicker(Text(verbatim: side.label), selection: Binding(
                        get: { xpressSides[side] ?? preferred },
                        set: { source in
                            xpressSides[side] = source
                            focus = .source(source)
                        }
                    )) {
                        ForEach(controls, id: \.self) { source in
                            Text(verbatim: source.displayName).tag(source)
                        }
                    }
                    .fixedSize()
                }
            }
        }
    }

    private func diagrams(_ plan: StudioShuttleImport) -> some View {
        let active = plan.focusedRow(for: focus)
        let source = active?.source ?? focusedSource
        let destination = active.map { StudioShuttleImport.diagramControl(for: $0.destination) } ?? focusedDestination
        return HStack(alignment: .center, spacing: 12) {
            VStack(spacing: 5) {
                Text("Ulanzi D100H").font(.caption.weight(.semibold))
                StudioDialDiagram(selected: source, mapped: Set(plan.rows.map(\.source))) { control in
                    focus = .source(control)
                }
                .frame(height: 170)
            }
            .frame(maxWidth: .infinity)

            Image(systemName: "arrow.right")
                .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityHidden(true)

            VStack(spacing: 5) {
                Text(verbatim: model.name).font(.caption.weight(.semibold))
                DeviceIllustration(model: model, selected: destination, pressedButtons: [], shuttlePosition: 0,
                                   jogDirection: 0, compact: true, mapped: Set(plan.rows.map { StudioShuttleImport.diagramControl(for: $0.destination) })) { control in
                    focus = .destination(control)
                }
                .frame(height: 170)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var focusedSource: StudioControl? {
        if case .source(let control) = focus { return control }
        return nil
    }

    private var focusedDestination: ShuttleControl? {
        if case .destination(let control) = focus { return StudioShuttleImport.diagramControl(for: control) }
        return nil
    }

    private func review(_ plan: StudioShuttleImport) -> some View {
        let active = plan.focusedRow(for: focus)
        return ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 7) {
                    if plan.hasActions {
                        mappingColumns(String(localized: "D100H Control"), String(localized: "Shuttle Control"),
                                       String(localized: "Action"))
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                        ForEach(plan.rows) { row in
                            mappingRow(row, selected: row.id == active?.id)
                                .id(ReviewItem.mapping(row.source))
                        }
                    } else {
                        Text("This preset has no supported actions for this Shuttle model.").foregroundStyle(.secondary)
                    }
                    if !plan.issues.isEmpty {
                        Divider().padding(.vertical, 3)
                        Text("Not Imported").font(.subheadline.weight(.semibold))
                        ForEach(Array(plan.issues.enumerated()), id: \.offset) { index, issue in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: issue.control?.displayName ?? issue.source).font(.callout.weight(.medium))
                                Text(verbatim: issue.message).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(4)
                            .background(.tint.opacity(active == nil && focusedSource != nil && issue.control == focusedSource ? 0.12 : 0),
                                        in: RoundedRectangle(cornerRadius: 5))
                            .id(ReviewItem.issue(index))
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: focus) {
                if let active {
                    scroll.scrollTo(ReviewItem.mapping(active.source), anchor: .center)
                } else if let focusedSource, let index = plan.issues.firstIndex(where: { $0.control == focusedSource }) {
                    scroll.scrollTo(ReviewItem.issue(index), anchor: .center)
                }
            }
        }
        .frame(height: 198)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 7))
    }

    private func mappingRow(_ row: StudioShuttleImport.Row, selected: Bool) -> some View {
        let action = summary(for: row.action)
        return Button {
            focus = .source(row.source)
        } label: {
            mappingColumns(row.source.displayName, row.destination.title, action)
                .font(.callout)
                .padding(6)
                .background(.tint.opacity(selected ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(row.source.displayName) to \(row.destination.title), \(action)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func mappingColumns(_ source: String, _ destination: String, _ action: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(verbatim: source).frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: destination).frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: action).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func summary(for action: BindingAction) -> String {
        if action.kind == .macro, let macro = request.preset.macros.first(where: { $0.id == action.macroID }) {
            return macro.name
        }
        let value = action.kind == .typeText ? action.text ?? action.summary : action.summary
        let prefix = String(value.prefix(90)).components(separatedBy: .newlines).joined(separator: " ")
        return value.dropFirst(90).isEmpty ? prefix : prefix + "…"
    }
}
