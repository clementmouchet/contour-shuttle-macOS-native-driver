import SwiftUI

struct MappingTable: View {
    let model: ShuttleModel
    let bindings: DeviceBindings
    let activity: DeviceActivity
    let transitions: [ShuttleControl]
    @Binding var selection: ShuttleControl?
    @ViewState private var transitionsExpanded = false

    var body: some View {
        Table(of: Row.self, selection: $selection) {
            TableColumn("Control") { row in
                HStack(spacing: 5) {
                    Circle().fill(.tint).frame(width: 5, height: 5)
                        .opacity(row.isActive ? 1 : 0)
                        .accessibilityHidden(true)
                    Text(row.name).lineLimit(1)
                        .foregroundStyle(row.isActive ? Color.accentColor : .primary)
                }
            }
            .width(min: 100, ideal: 135)
            TableColumn("Assignment") { row in
                Text(verbatim: row.action.isAssigned ? row.action.summary : String(localized: "Unassigned"))
                    .foregroundStyle(row.action.isAssigned ? .primary : .secondary)
                    .lineLimit(1)
            }
            .width(min: 90, ideal: 135)
            TableColumn("Description") { row in
                if let note = row.action.note {
                    Text(verbatim: note).lineLimit(1).help(note)
                }
            }
            .width(min: 75, ideal: 155)
        } rows: {
            Section("Buttons") {
                ForEach((1...model.buttonCount).map { row(.button($0)) }) { TableRow($0) }
            }
            Section("Jog") {
                TableRow(row(.jog(-1)))
                TableRow(row(.jog(1)))
            }
            Section("Shuttle Positions") {
                ForEach((-7...7).map { row(.shuttle($0)) }) { TableRow($0) }
            }
            Section("Shuttle Transitions", isExpanded: $transitionsExpanded) {
                ForEach(transitions.map(row)) { TableRow($0) }
            }
        }
        .onChange(of: selection, initial: true) { _, selected in
            if case .shuttleTransition = selected { transitionsExpanded = true }
        }
    }

    private func row(_ control: ShuttleControl) -> Row {
        let active = switch control {
        case .button(let number): activity.buttons.contains(number)
        case .jog(let direction): activity.jogDirection == direction
        case .shuttle(let position):
            activity.shuttlePosition == position && (position != 0 || activity.shuttleMovement != nil)
        case .shuttleTransition: activity.shuttleTransitions.contains(control)
        }
        return Row(id: control, action: bindings[control], isActive: active)
    }

    private struct Row: Identifiable {
        let id: ShuttleControl
        let action: BindingAction
        let isActive: Bool

        var name: String {
            switch id {
            case .button: id.title
            case .jog(let direction): direction < 0 ? String(localized: "Counterclockwise") : String(localized: "Clockwise")
            case .shuttle(let position): ShuttleControl.positionLabel(position)
            case .shuttleTransition(let from, let to):
                String(localized: "\(ShuttleControl.detentLabel(from)) → \(ShuttleControl.detentLabel(to))",
                       comment: "Shuttle transition from the first position to the second.")
            }
        }
    }
}
