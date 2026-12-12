import AppKit

struct AppleIntelligenceDraftRevision {
    let id = UUID()
    let imported: LegacyImport
    let review: AppleIntelligenceDraftReview
    let shortcutSources: [ShuttleModel: [String: AppShortcutMatch]]

    init(models: [ShuttleModel], current: MappingSettings, imported: LegacyImport,
         previous: AppleIntelligenceDraftRevision?, shortcutSources: [ShuttleModel: [String: AppShortcutMatch]],
         startingPoint: ProfileStartingPoint? = nil) {
        var combined = imported
        if let previous {
            combined.settings = SettingsMerge(current: previous.imported.settings, incoming: imported.settings).settings
        }
        let models = models + (previous?.review.models ?? [])
        let startingPoint = previous?.review.startingPoint ?? startingPoint
        var review = AppleIntelligenceDraftReview(models: models, current: current, incoming: combined.settings,
                                                  shortcutSources: shortcutSources, startingPoint: startingPoint)
        let changedModels = Set(review.rows.map(\.model))
        if !review.createsProfile && changedModels.count != review.models.count {
            // Keep the payload scoped to changes still under review after a follow-up edit.
            let modelIDs = Set(changedModels.map(\.rawValue))
            combined.settings.defaults = combined.settings.defaults.filter { modelIDs.contains($0.key) }
            if !combined.settings.profiles.isEmpty {
                combined.settings.profiles[0].devices = combined.settings.profiles[0].devices.filter { modelIDs.contains($0.key) }
            }
            review = AppleIntelligenceDraftReview(models: models, current: current, incoming: combined.settings,
                                                  shortcutSources: shortcutSources, startingPoint: startingPoint)
        }
        self.imported = combined
        self.review = review
        self.shortcutSources = shortcutSources.filter { changedModels.contains($0.key) }
    }
}

struct AppleIntelligenceDraftReview {
    struct Row: Identifiable {
        let id: DiagramPreview.Entry.ID
        let model: ShuttleModel
        let title: String
        let before: String
        let after: String
        let note: String?
        let shortcutSource: AppShortcutMatch?
    }

    struct Baseline: Equatable {
        let name: String?
        let bundleID: String?
        let hasLocalBindings: Bool
        let bindings: DeviceBindings
        let combinations: [ShuttleCombination: BindingAction]

        init(settings: MappingSettings, model: ShuttleModel, profileID: String?, startingPoint: ProfileStartingPoint? = nil) {
            let profile = settings.profile(withID: profileID)
            name = profile?.name
            bundleID = profile?.bundleID
            let local = profileID == nil && startingPoint == nil ? settings.defaults[model.rawValue] : profile?.devices[model.rawValue]
            hasLocalBindings = local != nil
            bindings = startingPoint?.bindings(for: model, in: settings) ?? settings.bindings(for: model, profileID: profileID)
            combinations = startingPoint?.combinations(for: model, in: settings) ?? settings.combinationActions(for: model, profileID: profileID)
        }
    }

    let models: [ShuttleModel]
    let profileName: String
    let createsProfile: Bool
    let startingPoint: ProfileStartingPoint?
    let rows: [Row]

    private let profileID: String?
    private let baselines: [(ShuttleModel, Baseline)]

    init(model: ShuttleModel, current: MappingSettings, incoming: MappingSettings,
         shortcutSources: [String: AppShortcutMatch] = [:], startingPoint: ProfileStartingPoint? = nil) {
        self.init(models: [model], current: current, incoming: incoming, shortcutSources: [model: shortcutSources],
                  startingPoint: startingPoint)
    }

    init(models: [ShuttleModel], current: MappingSettings, incoming: MappingSettings,
         shortcutSources: [ShuttleModel: [String: AppShortcutMatch]] = [:], startingPoint: ProfileStartingPoint? = nil) {
        let profile = incoming.profiles.first
        let profileID = profile?.id
        let deviceMaps = profile?.devices ?? incoming.defaults
        let reviewModels = ShuttleModel.allCases.filter { models.contains($0) && deviceMaps[$0.rawValue] != nil }
        let createsProfile = profile != nil && current.profile(withID: profileID) == nil
        let startingPoint = createsProfile ? startingPoint : nil
        // A new profile also imports the seed's maps for models outside the draft's edit scope.
        let baselineModels = createsProfile ? ShuttleModel.allCases.filter { deviceMaps[$0.rawValue] != nil } : reviewModels
        let baselines = baselineModels.map { model in
            (model, Baseline(settings: current, model: model, profileID: profileID, startingPoint: startingPoint))
        }
        let merged = SettingsMerge(current: current, incoming: incoming).settings
        self.models = reviewModels
        self.profileID = profileID
        profileName = merged.profile(withID: profileID)?.name ?? MappingSettings.defaultProfileDisplayName
        self.createsProfile = createsProfile
        self.startingPoint = startingPoint
        self.baselines = baselines
        rows = baselines.flatMap { model, before -> [Row] in
            guard reviewModels.contains(model) else { return [] }
            let after = Baseline(settings: merged, model: model, profileID: profileID)
            return Self.makeRows(model: model, before: before, after: after, current: current, merged: merged,
                                 shortcutSources: shortcutSources[model] ?? [:])
        }
    }

    func rows(for model: ShuttleModel) -> [Row] {
        rows.filter { $0.model == model }
    }

    static func makeRows(
        model: ShuttleModel, before: Baseline, after: Baseline, current: MappingSettings, merged: MappingSettings,
        shortcutSources: [String: AppShortcutMatch]
    ) -> [Row] {
        let previous = DiagramPreview(model: model, bindings: before.bindings, combinations: before.combinations)
        let proposed = DiagramPreview(model: model, bindings: after.bindings, combinations: after.combinations)
        let beforeEntries = previous.buttons + previous.wheel + previous.combinations
        let afterEntries = proposed.buttons + proposed.wheel + proposed.combinations
        let beforeByID = Dictionary(uniqueKeysWithValues: beforeEntries.map { ($0.id, $0) })
        let afterByID = Dictionary(uniqueKeysWithValues: afterEntries.map { ($0.id, $0) })
        return (afterEntries + beforeEntries.filter { afterByID[$0.id] == nil }).compactMap { entry in
            let old = beforeByID[entry.id]?.action ?? BindingAction()
            let new = afterByID[entry.id]?.action ?? BindingAction()
            guard old != new, old.isAssigned || new.isAssigned || old.note != new.note else { return nil }
            let shortcutSource = shortcutSources[Self.triggerKey(entry.id)].flatMap { match in
                new.kind == .shortcut && new.shortcut == match.shortcut ? match : nil
            }
            return Row(id: entry.id, model: model, title: entry.title,
                       before: Self.describe(old, on: entry.id, settings: current),
                       after: Self.describe(new, on: entry.id, settings: merged),
                       note: afterByID[entry.id]?.note, shortcutSource: shortcutSource)
        }
    }

    static func triggerKey(_ id: DiagramPreview.Entry.ID) -> String {
        switch id {
        case .control(let control): control.key
        case .combination(let combination): combination.codingKey.stringValue
        }
    }

    func matches(_ settings: MappingSettings) -> Bool {
        baselines.allSatisfy { model, baseline in
            Baseline(settings: settings, model: model, profileID: profileID, startingPoint: startingPoint) == baseline
        }
    }

    private static func describe(_ action: BindingAction, on id: DiagramPreview.Entry.ID, settings: MappingSettings) -> String {
        guard action.isAssigned else { return String(localized: "Unassigned") }
        let control: ShuttleControl? = switch id {
        case .control(let control): control
        case .combination(let combination): combination.wheel
        }
        let summary: String
        switch action.kind {
        case .typeText:
            let text = action.text ?? ""
            summary = String(localized: "Type “\(text)”")
        case .openApplication:
            summary = action.applicationPath ?? action.summary
        case .macro:
            let name = settings.macros?.first { $0.id == action.macroID }?.name ?? action.macroID ?? ""
            summary = String(localized: "Run “\(name)”")
        case .switchProfile:
            if let target = action.profileTarget {
                summary = target.isEmpty ? String(localized: "Automatic") : settings.profile(withID: target)?.name ?? target
            } else {
                summary = (action.profileSwitchDirection ?? 1) < 0
                    ? String(localized: "Previous Profile") : String(localized: "Next Profile")
            }
        default:
            summary = action.summary
        }

        let modifiers = ModifierKey.allCases.compactMap {
            ((action.modifierFlags ?? 0) & $0.flag.rawValue) == 0 ? nil : $0.title
        }
        var details = [summary] + modifiers
        if let control {
            if action.shuttleScrollSpeed(for: control) != nil {
                details.append(String(localized: "Smooth Scroll"))
            } else {
                if action.kind == .scroll {
                    details.append(String(localized: "\(action.scrollLines) lines"))
                }
                if action.holdsShortcut && control.supportsHold {
                    details.append(String(localized: "Hold Key Down"))
                } else if let interval = action.repeatInterval(for: control) {
                    details.append(String(localized: "Repeat every \(interval) ms"))
                }
            }
        } else if action.kind == .scroll {
            details.append(String(localized: "\(action.scrollLines) lines"))
        }
        return details.joined(separator: " · ")
    }
}
