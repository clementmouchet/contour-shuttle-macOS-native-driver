import SwiftUI

struct AppleIntelligenceDraftView: View {
    enum Response {
        case reply(String?, [AppShortcutMatch])
        case draft(AppleIntelligenceDraftRevision)
        case reverted
    }

    struct Session {
        fileprivate var destination = Destination.current
        fileprivate var models: Set<ShuttleModel>?
        fileprivate var manualProfileName = ""
        fileprivate var application: Application?
        fileprivate var startingPoint: ProfileStartingPoint?
        fileprivate var prompt = ""
        fileprivate var messages: [AppleIntelligenceDraftMessage] = []
        fileprivate var activities: [Int: [AppleIntelligenceDraftActivity]] = [:]

        init() {}

        fileprivate var newProfileName: String {
            if let application {
                let name = application.name.trimmingCharacters(in: .whitespacesAndNewlines)
                return name.isEmpty ? application.id : name
            }
            return manualProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var newProfilePreview: (name: String, bundleID: String?, startingPoint: ProfileStartingPoint?)? {
            guard destination == .newProfile else { return nil }
            let name = newProfileName
            return (name.isEmpty ? String(localized: "New Profile") : name, application?.id, startingPoint)
        }
    }

    fileprivate enum Destination {
        case current
        case newProfile
    }

    private enum ConversationAnchor {
        case introduction
        case latestMessage
        case proposedChanges
    }

    fileprivate struct Application {
        let id: String
        let name: String
    }

    let model: ShuttleModel
    let profileID: String?
    let profileName: String
    let profileBundleID: String?
    @Binding var session: Session
    let draft: AppleIntelligenceDraftReview?
    let browseApplication: (@escaping (_ id: String, _ name: String) -> Void) -> Void
    let unavailableReason: () -> String?
    let generate: @MainActor (
        [AppleIntelligenceDraftMessage], AppleIntelligenceDraftTarget, [ShuttleModel], @escaping AppleIntelligenceDraftActivity.Reporter
    ) async throws -> Response
    let onDraft: (AppleIntelligenceDraftRevision) -> Void
    let onApplyDraft: (Session) -> Bool
    let onDiscardDraft: () -> Void
    let onClose: () -> Void

    @ViewState private var showingChanges = false
    @ViewState private var pendingMessage: AppleIntelligenceDraftMessage?
    @ViewState private var activeRequest: UUID?
    @ViewState private var activity: [AppleIntelligenceDraftActivity] = []
    @ViewState private var task: Task<Void, Never>?
    @ViewState private var error: String?
    @ViewState private var unavailable: String?
    @FocusState private var promptFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Agents", systemImage: "person.2")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .nativeSettingsGlass(in: Circle())
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close Agents and Apple Intelligence")
                .help("Close Agents and Apple Intelligence")
            }
            .padding(12)
            Divider()
            conversation
            if unavailable == nil {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    if draft != nil { draftActions }
                    if let error { statusMessage(error) }
                    promptEditor
                    composerActions
                }
                .padding(12)
            }
        }
        .nativeSettingsButton(fallback: .automatic)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { unavailable = unavailableReason() }
        .onDisappear { task?.cancel() }
    }

    private var agentIntroduction: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Agents are the most powerful and effective way to manage settings without editing each mapping by hand.")
            Text("MCP (Model Context Protocol) lets agents inspect presets, find shortcuts, and validate backups.")
            Text("ACP (Agent Client Protocol) lets you review and approve proposed edits. Drafting in ACP requires Apple Intelligence.")
            HStack(spacing: 8) {
                Button("MCP Setup") { AgentSetupHelp.mcp.open() }
                Button("ACP and Command Line") { AgentSetupHelp.acp.open() }
            }
            .controlSize(.small)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private var appleIntelligenceIntroduction: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Apple Intelligence", systemImage: "sparkles")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if let unavailable {
                statusMessage(unavailable)
                Text("MCP and the local edit command are available on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text("Use Apple Intelligence for short, simple requests.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private var destinationFields: some View {
        let canChooseDestination = session.messages.isEmpty && task == nil && draft == nil
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                fieldLabel("Shuttle Models").gridColumnAlignment(.trailing)
                if canChooseDestination {
                    modelPicker
                } else {
                    modelSummary.help(modelNames)
                }
            }
            GridRow {
                fieldLabel("Profile")
                if canChooseDestination {
                    Picker("Profile", selection: $session.destination) {
                        Text(verbatim: profileName).tag(Destination.current)
                        Text("New Profile").tag(Destination.newProfile)
                    }
                    .nativeSettingsPicker()
                    .labelsHidden()
                } else {
                    let name = draft?.profileName ?? (session.destination == .current ? profileName : session.newProfileName)
                    Text(verbatim: name).lineLimit(1).help(name)
                }
            }
            if canChooseDestination && session.destination == .newProfile {
                GridRow {
                    fieldLabel("Application")
                    applicationField
                }
                if session.application == nil {
                    GridRow {
                        fieldLabel("Profile Name")
                        TextField("Profile Name", text: $session.manualProfileName)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
            if session.destination == .newProfile {
                GridRow {
                    fieldLabel("Start With")
                    if canChooseDestination {
                        Picker("Start With", selection: $session.startingPoint) {
                            Text("Choose…").tag(nil as ProfileStartingPoint?).disabled(true)
                            ForEach(ProfileStartingPoint.allCases, id: \.self) { point in
                                Text(verbatim: point.title).tag(Optional(point))
                            }
                        }
                        .nativeSettingsPicker()
                        .labelsHidden()
                    } else if let point = session.startingPoint {
                        Text(verbatim: point.title).lineLimit(1).help(point.title)
                    }
                }
            }
        }
        .font(.callout)
        .controlSize(.small)
    }

    private var selectedModels: Set<ShuttleModel> { session.models ?? [model] }

    private var orderedModels: [ShuttleModel] { ShuttleModel.allCases.filter(selectedModels.contains) }

    private var modelNames: String { orderedModels.map(\.name).formatted(.list(type: .and)) }

    private var modelSummary: some View {
        Group {
            if let model = orderedModels.first, selectedModels.count == 1 {
                Text(verbatim: model.name)
            } else if selectedModels.count == ShuttleModel.allCases.count {
                Text("All Shuttle Models")
            } else {
                Text("\(selectedModels.count) Models")
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel(modelNames)
    }

    private var modelPicker: some View {
        Menu {
            ForEach(ShuttleModel.allCases) { model in
                Toggle(isOn: Binding(
                    get: { selectedModels.contains(model) },
                    set: { selected in
                        var models = selectedModels
                        if selected { models.insert(model) }
                        else if models.count > 1 { models.remove(model) }
                        session.models = models
                    }
                )) {
                    Text(verbatim: model.name)
                }
                .disabled(selectedModels == [model])
            }
            Divider()
            Button("Select All Models") { session.models = Set(ShuttleModel.allCases) }
                .disabled(selectedModels.count == ShuttleModel.allCases.count)
        } label: {
            modelSummary
        }
        .nativeSettingsMenu()
        .accessibilityLabel("Shuttle Models")
        .accessibilityValue(modelNames)
        .help(modelNames)
    }

    private func fieldLabel(_ title: LocalizedStringKey) -> some View {
        Text(title).foregroundStyle(.secondary).fixedSize()
    }

    private var applicationField: some View {
        HStack(spacing: 6) {
            Button {
                browseApplication(selectApplication)
            } label: {
                HStack(spacing: 5) {
                    if session.application != nil {
                        Text(verbatim: session.newProfileName).lineLimit(1)
                    } else {
                        Text("Choose Application…").lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "folder")
                }
            }
            .accessibilityLabel("Choose Application…")
            .accessibilityValue(session.application == nil ? String(localized: "Manual Profile") : session.newProfileName)
            .help(session.application == nil ? String(localized: "Choose an app or leave blank for a manual profile.") : session.newProfileName)
            if session.application != nil {
                Button {
                    session.application = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .nativeSettingsButton(fallback: .borderless)
                .accessibilityLabel("Use Manual Profile")
                .help("Use Manual Profile")
            }
        }
    }

    private var draftTarget: AppleIntelligenceDraftTarget? {
        let name = session.newProfileName
        return switch session.destination {
        case .current: .existing(profileID: profileID)
        case .newProfile:
            session.startingPoint.flatMap { point in
                name.isEmpty ? nil : .newProfile(name: name, bundleID: session.application?.id, startingPoint: point)
            }
        }
    }

    private var requestText: String { session.prompt.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var visibleMessages: [AppleIntelligenceDraftMessage] {
        pendingMessage.map { session.messages + [$0] } ?? session.messages
    }

    private var conversation: some View {
        let transcript = visibleMessages
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    agentIntroduction.id(ConversationAnchor.introduction)
                    Divider()
                    appleIntelligenceIntroduction
                    if unavailable == nil {
                        destinationFields
                            .padding(.horizontal, 12)
                            .padding(.bottom, 10)
                        Divider()
                        conversationMessages(transcript)
                    }
                }
            }
            .frame(minHeight: 75, maxHeight: .infinity)
            .accessibilityLabel("Agents and Apple Intelligence")
            .defaultScrollAnchor(transcript.isEmpty || unavailable != nil ? .top : .bottom, for: .initialOffset)
            .onChange(of: transcript.count) { _, count in
                if count == 0 && draft == nil {
                    proxy.scrollTo(ConversationAnchor.introduction, anchor: .top)
                } else {
                    proxy.scrollTo(ConversationAnchor.latestMessage, anchor: .bottom)
                }
            }
            .onChange(of: activity) { _, steps in
                if task != nil && !steps.isEmpty {
                    proxy.scrollTo(ConversationAnchor.latestMessage, anchor: .bottom)
                }
            }
            .onChange(of: showingChanges) { _, expanded in
                if expanded { proxy.scrollTo(ConversationAnchor.proposedChanges, anchor: .top) }
            }
        }
    }

    private func conversationMessages(_ transcript: [AppleIntelligenceDraftMessage]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if transcript.isEmpty && draft == nil { examplePrompts }
            ForEach(transcript.indices, id: \.self) { index in
                if let steps = session.activities[index] {
                    AppleIntelligenceDraftActivityView(activities: steps, isRunning: false)
                }
                messageBubble(transcript[index])
            }
            if task != nil {
                AppleIntelligenceDraftActivityView(activities: activity, isRunning: true)
            }
            if let draft {
                if showingChanges { latestMessageAnchor }
                Divider()
                proposedChanges(draft)
                    .id(ConversationAnchor.proposedChanges)
            }
            if !showingChanges || draft == nil { latestMessageAnchor }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private var starterPrompts: [LocalizedStringResource] {
        let bundleID = session.destination == .newProfile ? session.application?.id : profileBundleID
        let usesSpecialists = AppleIntelligenceDraftModel.Strategy.configured == .specialists
        var prompts: [LocalizedStringResource] = [
            "I need Button 2 for a retry key today. Have that button send ⌃⇧A.",
            "Put Command+T on Button 3 and label it “New tab”.",
            "When I tap Button 4, it should type “[DRAFT]” exactly.",
            "Counterclockwise jog should send Option+Left Arrow, and Clockwise jog should send Option+Right Arrow.",
            "Only when I press Button 2 and Button 4 together, send Escape.",
            "This is a one-control change: Button 4 should send F7. The rest of this wheel layout is already correct.",
            "Put Command+N on Button 2 and call it New Window.",
            "Map Button 2 to Space.",
            "undo Button 2 cmd+z, redo Button 4 shift+cmd+z pls",
            "For Clockwise jog, send Control+Tab. For Counterclockwise jog, send Control+Shift+Tab.",
        ]
        if usesSpecialists && selectedModels == [.express] {
            prompts.insert("while I keep Button 3 down, one Jog Counterclockwise should send F11. A normal turn should keep its current job.", at: 5)
        }
        if let bundleID, AppShortcutLookup.isValidBundleID(bundleID) {
            var appPrompts: [LocalizedStringResource] = ["What keyboard shortcuts does this app have?"]
            switch bundleID.lowercased() {
            case "com.apple.finder":
                if usesSpecialists {
                    appPrompts.append("Can you give me Finder’s verified keys for “Show Path Bar”? This is a shortcut question.")
                } else {
                    appPrompts.append("What's the shortcut for Go to Folder?")
                }
            case "com.apple.safari":
                appPrompts.append("Which verified shortcut invokes Safari’s “Show Downloads” command?")
            case "com.apple.preview":
                if usesSpecialists {
                    appPrompts.append("What shortcut is attached to “Show Inspector” under the Window menu in Preview?")
                } else {
                    appPrompts.append("Which shortcut rotates an image to the left in Preview?")
                }
                appPrompts.append("Use Button 3 for Command+F. Give it the description “Find in PDF”.")
            case "com.apple.textedit" where !usesSpecialists:
                appPrompts.append("What is the shortcut for Make Plain Text?")
            default:
                break
            }
            prompts.insert(contentsOf: appPrompts, at: 1)
        }
        return prompts
    }

    private var examplePrompts: some View {
        LazyVStack(alignment: .leading, spacing: 6) {
            Text("Try a prompt")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(starterPrompts, id: \.key) { prompt in
                examplePrompt(prompt)
            }
        }
        .disabled(!requestText.isEmpty)
    }

    private func examplePrompt(_ prompt: LocalizedStringResource) -> some View {
        Button {
            session.prompt = String(localized: prompt)
            promptFocused = true
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(prompt)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "arrow.down.left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .nativeSettingsGlass(in: RoundedRectangle(cornerRadius: 6), fallback: .quaternary.opacity(0.65))
        }
        .buttonStyle(.plain)
        .help("Insert this example in the message field.")
    }

    private var latestMessageAnchor: some View {
        Color.clear.frame(height: 1)
            .accessibilityHidden(true)
            .id(ConversationAnchor.latestMessage)
    }

    private func messageBubble(_ message: AppleIntelligenceDraftMessage) -> some View {
        let fromUser = message.role == .user
        return HStack(alignment: .top, spacing: 0) {
            if fromUser { Spacer(minLength: 16) }
            VStack(alignment: .leading, spacing: 4) {
                Text(fromUser ? "You" : "Apple Intelligence")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if !message.text.isEmpty {
                    Text(verbatim: message.text)
                        .font(.callout)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let shortcuts = message.shortcuts {
                    ForEach(shortcuts.indices, id: \.self) { index in
                        let match = shortcuts[index]
                        let title = "\(match.displayCommand) · \(match.shortcut.label)"
                        Text(verbatim: shortcuts.count == 1 ? title : "\(index + 1). \(title)")
                            .font(.callout)
                            .textSelection(.enabled)
                        shortcutSource(match)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                fromUser ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.10),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .accessibilityElement(children: .contain)
            if !fromUser { Spacer(minLength: 16) }
        }
    }

    private func proposedChanges(_ draft: AppleIntelligenceDraftReview) -> some View {
        let showsModelNames = selectedModels.count > 1 || draft.models.count > 1
        return DisclosureGroup(isExpanded: $showingChanges) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(draft.models) { model in
                    let rows = draft.rows(for: model)
                    if !rows.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            if showsModelNames {
                                Text(verbatim: model.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            ForEach(rows, content: proposedChange)
                        }
                    }
                }
            }
            .padding(.top, 6)
        } label: {
            HStack(spacing: 5) {
                Text("Proposed Changes").font(.callout.weight(.medium))
                Text(draft.rows.count, format: .number).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func proposedChange(_ row: AppleIntelligenceDraftReview.Row) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: row.title).font(.callout.weight(.medium))
            HStack(alignment: .top, spacing: 5) {
                Text(verbatim: row.before).foregroundStyle(.secondary)
                Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(verbatim: row.after)
            }
            .font(.caption)
            .textSelection(.enabled)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Current: \(row.before). Proposed: \(row.after).")
            if let note = row.note {
                Text(verbatim: note).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let match = row.shortcutSource { shortcutSource(match) }
        }
        .accessibilityElement(children: .contain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func shortcutSource(_ match: AppShortcutMatch) -> some View {
        let label = switch match.source.kind {
        case .liveMenu: String(localized: "App menu")
        case .bundledHelp: String(localized: "App Help")
        case .standardMacOS: String(localized: "Standard macOS shortcut")
        }
        let title = match.source.kind == .liveMenu
            ? ((match.menuPath ?? []) + [match.command]).joined(separator: " › ")
            : match.source.title
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: label).foregroundStyle(.secondary)
            if let url = match.source.url {
                Link(destination: url) { Text(verbatim: title) }
            } else {
                Text(verbatim: title).foregroundStyle(.secondary)
            }
            if match.source.kind != .liveMenu, let context = match.menuPath?.joined(separator: " › "), !context.isEmpty {
                Text(verbatim: context).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var draftActions: some View {
        HStack {
            Button("Discard Draft") {
                discardDraft()
                appendStatus(String(localized: "Draft discarded."))
            }
            Spacer()
            Button("Apply Draft", action: applyDraft)
                .nativeSettingsButton(prominent: true)
        }
        .controlSize(.small)
        .disabled(task != nil)
    }

    private var composerLabel: LocalizedStringKey { session.messages.isEmpty ? "Mapping request" : "Reply" }

    private var promptEditor: some View {
        let input = Binding(get: { pendingMessage == nil ? session.prompt : "" }, set: { session.prompt = $0 })
        return ZStack(alignment: .topLeading) {
            TextEditor(text: input)
                .font(.callout)
                .scrollContentBackground(.hidden)
                .padding(4)
                .accessibilityLabel(Text(composerLabel))
                .focused($promptFocused)
            if input.wrappedValue.isEmpty && task == nil {
                Text(composerLabel)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 58)
        .background(.background, in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(promptFocused ? Color.accentColor : .secondary.opacity(0.25))
                .allowsHitTesting(false)
        }
        .disabled(task != nil)
    }

    private var composerActions: some View {
        HStack {
            if let task {
                Button("Stop") {
                    activeRequest = nil
                    task.cancel()
                }
            } else if !session.messages.isEmpty || draft != nil {
                Button("Start Over", action: resetConversation)
            }
            Spacer()
            Button("Send", action: sendMessage)
                .nativeSettingsButton(prominent: true)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(task != nil || requestText.isEmpty || draftTarget == nil)
        }
        .controlSize(.small)
    }

    private func statusMessage(_ message: String) -> some View {
        Label {
            Text(verbatim: message).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.circle")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    private func selectApplication(_ id: String, _ name: String) {
        guard id != SharedDriverSettings.appIdentifier, id != SharedDriverSettings.driverIdentifier else {
            error = String(localized: "Choose an application other than Shuttle OSS.")
            return
        }
        session.application = Application(id: id, name: name)
        error = nil
    }

    private func resetConversation() {
        session.messages.removeAll()
        session.activities.removeAll()
        session.prompt = ""
        discardDraft()
        error = nil
        promptFocused = true
    }

    private func discardDraft() {
        showingChanges = false
        onDiscardDraft()
    }

    private func applyDraft() {
        var appliedSession = session
        appliedSession.messages.append(.init(role: .assistant, text: String(localized: "Draft applied.")))
        appliedSession.destination = .current
        appliedSession.manualProfileName = ""
        appliedSession.application = nil
        appliedSession.startingPoint = nil
        if onApplyDraft(appliedSession) { showingChanges = false }
    }

    private func appendStatus(_ text: String) {
        session.messages.append(.init(role: .assistant, text: text))
    }

    private func sendMessage() {
        let request = requestText
        guard task == nil, !request.isEmpty, let target = draftTarget else { return }
        let models = orderedModels
        session.models = Set(models)
        let message = AppleIntelligenceDraftMessage(role: .user, text: request)
        let transcript = session.messages + [message]
        let requestID = UUID()
        error = nil
        pendingMessage = message
        activeRequest = requestID
        activity = [.init(.readingPreset)]
        task = Task { @MainActor in
            defer {
                pendingMessage = nil
                activeRequest = nil
                activity.removeAll()
                task = nil
                if !Task.isCancelled { promptFocused = true }
            }
            do {
                let response = try await generate(transcript, target, models) { event in
                    await MainActor.run {
                        guard activeRequest == requestID, !Task.isCancelled else { return }
                        if activity.last?.stage == event.stage {
                            if event.detail != nil { activity[activity.count - 1] = event }
                        } else {
                            activity.append(event)
                            if activity.count > 24 { activity.removeFirst() }
                        }
                    }
                }
                try Task.checkCancellation()
                session.prompt = ""
                session.messages = transcript
                session.activities[transcript.count] = activity
                switch response {
                case .reply(let question, let shortcuts):
                    session.messages.append(.init(role: .assistant, text: question ?? "", shortcuts: shortcuts))
                case .draft(let draft):
                    appendStatus(String(localized: "Preview updated."))
                    onDraft(draft)
                    if models.count > 1 || draft.review.rows.contains(where: { $0.note != nil || $0.shortcutSource != nil }) {
                        showingChanges = true
                    }
                case .reverted:
                    appendStatus(String(localized: "No pending changes."))
                    discardDraft()
                }
            } catch {
                if !Task.isCancelled {
                    self.error = error.localizedDescription
                }
            }
        }
    }
}

struct AppleIntelligenceDraftActivityView: View {
    let activities: [AppleIntelligenceDraftActivity]
    let isRunning: Bool
    @ViewState private var expanded = false

    var body: some View {
        if isRunning {
            VStack(alignment: .leading, spacing: 6) {
                Text("Drafting…")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                steps(from: activities.indices.suffix(4))
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
        } else {
            DisclosureGroup(isExpanded: $expanded) {
                steps(from: activities.indices)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            } label: {
                Text("Drafting steps").font(.callout.weight(.medium))
            }
        }
    }

    private func steps(from indices: Range<Int>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(indices, id: \.self) { index in
                let step = activities[index]
                let isCurrent = isRunning && index == activities.count - 1
                HStack(alignment: .top, spacing: 7) {
                    Group {
                        if isCurrent {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "checkmark").font(.caption2)
                        }
                    }
                    .frame(width: 13, height: 14)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: step.stage.title)
                            .font(.caption.weight(isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? .primary : .secondary)
                        if let detail = step.detail {
                            Text(verbatim: detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
