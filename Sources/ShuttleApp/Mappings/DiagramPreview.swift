import Foundation

struct DiagramPreview {
    struct Entry: Identifiable {
        enum ID: Hashable {
            case control(ShuttleControl)
            case combination(ShuttleCombination)
        }

        let id: ID
        let action: BindingAction

        var title: String {
            switch id {
            case .control(let control): control.title
            case .combination(let combination): combination.title
            }
        }

        var note: String? {
            guard let note = action.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else {
                return nil
            }
            return note
        }

        var assignment: String { action.isAssigned ? action.summary : String(localized: "Unassigned") }
        var caption: String { note ?? assignment }
        var details: String { [note, assignment].compactMap { $0 }.joined(separator: "\n") }

        fileprivate var control: ShuttleControl? {
            switch id {
            case .control(let control): control
            case .combination(let combination): combination.wheel
            }
        }

        func isLive(in activities: [DeviceActivity]) -> Bool {
            activities.contains(where: isLive(in:))
        }

        fileprivate func isLive(in activity: DeviceActivity) -> Bool {
            if case .combination(let combination) = id, activity.buttons != combination.buttons {
                return false
            }
            guard let control else { return true }
            return Self.isLive(control, in: activity)
        }

        private static func isLive(_ control: ShuttleControl, in activity: DeviceActivity) -> Bool {
            switch control {
            case .button(let number): activity.buttons.contains(number)
            case .jog(let direction): activity.jogDirection == direction
            case .shuttle(let position):
                activity.shuttlePosition == position && (position != 0 || activity.shuttleMovement?.to == 0)
            case .shuttleTransition: activity.shuttleTransitions.contains(control)
            }
        }
    }

    let buttons: [Entry]
    let wheel: [Entry]
    let combinations: [Entry]

    func liveScrollOrders(
        activities: [DeviceActivity], activeCombinations: Set<ShuttleCombination>
    ) -> (wheel: [Entry.ID], combinations: [Entry.ID]) {
        let wheelRows = Self.liveScrollOrder(in: wheel, activities: activities) { entry, activity in
            entry.isLive(in: activity) &&
                !activeCombinations.contains(ShuttleCombination(buttons: activity.buttons, wheel: entry.control))
        }
        let combinationRows = Self.liveScrollOrder(in: combinations, activities: activities) { entry, activity in
            guard case .combination(let combination) = entry.id else { return false }
            return activeCombinations.contains(combination) && entry.isLive(in: activity)
        }
        return (wheelRows, combinationRows)
    }

    private static func liveScrollOrder(
        in entries: [Entry], activities: [DeviceActivity], matches: (Entry, DeviceActivity) -> Bool
    ) -> [Entry.ID] {
        let live = entries.filter { entry in activities.contains { matches(entry, $0) } }
        // A driver snapshot can retain earlier crossings for highlighting. Use the latest movement for scrolling.
        let transitions = activities.flatMap { activity -> [Entry.ID] in
            guard let movement = activity.shuttleMovement else { return [] }
            let controls = [movement.control] + movement.crossedControls.reversed()
            return controls.compactMap { control in
                live.first { $0.control == control && matches($0, activity) }?.id
            }
        }
        let wheel = live.filter { entry in
            switch entry.control {
            case .jog, .shuttle: true
            default: false
            }
        }
        var included: Set<Entry.ID> = []
        return (transitions + wheel.map(\.id) + live.map(\.id)).filter { included.insert($0).inserted }
    }

    static func liveScrollTarget(previous: [Entry.ID], current: [Entry.ID], selected: Entry.ID? = nil) -> Entry.ID? {
        let alreadyLive = Set(previous)
        return current.first { !alreadyLive.contains($0) } ?? current.first { $0 == selected } ?? current.first
    }

    static func liveSelection(previous: [Entry.ID], current: [Entry.ID], selected: Entry.ID?) -> Entry.ID? {
        if previous.isEmpty && current.isEmpty { return selected }
        return liveScrollTarget(previous: previous, current: current, selected: selected)
    }

    init(model: ShuttleModel, bindings: DeviceBindings, combinations: [ShuttleCombination: BindingAction]) {
        func entry(_ control: ShuttleControl) -> Entry {
            Entry(id: .control(control), action: bindings[control])
        }

        let controls = ShuttleControl.standard(for: model)
        buttons = controls.prefix(model.buttonCount).map(entry)
        var wheel = controls.dropFirst(model.buttonCount).map(entry)
        for from in -7...7 {
            for to in -7...7 where to != from {
                let transition = entry(.shuttleTransition(from: from, to: to))
                if transition.action.kind != .none || transition.note != nil {
                    wheel.append(transition)
                }
            }
        }
        self.wheel = wheel
        self.combinations = combinations
            .filter { $0.key.isValid(for: model) }
            .map { Entry(id: .combination($0.key), action: $0.value) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}
