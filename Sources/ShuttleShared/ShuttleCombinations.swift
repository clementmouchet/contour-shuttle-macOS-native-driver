struct ShuttleCombination: Hashable, Codable, CodingKeyRepresentable {
    let buttons: Set<Int>
    let wheel: ShuttleControl?

    init(buttons: Set<Int>, wheel: ShuttleControl? = nil) {
        self.buttons = buttons
        self.wheel = wheel
    }

    func isValid(for model: ShuttleModel) -> Bool {
        guard buttons.allSatisfy((1...model.buttonCount).contains) else { return false }
        switch wheel {
        case nil: return buttons.count >= 2
        case .button: return false
        case .jog(let direction): return !buttons.isEmpty && (direction == -1 || direction == 1)
        case .shuttle(let position): return !buttons.isEmpty && (-7...7).contains(position)
        case .shuttleTransition(let from, let to):
            return !buttons.isEmpty && from != to && (-7...7).contains(from) && (-7...7).contains(to)
        }
    }

    var title: String {
        let parts = buttons.sorted().map { ShuttleControl.button($0).title }
        return (parts + [wheel?.title].compactMap { $0 }).joined(separator: " + ")
    }

    private var code: String {
        let buttonList = buttons.sorted().map(String.init).joined(separator: "+")
        return wheel.map { "\(buttonList)|\($0.key)" } ?? buttonList
    }

    private init?(code: String) {
        let parts = code.split(separator: "|", omittingEmptySubsequences: false)
        guard let first = parts.first, parts.count <= 2 else { return nil }
        let numbers = first.split(separator: "+", omittingEmptySubsequences: false)
        let buttons = numbers.compactMap { Int($0) }
        guard buttons.count == numbers.count else { return nil }
        let wheel: ShuttleControl?
        if parts.count == 2 {
            let wheelKey = String(parts[1])
            switch wheelKey {
            case "jog-left": wheel = .jog(-1)
            case "jog-right": wheel = .jog(1)
            default:
                if let transition = ShuttleControl(transitionKey: wheelKey) {
                    wheel = transition
                } else if wheelKey.hasPrefix("shuttle-"), let position = Int(wheelKey.dropFirst(8)) {
                    wheel = .shuttle(position)
                } else {
                    return nil
                }
            }
        } else {
            wheel = nil
        }
        self.init(buttons: Set(buttons), wheel: wheel)
        guard isValid(for: .proV2), self.code == code else { return nil }
    }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }

        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    var codingKey: any CodingKey { Key(stringValue: code) }

    init?(codingKey: some CodingKey) {
        self.init(code: codingKey.stringValue)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let combination = Self(code: try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid Shuttle button combination.")
        }
        self = combination
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(code)
    }
}

enum ProfileStartingPoint: String, CaseIterable, Codable, Sendable {
    case blank
    case allApplications = "all_applications"

    var title: String {
        switch self {
        case .blank: String(localized: "Blank Preset")
        case .allApplications: String(localized: "Inherit All Applications")
        }
    }

    func bindings(for model: ShuttleModel, in settings: MappingSettings) -> DeviceBindings {
        switch self {
        case .blank:
            var bindings = DeviceBindings()
            bindings.inheritsCombinations = false
            return bindings
        case .allApplications:
            return settings.profileSeedBindings(for: model)
        }
    }

    func combinations(for model: ShuttleModel, in settings: MappingSettings) -> [ShuttleCombination: BindingAction] {
        switch self {
        case .blank: [:]
        case .allApplications: settings.combinationActions(for: model, profileID: nil)
        }
    }
}

extension MappingSettings {
    func localCombinationActions(for model: ShuttleModel, profileID: String?) -> [ShuttleCombination: BindingAction] {
        if let profileID {
            return profile(withID: profileID)?.devices[model.rawValue]?.combinations ?? [:]
        }
        return defaults[model.rawValue]?.combinations ?? [:]
    }

    func inheritsCombinations(for model: ShuttleModel, profileID: String?) -> Bool {
        guard let profile = profile(withID: profileID) else { return false }
        return profile.devices[model.rawValue]?.inheritsCombinations != false
    }

    func combinationActions(for model: ShuttleModel, profileID: String?) -> [ShuttleCombination: BindingAction] {
        let fallback = localCombinationActions(for: model, profileID: nil)
        guard let profile = profile(withID: profileID), let bindings = profile.devices[model.rawValue] else { return fallback }
        let local = bindings.combinations ?? [:]
        guard bindings.inheritsCombinations != false else { return local }
        return fallback.merging(local) { _, action in action }
    }

    func activeCombinationActions(for model: ShuttleModel, profileID: String?) -> [ShuttleCombination: BindingAction] {
        combinationActions(for: model, profileID: profileID).filter { combination, action in
            guard combination.isValid(for: model), action.isAssigned else { return false }
            switch action.kind {
            case .macro:
                return macros?.contains { $0.id == action.macroID } == true
            case .switchProfile:
                guard let target = action.profileTarget, !target.isEmpty else { return true }
                return profiles.contains { $0.id == target }
            default: return true
            }
        }
    }

    mutating func setCombinationAction(
        _ action: BindingAction?, for combination: ShuttleCombination, model: ShuttleModel, profileID: String?
    ) {
        guard combination.isValid(for: model) else { return }
        let modelID = model.rawValue
        if let profileID {
            guard let index = profiles.firstIndex(where: { $0.id.caseInsensitiveCompare(profileID) == .orderedSame }) else { return }
            var bindings = profiles[index].devices[modelID] ?? profileSeedBindings(for: model)
            var actions = bindings.combinations ?? [:]
            guard actions[combination] != action else { return }
            actions[combination] = action
            bindings.combinations = actions
            profiles[index].devices[modelID] = bindings
        } else {
            var bindings = defaults[modelID] ?? .editingDefaults
            var actions = bindings.combinations ?? [:]
            let action = action?.kind == ActionKind.none ? nil : action
            guard actions[combination] != action else { return }
            actions[combination] = action
            bindings.combinations = actions
            defaults[modelID] = bindings
        }
    }

    func profileSeedBindings(for model: ShuttleModel) -> DeviceBindings {
        var bindings = bindings(for: model, profileID: nil)
        bindings.combinations = nil
        bindings.inheritsCombinations = nil
        return bindings
    }

    func combinationSnapshot(for model: ShuttleModel, profileID: String?) -> [ShuttleCombination: BindingAction]? {
        let local = profile(withID: profileID)?.devices[model.rawValue]
        guard defaults[model.rawValue]?.combinations != nil || local?.combinations != nil
                || local?.inheritsCombinations == false else { return nil }
        return combinationActions(for: model, profileID: profileID)
    }
}
