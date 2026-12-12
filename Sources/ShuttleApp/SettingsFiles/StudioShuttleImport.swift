import Foundation

struct StudioShuttleImport {
    enum XpressSide: CaseIterable, Identifiable {
        case left, right

        var id: Self { self }

        var label: String {
            switch self {
            case .left: String(localized: "Left Side")
            case .right: String(localized: "Right Side")
            }
        }

        func choices(in preset: UlanziStudioPreset) -> [StudioControl] {
            let controls: [StudioControl] = self == .left ? [.lowerLeft, .upperLeft] : [.lowerRight, .upperRight]
            return controls.filter { preset.bindings[$0]?.isAssigned == true }
        }
    }

    enum Focus: Equatable {
        case source(StudioControl)
        case destination(ShuttleControl)
    }

    struct Row: Identifiable {
        let source: StudioControl
        let destination: ShuttleControl
        let action: BindingAction

        var id: StudioControl { source }
    }

    let model: ShuttleModel
    let rows: [Row]
    let issues: [UlanziStudioPreset.Issue]
    private let macros: [VendorMacro]

    var hasActions: Bool { !rows.isEmpty }

    init(preset: UlanziStudioPreset, model: ShuttleModel, xpressSides: [XpressSide: StudioControl] = [:]) {
        self.model = model
        let placements = Self.placements(for: model, preset: preset, xpressSides: xpressSides)
        var rows: [Row] = []
        var issues = preset.issues
        for control in StudioControl.allCases {
            if var action = preset.bindings[control], action.isAssigned {
                if let destination = placements[control] {
                    action.repeatsWhileHeld = false
                    rows.append(Row(source: control, destination: destination, action: action))
                } else {
                    issues.append(.init(control: control, source: control.displayName,
                                        message: Self.unmappedMessage(for: control, model: model)))
                }
            }
            for gesture in StudioGesture.allCases where preset.gestures[control]?[gesture]?.isAssigned == true {
                issues.append(.init(control: control, source: gesture.title,
                                    message: String(localized: "\(gesture.title) has no matching Shuttle trigger.")))
            }
        }
        self.rows = rows
        self.issues = issues
        let macroIDs = Set(rows.compactMap { $0.action.kind == .macro ? $0.action.macroID : nil })
        self.macros = preset.macros.filter { macroIDs.contains($0.id) }
    }

    func focusedRow(for focus: Focus?) -> Row? {
        switch focus {
        case .source(let control): rows.first { $0.source == control }
        case .destination(let control): rows.first { Self.diagramControl(for: $0.destination) == Self.diagramControl(for: control) }
        case nil: rows.first
        }
    }

    static func diagramControl(for control: ShuttleControl) -> ShuttleControl {
        if case .shuttleTransition(let from, let to) = control { return .shuttle((to - from).signum()) }
        return control
    }

    func makeSettings(name: String, applicationBundleID: String?) -> MappingSettings {
        var bindings = DeviceBindings()
        for row in rows { bindings[row.destination] = row.action }
        let profile = AppProfile(id: UUID().uuidString, name: name, devices: [model.rawValue: bindings],
                                 targetBundleID: applicationBundleID ?? "")
        return MappingSettings(profiles: [profile], macros: macros.isEmpty ? nil : macros)
    }

    private static func placements(for model: ShuttleModel, preset: UlanziStudioPreset,
                                   xpressSides: [XpressSide: StudioControl]) -> [StudioControl: ShuttleControl] {
        var placements: [StudioControl: ShuttleControl] = [
            .counterclockwise: .jog(-1), .clockwise: .jog(1),
            .heldCounterclockwise: .shuttleTransition(from: 0, to: -1),
            .heldClockwise: .shuttleTransition(from: 0, to: 1),
        ]
        var buttons: [StudioControl: Int]
        switch model {
        case .express:
            let center: StudioControl = preset.bindings[.topMiddle]?.isAssigned == true ? .topMiddle : .dialPress
            buttons = [.topLeft: 2, center: 3, .topRight: 4]
            for side in XpressSide.allCases {
                let choices = side.choices(in: preset)
                let requested = xpressSides[side].flatMap { choices.contains($0) ? $0 : nil }
                if let source = requested ?? choices.first { buttons[source] = side == .left ? 1 : 5 }
            }
        case .proV1, .proV2:
            buttons = [
                .topLeft: 1, .topMiddle: 7, .topRight: 4, .upperLeft: 5, .upperRight: 9,
                .lowerLeft: model == .proV2 ? 14 : 10, .lowerRight: model == .proV2 ? 15 : 11,
                .dialPress: 6,
            ]
        }
        for (control, button) in buttons { placements[control] = .button(button) }
        return placements
    }

    private static func unmappedMessage(for control: StudioControl, model: ShuttleModel) -> String {
        if model == .express {
            switch control {
            case .upperLeft, .upperRight, .lowerLeft, .lowerRight:
                return String(localized: "The other action is selected for this Xpress side button.")
            case .dialPress:
                return String(localized: "The jog has no press action, and the center button is already assigned to Top Middle.")
            default: break
            }
        }
        return String(localized: "This control has no matching Shuttle input.")
    }
}
