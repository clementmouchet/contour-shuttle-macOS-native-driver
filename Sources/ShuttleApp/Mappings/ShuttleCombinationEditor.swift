import AppKit
import SwiftUI

struct ShuttleCombinationEditor: View {
    @ObservedObject var driver: SettingsDriver
    let model: ShuttleModel
    let profileID: String?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var shortcutRecorder = ShortcutRecorder()
    @ViewState private var selection = ShuttleCombination(buttons: [])
    @ViewState private var isRecording = false
    @ViewState private var recordingError = false
    @ViewState private var recordRingAs = RingRecording.zone
    @ViewState private var showsMacros = false

    #if DOCUMENTATION_SCREENSHOTS
    init(driver: SettingsDriver, model: ShuttleModel, profileID: String?,
         selection: ShuttleCombination = ShuttleCombination(buttons: [])) {
        self.driver = driver
        self.model = model
        self.profileID = profileID
        _selection = ViewState(wrappedValue: selection)
    }
    #endif

    private enum WheelMode: Hashable { case none, jog, zone, transition }
    private enum RingRecording: Hashable { case zone, transition }

    private var profile: AppProfile? { driver.settings.profile(withID: profileID) }
    private var combinations: [ShuttleCombination: BindingAction] {
        driver.settings.combinationActions(for: model, profileID: profileID)
    }
    private var localCombinations: [ShuttleCombination: BindingAction] {
        driver.settings.localCombinationActions(for: model, profileID: profileID)
    }
    private var canRecord: Bool { driver.devices.contains { $0.model == model } }
    private var recordingActivity: DeviceActivity? {
        guard isRecording else { return nil }
        return driver.devices.lazy.filter { $0.model == model }.compactMap { driver.activity[$0.id] }
            .first { !$0.buttons.isEmpty || $0.shuttlePosition != 0 || $0.jogDirection != 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Combinations").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                HStack(spacing: 6) {
                    Text(verbatim: model.name)
                    Text("·").accessibilityHidden(true)
                    Text(verbatim: profile?.name ?? MappingSettings.defaultProfileDisplayName)
                }
                .foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 16) {
                savedCombinations.frame(width: 218)
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    controls
                    if selection.isValid(for: model) {
                        Divider()
                        actionEditor(for: selection)
                            .disabled(isRecording)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 419)

            HStack {
                if localCombinations[selection] != nil {
                    Button(hasFallback(selection) ? "Use All Applications" : "Remove Combination") {
                        driver.setCombinationAction(nil, for: selection, model: model, profileID: profileID)
                    }
                    .disabled(isRecording)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .nativeSettingsButton(fallback: .automatic)
        .padding(20)
        .frame(width: 762)
        .onChange(of: selection) { _, _ in
            shortcutRecorder.stop()
            driver.history.finishCoalescing()
        }
        .onChange(of: canRecord) { _, connected in
            if !connected { stopRecording() }
        }
        .onChange(of: driver.capturedCombination) { _, captured in
            guard isRecording, let captured, captured.isValid(for: model) else { return }
            stopRecording()
            if recordRingAs == .zone, case .shuttleTransition(_, let to) = captured.wheel {
                selection = ShuttleCombination(buttons: captured.buttons, wheel: .shuttle(to))
            } else {
                selection = captured
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            shortcutRecorder.stop()
            stopRecording()
        }
        .onDisappear {
            stopRecording()
            shortcutRecorder.stop()
            driver.history.finishCoalescing()
        }
        .sheet(isPresented: $showsMacros) {
            MacroEditor(macros: driver.settings.macros ?? [], profiles: driver.settings.profiles) { macros in
                var settings = driver.settings
                settings.macros = macros.isEmpty ? nil : macros
                driver.replaceMappings(with: settings, undoName: String(localized: "Edit Macros"))
            }
        }
    }

    private var savedCombinations: some View {
        let saved = combinations
        let sorted = saved.keys.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Saved Combinations").font(.headline)
            Group {
                if sorted.isEmpty {
                    Text("No combinations yet.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(10)
                } else {
                    List(sorted, id: \.self, selection: Binding<ShuttleCombination?>(
                        get: { saved[selection] == nil ? nil : selection },
                        set: { if let chosen = $0 { selection = chosen } }
                    )) { combination in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: combination.title).font(.callout.weight(.medium)).lineLimit(2)
                            if let action = saved[combination] {
                                Text(verbatim: action.kind == .none ? String(localized: "Disabled") : action.summary)
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        .padding(.vertical, 3)
                        .tag(combination)
                        .help(combination.title)
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("Saved combinations")
                }
            }
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))

            Button("New Combination", systemImage: "plus") { selection = ShuttleCombination(buttons: []) }
                .disabled(selection.buttons.isEmpty && selection.wheel == nil)
        }
        .disabled(isRecording)
    }

    private var controls: some View {
        HStack(alignment: .top, spacing: 12) {
            let activity = recordingActivity
            DeviceIllustration(model: model, selected: isRecording ? nil : diagramWheel,
                               pressedButtons: activity?.buttons ?? [],
                               shuttlePosition: activity?.shuttlePosition ?? diagramRingPosition,
                               jogDirection: activity?.jogDirection ?? 0, compact: true,
                               selectedButtons: isRecording ? [] : selection.buttons, onSelect: selectControl)
                .frame(width: 185, height: 208)
                .allowsHitTesting(!isRecording)
                .accessibilityHidden(isRecording)

            VStack(alignment: .leading, spacing: 10) {
                Button(isRecording ? "Cancel Recording" : "Record Combination…", systemImage: "record.circle") {
                    if isRecording { stopRecording() }
                    else { startRecording() }
                }
                .disabled(!canRecord)
                .help(canRecord ? "Record a combination from the connected shuttle" : "Connect this shuttle model to record")

                if isRecording {
                    Text("Hold the buttons while using a wheel. A jog turn records immediately. To record the outer ring, move it and then release a button.")
                        .font(.callout).foregroundStyle(.secondary)
                    NativeSettingsPicker("Record Ring As", selection: $recordRingAs, fallback: .menu) {
                        Text("Ring Zone").tag(RingRecording.zone)
                        Text("Ring Transition").tag(RingRecording.transition)
                    }
                } else {
                    if recordingError {
                        Text("Recording couldn’t start. Select controls on the diagram.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    wheelControls
                    if selection.isValid(for: model) {
                        Text(verbatim: selection.title).font(.headline).lineLimit(2)
                    } else {
                        Text("Select at least two buttons, or a button and a wheel input.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var wheelMode: WheelMode {
        switch selection.wheel {
        case .jog: .jog
        case .shuttle: .zone
        case .shuttleTransition: .transition
        default: .none
        }
    }

    private var wheelControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            NativeSettingsPicker("Wheel Input", selection: Binding(get: { wheelMode }, set: setWheelMode), fallback: .menu) {
                Text("None").tag(WheelMode.none)
                Text("Jog Turn").tag(WheelMode.jog)
                Text("Ring Zone").tag(WheelMode.zone)
                Text("Ring Transition").tag(WheelMode.transition)
            }

            switch selection.wheel {
            case .jog(let direction):
                NativeSettingsPicker("Direction", selection: Binding(get: { direction }, set: { setWheel(.jog($0)) }), fallback: .menu) {
                    Text("Counterclockwise").tag(-1)
                    Text("Clockwise").tag(1)
                }
            case .shuttle(let position):
                positionPicker("Zone", position: position) { setWheel(.shuttle($0)) }
            case .shuttleTransition(let from, let to):
                HStack {
                    positionPicker("From", position: from, excluding: to) {
                        setWheel(.shuttleTransition(from: $0, to: to))
                    }
                    positionPicker("To", position: to, excluding: from) {
                        setWheel(.shuttleTransition(from: from, to: $0))
                    }
                }
            default:
                EmptyView()
            }
        }
    }

    private func positionPicker(_ title: LocalizedStringKey, position: Int, excluding: Int? = nil,
                                set: @escaping (Int) -> Void) -> some View {
        NativeSettingsPicker(title, selection: Binding(get: { position }, set: set), fallback: .menu) {
            ForEach((-7...7).filter { $0 != excluding }, id: \.self) { value in
                Text(verbatim: ShuttleControl.positionLabel(value)).tag(value)
            }
        }
    }

    private var diagramWheel: ShuttleControl? {
        if case .shuttleTransition(let from, let to) = selection.wheel { return .shuttle(to == 0 ? from : to) }
        return selection.wheel
    }

    private var ringTarget: Int? {
        switch selection.wheel {
        case .shuttle(let position), .shuttleTransition(_, let position): position
        default: nil
        }
    }

    private var diagramRingPosition: Int {
        guard !isRecording, case .shuttle(let position) = diagramWheel else { return 0 }
        return position
    }

    private func selectControl(_ control: ShuttleControl) {
        if case .button(let number) = control {
            var buttons = selection.buttons
            if buttons.remove(number) == nil { buttons.insert(number) }
            selection = ShuttleCombination(buttons: buttons, wheel: selection.wheel)
        } else {
            setWheel(selection.wheel == control ? nil : control)
        }
    }

    private func setWheel(_ wheel: ShuttleControl?) {
        selection = ShuttleCombination(buttons: selection.buttons, wheel: wheel)
    }

    private func setWheelMode(_ mode: WheelMode) {
        guard mode != wheelMode else { return }
        switch mode {
        case .none: setWheel(nil)
        case .jog: setWheel(.jog(1))
        case .zone: setWheel(.shuttle(ringTarget ?? 1))
        case .transition:
            let to = ringTarget ?? 1
            setWheel(.shuttleTransition(from: to == 0 ? 1 : 0, to: to))
        }
    }

    private func hasFallback(_ combination: ShuttleCombination) -> Bool {
        profileID != nil && driver.settings.inheritsCombinations(for: model, profileID: profileID)
            && driver.settings.combinationActions(for: model, profileID: nil)[combination] != nil
    }

    private func actionEditor(for combination: ShuttleCombination) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                let current = driver.settings.combinationActions(for: model, profileID: profileID)[combination]
                if profileID != nil, current != nil, localCombinations[combination] == nil {
                    Text("Inherited from All Applications").font(.caption).foregroundStyle(.secondary)
                }
                ActionFields(
                    action: Binding(
                        get: { driver.settings.combinationActions(for: model, profileID: profileID)[combination] ?? BindingAction() },
                        set: { driver.setCombinationAction($0, for: combination, model: model, profileID: profileID) }
                    ),
                    recorder: shortcutRecorder, control: combination.wheel ?? .jog(1),
                    profiles: driver.settings.profiles, macros: driver.settings.macros ?? [],
                    onEditText: { action, field in
                        driver.setCombinationAction(action, for: combination, model: model, profileID: profileID, textField: field)
                    },
                    onFinishTextEdit: driver.history.finishCoalescing
                )
                if current?.kind == .macro {
                    Button("Edit Macros…", systemImage: "list.bullet.rectangle") { showsMacros = true }
                }
            }
            .id(combination)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 3)
        }
    }

    private func startRecording() {
        shortcutRecorder.stop()
        driver.history.finishCoalescing()
        isRecording = driver.beginCombinationCapture(for: model)
        recordingError = !isRecording
    }

    private func stopRecording() {
        guard isRecording else { return }
        isRecording = false
        driver.endCombinationCapture()
    }
}
