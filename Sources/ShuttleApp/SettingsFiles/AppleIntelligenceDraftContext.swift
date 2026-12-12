import Foundation

enum WheelButtonPosition: Int, CaseIterable {
    case left, aboveLeft, aboveCenter, aboveRight, right

    var controlKey: String {
        switch self {
        case .left: "button-left-of-wheel"
        case .aboveLeft: "button-above-wheel-left"
        case .aboveCenter: "button-above-wheel-center"
        case .aboveRight: "button-above-wheel-right"
        case .right: "button-right-of-wheel"
        }
    }

    func number(on model: ShuttleModel) -> Int {
        let buttons: [Int] = switch model {
        case .express: [1, 2, 3, 4, 5]
        case .proV2: [14, 6, 7, 8, 15]
        case .proV1: [5, 6, 7, 8, 9]
        }
        return buttons[rawValue]
    }
}

enum DraftControlPlacement {
    static func placedButton(_ button: Int, from reference: ShuttleModel?, on model: ShuttleModel) throws -> Int {
        let numbering = reference ?? model
        guard (1...numbering.buttonCount).contains(button) else {
            throw DraftModelError.unavailableButton(button, numbering)
        }
        guard numbering != model else { return button }
        guard let position = WheelButtonPosition.allCases.first(where: { $0.number(on: numbering) == button }) else {
            throw DraftModelError.unsharedButton(button, numbering, model)
        }
        return position.number(on: model)
    }

    static func remappedTrigger(_ key: String, from reference: ShuttleModel?, on model: ShuttleModel) throws -> String {
        if let position = WheelButtonPosition.allCases.first(where: { $0.controlKey == key }) {
            return ShuttleControl.button(position.number(on: model)).key
        }
        if key.hasPrefix("button-"), let button = Int(key.dropFirst("button-".count)) {
            return ShuttleControl.button(try placedButton(button, from: reference, on: model)).key
        }
        guard let reference, reference != model,
              let combination = ShuttleCombination(codingKey: DraftControlKey(stringValue: key)) else { return key }
        let buttons = try combination.buttons.map { try placedButton($0, from: reference, on: model) }
        return ShuttleCombination(buttons: Set(buttons), wheel: combination.wheel).codingKey.stringValue
    }
}

struct DraftControlKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
}

enum DraftMappingContext {
    static func mappingDescriptions(
        for model: ShuttleModel, bindings: DeviceBindings, combinations: [ShuttleCombination: BindingAction],
        current: MappingSettings, latestRequest: String, changedTriggers: [String], focusedTrigger: String?,
        characterBudget: Int, menu: [AppShortcutMatch] = []
    ) -> [String] {
        let controls = ShuttleControl.standard(for: model) + bindings.assignedTransitions
        let standalone = controls.map { (key: $0.key, title: $0.title, action: bindings[$0]) }
        let combined = combinations.filter { $0.key.isValid(for: model) }.map {
            (key: $0.key.codingKey.stringValue, title: $0.key.title, action: $0.value)
        }.sorted { $0.key < $1.key }
        let mappings = standalone + combined
        let priorityKeys = Set(changedTriggers + [focusedTrigger].compactMap { $0 })
        let priority = mappings.filter {
            priorityKeys.contains($0.key) || latestRequest.localizedStandardContains($0.key)
                || latestRequest.localizedStandardContains($0.title)
                || $0.action.note.map { !$0.isEmpty && latestRequest.localizedStandardContains($0) } == true
        }
        let seen = Set(priority.map(\.key))
        let ordered = priority + mappings.filter { $0.action.isAssigned && !seen.contains($0.key) }
        var descriptions: [String] = []
        // Leave room for the user's conversation and constrained generation on the on-device model.
        var remainingCharacters = characterBudget
        for mapping in ordered {
            let action = mapping.action
            var details: String
            switch action.kind {
            case .scroll:
                details = (action.usesSmoothShuttleScroll ? "smooth scroll " : "scroll ") + action.scrollDirection.rawValue
            case .typeText:
                details = "type " + (action.text ?? "")
            case .macro:
                details = "macro " + (current.macros?.first { $0.id == action.macroID }?.name ?? action.macroID ?? "")
            case .switchProfile:
                let target = action.profileTarget.map {
                    $0.isEmpty ? "automatic" : current.profile(withID: $0)?.name ?? $0
                } ?? ((action.profileSwitchDirection ?? 1) < 0 ? "previous" : "next")
                details = "switch profile " + target
            default:
                details = action.summary
            }
            details = String(details.prefix(75))
            if let note = action.note, !note.isEmpty { details += " (" + String(note.prefix(45)) + ")" }
            if let shortcut = action.shortcut {
                let titles = Set(menu.lazy.filter {
                    $0.shortcut.keyCode == shortcut.keyCode && $0.shortcut.modifiers == shortcut.modifiers
                }.map(\.command))
                if let title = titles.sorted().first, titles.count == 1, title != action.note {
                    details += " [app menu: " + String(title.prefix(45)) + "]"
                }
            }
            let row = "\(mapping.key): \(details)"
            guard row.count + 4 <= remainingCharacters else { break }
            descriptions.append(row)
            remainingCharacters -= row.count + 4
        }
        return descriptions
    }

    static func conversationHistory(_ messages: ArraySlice<AppleIntelligenceDraftMessage>, characterLimit: Int) -> String {
        String(messages.suffix(6).map { "\($0.role.rawValue): \($0.text)" }
            .joined(separator: "\n").suffix(characterLimit))
    }

    static func describeDraft(_ devices: [AppleIntelligenceDraftModel.DeviceContext]) -> String {
        let changes = devices.compactMap { device -> String? in
            let preview = DiagramPreview(model: device.model, bindings: device.bindings, combinations: device.combinations)
            let entries = preview.buttons + preview.wheel + preview.combinations
            let entriesByKey = Dictionary(uniqueKeysWithValues: entries.map { (AppleIntelligenceDraftReview.triggerKey($0.id), $0) })
            let rows = device.changedTriggers.map { trigger in
                if let entry = entriesByKey[trigger] {
                    let note = entry.note.flatMap { $0 == entry.assignment ? nil : $0 }
                    return ([entry.title, note, entry.assignment].compactMap { $0 }).joined(separator: " · ")
                }
                let title = ShuttleControl(transitionKey: trigger)?.title
                    ?? ShuttleCombination(codingKey: DraftControlKey(stringValue: trigger))?.title ?? trigger
                return "\(title) · \(String(localized: "Unassigned"))"
            }
            return rows.isEmpty ? nil : ([device.model.name] + rows).joined(separator: "\n")
        }
        return changes.isEmpty ? String(localized: "There are no changes staged in Preview yet.")
            : changes.joined(separator: "\n\n")
    }
}
