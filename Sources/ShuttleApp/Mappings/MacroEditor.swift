import SwiftUI

struct MacroEditor: View {
    let profiles: [AppProfile]
    let onSave: ([VendorMacro]) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = ShortcutRecorder()
    @ViewState private var macros: [VendorMacro]
    @ViewState private var selectedID: String?
    @ViewState private var groupIndex = 0
    @ViewState private var stepIndex: Int?

    init(macros: [VendorMacro], profiles: [AppProfile], onSave: @escaping ([VendorMacro]) -> Void) {
        _macros = ViewState(wrappedValue: macros)
        _selectedID = ViewState(wrappedValue: macros.first?.id)
        self.profiles = profiles
        self.onSave = onSave
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    List(macros, selection: $selectedID) { macro in
                        Text(verbatim: macro.name).tag(macro.id)
                    }
                    HStack {
                        Button(action: addMacro) { macroListIcon(adding: true) }
                            .accessibilityLabel("Add macro")
                        Button(action: removeMacro) { macroListIcon(adding: false) }
                            .disabled(selectedID == nil)
                            .accessibilityLabel("Remove macro")
                        Spacer()
                    }
                    .padding(10)
                }
                .frame(width: 210)
                Divider()
                if let index = macros.firstIndex(where: { $0.id == selectedID }) {
                    macroDetails($macros[index])
                } else {
                    ContentUnavailableView("No Macro Selected", systemImage: "list.bullet.rectangle")
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") {
                    onSave(macros)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .nativeSettingsButton(fallback: .automatic)
        .frame(width: 810, height: 520)
        .onChange(of: selectedID) { selectGroup(0) }
        .onDisappear { recorder.stop() }
    }

    private func macroDetails(_ macro: Binding<VendorMacro>) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Name", text: macro.name)
            HStack {
                NativeSettingsPicker("Group", selection: Binding(get: { groupIndex }, set: selectGroup)) {
                    ForEach(macro.wrappedValue.groups.indices, id: \.self) { index in
                        Text("Group \(index + 1)").tag(index)
                    }
                }
                Button("Add Group") {
                    macro.groups.wrappedValue.append([])
                    selectGroup(macro.wrappedValue.groups.count - 1)
                }
                Button("Remove Group") {
                    guard macro.wrappedValue.groups.indices.contains(groupIndex) else { return }
                    macro.groups.wrappedValue.remove(at: groupIndex)
                    selectGroup(0)
                }
                .disabled(macro.wrappedValue.groups.count <= 1)
            }
            if macro.wrappedValue.groups.indices.contains(groupIndex) {
                stepEditor(macro.groups[groupIndex])
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func stepEditor(_ steps: Binding<[MacroStep]>) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                List(selection: Binding(get: { stepIndex }, set: selectStep)) {
                    ForEach(steps.wrappedValue.indices, id: \.self) { index in
                        Text(steps.wrappedValue[index].action.summary).lineLimit(1).tag(index)
                    }
                }
                HStack {
                    Button("Add Step") {
                        steps.wrappedValue.append(MacroStep(action: BindingAction()))
                        selectStep(steps.wrappedValue.count - 1)
                    }
                    Button {
                        if let stepIndex, steps.wrappedValue.indices.contains(stepIndex) {
                            steps.wrappedValue.remove(at: stepIndex)
                            selectStep(nil)
                        }
                    } label: { macroListIcon(adding: false) }
                    .help("Remove step")
                    .accessibilityLabel("Remove step")
                    .disabled(stepIndex == nil)
                    Button { moveStep(-1, in: steps) } label: { Image(systemName: "arrow.up") }
                        .help("Move step up")
                        .accessibilityLabel("Move step up")
                        .disabled((stepIndex ?? 0) == 0)
                    Button { moveStep(1, in: steps) } label: { Image(systemName: "arrow.down") }
                        .help("Move step down")
                        .accessibilityLabel("Move step down")
                        .disabled((stepIndex ?? steps.wrappedValue.count) >= steps.wrappedValue.count - 1)
                }
            }
            .frame(width: 215)

            if let stepIndex, steps.wrappedValue.indices.contains(stepIndex) {
                let step = steps[stepIndex]
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ActionFields(action: step.action, recorder: recorder, control: nil, profiles: profiles, macros: [])
                        TextField("Delay before step (ms)", value: Binding(
                            get: { step.wrappedValue.delayMilliseconds ?? 0 },
                            set: { step.delayMilliseconds.wrappedValue = max(0, $0) }
                        ), format: .number.grouping(.never))
                    }
                    .padding(4)
                }
            }
        }
    }

    private func macroListIcon(adding: Bool) -> some View {
        ZStack {
            Capsule().frame(width: 11, height: 1.5)
            if adding {
                Capsule().frame(width: 1.5, height: 11)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }

    private func addMacro() {
        let macro = VendorMacro(id: UUID().uuidString, name: String(localized: "Untitled Macro"), groups: [[]])
        macros.append(macro)
        selectedID = macro.id
    }

    private func removeMacro() {
        guard let selectedID else { return }
        macros.removeAll { $0.id == selectedID }
        self.selectedID = macros.first?.id
    }

    private func selectGroup(_ index: Int) {
        groupIndex = index
        selectStep(nil)
    }

    private func selectStep(_ index: Int?) {
        recorder.stop()
        stepIndex = index
    }

    private func moveStep(_ direction: Int, in steps: Binding<[MacroStep]>) {
        guard let stepIndex, steps.wrappedValue.indices.contains(stepIndex),
              steps.wrappedValue.indices.contains(stepIndex + direction) else { return }
        steps.wrappedValue.swapAt(stepIndex, stepIndex + direction)
        selectStep(stepIndex + direction)
    }
}
