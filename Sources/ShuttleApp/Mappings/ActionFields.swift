import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ActionFields: View {
    @Binding var action: BindingAction
    @ObservedObject var recorder: ShortcutRecorder
    let control: ShuttleControl?
    let profiles: [AppProfile]
    let macros: [VendorMacro]
    var onEditText: ((BindingAction, ActionTextField) -> Void)? = nil
    var onFinishTextEdit: (() -> Void)? = nil
    @FocusState private var focusedText: ActionTextField?

    var body: some View {
        Group {
            NativeSettingsPicker("Action", selection: Binding(get: { action.kind }, set: changeKind)) {
                ForEach(ActionKind.allCases.filter { control != nil || $0 != .macro }) { item in
                    Text(item.title).tag(item)
                }
            }
            .onChange(of: action.kind) { recorder.stop() }
            actionOptions
            timingFields
            TextField("Description", text: textBinding(\.note, field: .description))
                .focused($focusedText, equals: .description)
        }
        .onChange(of: focusedText) { onFinishTextEdit?() }
        .onDisappear { onFinishTextEdit?() }
    }

    @ViewBuilder
    private var actionOptions: some View {
        switch action.kind {
        case .none:
            EmptyView()
        case .shortcut:
            ShortcutEditor(action: $action, recorder: recorder)
        case .scroll:
            NativeSettingsPicker("Direction", selection: $action.scrollDirection) {
                ForEach(ScrollDirection.allCases) { Text($0.title).tag($0) }
            }
            if !action.usesSmoothShuttleScroll {
                Stepper(value: $action.scrollLines, in: 1...200) { Text("\(action.scrollLines) lines per step") }
            }
            modifierFields
        case .openApplication:
            HStack {
                Text(verbatim: action.applicationURL?.lastPathComponent ?? String(localized: "No application selected"))
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Button("Choose…", action: chooseApplication)
                    .accessibilityLabel("Choose application to open")
            }
        case .openWebsite:
            TextField("Website URL", text: textBinding(\.websiteAddress, field: .websiteAddress))
                .focused($focusedText, equals: .websiteAddress)
            if action.websiteAddress != nil, action.websiteURL == nil {
                Text("Enter an HTTP or HTTPS URL.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .mouse:
            NativeSettingsPicker("Click", selection: $action.mouseAction) {
                Text("Choose a click").tag(nil as MouseAction?)
                ForEach(MouseAction.allCases) { Text($0.title).tag(Optional($0)) }
            }
            modifierFields
        case .system:
            NativeSettingsPicker("Control", selection: $action.systemAction, fallback: .menu) {
                Text("Choose a control").tag(nil as SystemAction?)
                ForEach(SystemAction.Category.allCases) { category in
                    Section(category.title) {
                        ForEach(SystemAction.allCases.filter { $0.category == category }) {
                            Text($0.title).tag(Optional($0))
                        }
                    }
                }
            }
            if action.systemAction == .energyMode {
                Text("Opens macOS settings where you can choose an energy mode.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .typeText:
            VStack(alignment: .leading, spacing: 6) {
                Text("Text").font(.callout)
                TextEditor(text: textBinding(\.text, field: .typedText))
                    .font(.body)
                    .frame(minHeight: 68)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.quaternary))
                    .accessibilityLabel("Text to type")
                    .focused($focusedText, equals: .typedText)
            }
        case .modifier:
            modifierFields
            if control?.supportsHold == true {
                Text("The modifier keys stay down until you release this control.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .switchProfile:
            NativeSettingsPicker("Profile", selection: Binding(get: { profileChoice }, set: setProfileChoice)) {
                Text("Next for Current App").tag(ProfileChoice.next)
                Text("Previous for Current App").tag(ProfileChoice.previous)
                Text("Automatic Selection").tag(ProfileChoice.automatic)
                ForEach(profiles) { Text(verbatim: $0.name).tag(ProfileChoice.profile($0.id)) }
                if case .profile(let id) = profileChoice, !profiles.contains(where: { $0.id == id }) {
                    Text("Missing Profile").tag(profileChoice)
                }
            }
        case .macro:
            NativeSettingsPicker("Macro", selection: $action.macroID) {
                Text("Choose a macro").tag(nil as String?)
                ForEach(macros) { Text(verbatim: $0.name).tag(Optional($0.id)) }
                if let id = action.macroID, !macros.contains(where: { $0.id == id }) {
                    Text("Missing Macro").tag(Optional(id))
                }
            }
            if let macro = macros.first(where: { $0.id == action.macroID }), macro.groups.count > 1 {
                Text("Each activation runs the next group.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func textBinding(_ path: WritableKeyPath<BindingAction, String?>, field: ActionTextField) -> Binding<String> {
        Binding(get: { action[keyPath: path] ?? "" }, set: { text in
            guard text != (action[keyPath: path] ?? "") else { return }
            var updated = action
            updated[keyPath: path] = text.isEmpty ? nil : text
            if let onEditText { onEditText(updated, field) }
            else { action = updated }
        })
    }

    private var modifierFields: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(ModifierKey.allCases) { modifier in
                Toggle(modifier.title, isOn: Binding(
                    get: { (action.modifierFlags ?? 0) & modifier.flag.rawValue != 0 },
                    set: { enabled in
                        var flags = CGEventFlags(rawValue: action.modifierFlags ?? 0)
                        if enabled { flags.insert(modifier.flag) } else { flags.remove(modifier.flag) }
                        action.modifierFlags = flags.isEmpty ? nil : flags.rawValue
                    }
                ))
            }
        }
    }

    @ViewBuilder
    private var timingFields: some View {
        if let control, control.supportsHold, action.canRepeat {
            let selection = repeatChoice(for: control)
            NativeSettingsPicker("Repetition", selection: Binding(get: { selection }, set: { choice in
                if choice != selection { setRepeatChoice(choice) }
            }), fallback: .menu) {
                Text("Once Only").tag(RepeatChoice.once)
                if action.kind == .shortcut {
                    Text("Hold Key Down").tag(RepeatChoice.hold)
                }
                if control.defaultRepeatMilliseconds != nil {
                    if action.kind == .scroll { Text("Smooth Scroll").tag(RepeatChoice.smoothScroll) }
                    Text("Shuttle Zone Interval").tag(RepeatChoice.automatic)
                }
                Text("As Fast as Possible").tag(RepeatChoice.interval(1))
                Section("Repeats per Second") {
                    ForEach(Self.repeatRates, id: \.self) { rate in
                        Text("\(rate) per second").tag(RepeatChoice.rate(rate))
                    }
                }
                Section("Slower Repeats") {
                    ForEach(Self.repeatSeconds, id: \.self) { seconds in
                        Text(verbatim: seconds == 1
                            ? String(localized: "Every second")
                            : String(localized: "Every \(seconds) seconds"))
                            .tag(RepeatChoice.interval(1_000 * seconds))
                    }
                }
                Text("Custom Interval…").tag(RepeatChoice.custom)
            }
            if selection == .custom {
                TextField("Repeat interval (ms)", value: Binding(
                    get: { action.repeatIntervalMilliseconds ?? 250 },
                    set: { setRepeatChoice(.interval(max($0, 1))) }
                ), format: .number.grouping(.never))
            }
        }
    }

    private enum RepeatChoice: Hashable {
        case once, hold, smoothScroll, automatic, rate(Int), interval(Int), custom
    }

    private static let repeatRates = [60, 45, 30, 15, 10, 5, 2]
    private static let repeatSeconds = 1...4

    private static func milliseconds(forRate rate: Int) -> Int {
        Int((1_000.0 / Double(rate)).rounded())
    }

    private func repeatChoice(for control: ShuttleControl) -> RepeatChoice {
        if action.holdsShortcut { return .hold }
        if action.shuttleScrollSpeed(for: control) != nil { return .smoothScroll }
        guard let interval = action.repeatInterval(for: control) else { return .once }
        guard action.repeatIntervalMilliseconds != nil else { return .automatic }
        if let rate = Self.repeatRates.first(where: { Self.milliseconds(forRate: $0) == interval || 1_000 / $0 == interval }) {
            return .rate(rate)
        }
        return interval == 1 || Self.repeatSeconds.contains(interval / 1_000) && interval % 1_000 == 0
            ? .interval(interval) : .custom
    }

    private func setRepeatChoice(_ value: RepeatChoice) {
        var updated = action
        updated.repeatsWhileHeld = value != .once
        updated.smoothShuttleScroll = value == .smoothScroll ? true : nil
        updated.repeatIntervalMilliseconds = nil
        updated.legacyRepeatCount = value == .hold ? -1 : nil
        updated.legacyRepeatDelay = nil
        updated.legacyStartDelay = nil
        switch value {
        case .rate(let rate): updated.repeatIntervalMilliseconds = Self.milliseconds(forRate: rate)
        case .interval(let interval): updated.repeatIntervalMilliseconds = interval
        case .custom: updated.repeatIntervalMilliseconds = 250
        default: break
        }
        action = updated
    }

    private func changeKind(_ kind: ActionKind) {
        guard action.kind != kind else { return }
        recorder.stop()
        if kind == .scroll, case let .shuttle(position)? = control, position != 0 {
            var updated = BindingAction.shuttleScroll(direction: position < 0 ? .up : .down)
            updated.note = action.note
            action = updated
            return
        }
        action = BindingAction(
            kind: kind,
            repeatsWhileHeld: kind == .shortcut || kind == .scroll,
            note: action.note,
            mouseAction: kind == .mouse ? .leftClick : nil,
            systemAction: kind == .system ? .playPause : nil
        )
    }

    private func chooseApplication() {
        recorder.stop()
        guard let window = NSApp.keyWindow else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let url = panel.url { action.applicationPath = url.path }
        }
    }

    private enum ProfileChoice: Hashable {
        case next, previous, automatic, profile(String)
    }

    private var profileChoice: ProfileChoice {
        if let target = action.profileTarget {
            return target.isEmpty ? .automatic : .profile(target)
        }
        return (action.profileSwitchDirection ?? 1) < 0 ? .previous : .next
    }

    private func setProfileChoice(_ choice: ProfileChoice) {
        var value = action
        value.profileSwitchDirection = nil
        switch choice {
        case .next: value.profileTarget = nil
        case .previous:
            value.profileTarget = nil
            value.profileSwitchDirection = -1
        case .automatic: value.profileTarget = ""
        case .profile(let id): value.profileTarget = id
        }
        action = value
    }
}
