import Carbon.HIToolbox
import CoreGraphics
import Foundation

struct AppleIntelligenceDraftMessage: Codable, Equatable, Sendable {
    enum Role: String, Codable, Sendable {
        case user, assistant
    }

    let role: Role
    let text: String
    var shortcuts: [AppShortcutMatch]? = nil
}

struct ShuttlePhysicalBindingTransfer: Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case copy, move, swap }

    let kind: Kind
    let model: ShuttleModel
    let profileID: String?
    let source: ShuttleControl
    let destination: ShuttleControl
    var restoresSource = false
    var copiesShortcutOnly = false

    static func supportedControls(on model: ShuttleModel) -> Set<ShuttleControl> {
        Set((1...model.buttonCount).map(ShuttleControl.button) + [.jog(-1), .jog(1)])
    }
}

struct AppleIntelligenceDraftPlan: Decodable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey { case edits, clarification, shortcutAnswer }

    struct Edit: Decodable, Equatable, Sendable {
        var trigger: String
        var action: String
        var value: String? = nil
        var repeats: Bool? = nil
        var matchedShortcut: AppShortcutMatch? = nil
        var model: ShuttleModel? = nil
        var note: String? = nil
        var preservesRepeat: Bool? = nil
    }

    var edits: [Edit]
    var clarification: String? = nil
    var shortcutAnswer: [AppShortcutMatch] = []
    var physicalTransfers: [ShuttlePhysicalBindingTransfer]? = nil
    var usesRequestedNotesOnly = false

    var hasChanges: Bool { !edits.isEmpty || physicalTransfers?.isEmpty == false }

    var clarificationQuestion: String? {
        guard let question = clarification?.trimmingCharacters(in: .whitespacesAndNewlines), !question.isEmpty else {
            return nil
        }
        return question
    }
}

enum AppleIntelligenceDraftTarget: Equatable, Sendable {
    case existing(profileID: String?)
    case newProfile(name: String, bundleID: String?, startingPoint: ProfileStartingPoint)
}

struct AppleIntelligenceShortcutIntent: Decodable {
    enum Kind: String, CaseIterable, Decodable {
        case assignment = "bindNumberedButton"
        case lookup = "findShortcut"
        case overview = "showShortcuts"
        case wheelLayout = "fillWheelButtons"
        case reviseBindings = "reviseExistingBindings"
        case explain = "explainCurrentDraft"
        case draft = "generalDraft"
    }

    let requestedResult: Kind
    let buttonNumber: Int?
    let targetDevice: String?
    let appCommand: String?
    let alternateMenuTitle: String?
    let option: Int?
    let topic: String?
    let referenceDevice: ShuttleModel?
    let literalButtonNumber: Bool?
    let triggerMotion: String?
    let note: String?

    static let unclassifiedRevision = Self(requestedResult: .reviseBindings, buttonNumber: nil, targetDevice: nil,
                                           appCommand: nil, alternateMenuTitle: nil, option: nil, topic: nil,
                                           referenceDevice: nil, literalButtonNumber: nil, triggerMotion: nil, note: nil)

    var commands: [String] {
        [appCommand, alternateMenuTitle].compactMap { $0 }.filter { name in
            !Kind.allCases.contains { $0.rawValue == name }
        }
    }

    func targets(in selected: [ShuttleModel]) -> [ShuttleModel]? {
        if targetDevice == "all" || (targetDevice == nil && requestedResult != .assignment) { return selected }
        guard let targetDevice, let model = ShuttleModel(rawValue: targetDevice), selected.contains(model) else { return nil }
        return [model]
    }
}

enum AppleIntelligenceDraft {
    static func makeImport(
        plan: AppleIntelligenceDraftPlan, model: ShuttleModel, target: AppleIntelligenceDraftTarget,
        current: MappingSettings
    ) throws -> LegacyImport {
        try makeAttributedImport(plan: plan, model: model, target: target, current: current, sources: [:]).imported
    }

    static func makeAttributedImport(
        plan: AppleIntelligenceDraftPlan, model: ShuttleModel, target: AppleIntelligenceDraftTarget,
        current: MappingSettings, sources: [String: AppShortcutMatch]
    ) throws -> (imported: LegacyImport, sources: [String: AppShortcutMatch]) {
        let result = try makeAttributedImport(plan: plan, models: [model], target: target,
                                              current: current, sources: [model: sources])
        return (result.imported, result.sources[model] ?? [:])
    }

    static func makeAttributedImport(
        plan: AppleIntelligenceDraftPlan, models: [ShuttleModel], target: AppleIntelligenceDraftTarget,
        current: MappingSettings, sources: [ShuttleModel: [String: AppShortcutMatch]],
        restoringFrom baseline: MappingSettings? = nil, readingPhysicalTransfersFrom snapshot: MappingSettings? = nil
    ) throws -> (imported: LegacyImport, sources: [ShuttleModel: [String: AppShortcutMatch]]) {
        if let clarification = plan.clarificationQuestion {
            throw DraftError.clarification(clarification)
        }

        let selectedModels = Set(models)
        let defaultModel = selectedModels.count == 1 ? selectedModels.first : nil
        var editsByModel: [ShuttleModel: [AppleIntelligenceDraftPlan.Edit]] = [:]
        for edit in plan.edits {
            guard let model = edit.model ?? defaultModel else { throw DraftError.missingModel }
            guard selectedModels.contains(model) else { throw DraftError.unselectedModel(model) }
            editsByModel[model, default: []].append(edit)
        }
        let transfersByModel = Dictionary(grouping: plan.physicalTransfers ?? [], by: \.model)
        for model in ShuttleModel.allCases where transfersByModel[model] != nil && !selectedModels.contains(model) {
            throw DraftError.unselectedModel(model)
        }

        var profile: AppProfile?
        let startingPoint: ProfileStartingPoint?
        switch target {
        case .existing(let profileID):
            startingPoint = nil
            if let profileID {
                guard let existing = current.profile(withID: profileID) else { throw DraftError.missingProfile }
                // Keep the same identity and target while letting the import preserve selection preferences.
                profile = AppProfile(id: existing.id, name: existing.name, devices: [:],
                                     targetBundleID: existing.targetBundleID)
            }
        case .newProfile(let name, let bundleID, let requestedStartingPoint):
            startingPoint = requestedStartingPoint
            let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw DraftError.missingName }
            let bundleID = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let usesBundleID = !bundleID.isEmpty && current.profiles(for: bundleID).isEmpty
                && current.profile(withID: bundleID) == nil
            profile = AppProfile(id: usesBundleID ? bundleID : UUID().uuidString,
                                 name: current.uniqueProfileName(name), devices: [:],
                                 targetBundleID: usesBundleID ? nil : bundleID)
        }

        let savedProfile = profile.flatMap { current.profile(withID: $0.id) }
        var deviceMaps: [ShuttleModel.RawValue: DeviceBindings] = [:]
        var updatedSources = sources
        for model in ShuttleModel.allCases {
            let edits = editsByModel[model] ?? []
            let transfers = transfersByModel[model] ?? []
            guard !edits.isEmpty || !transfers.isEmpty else { continue }
            let bindings = if let startingPoint {
                startingPoint.bindings(for: model, in: current)
            } else if let savedProfile {
                savedProfile.devices[model.rawValue] ?? current.profileSeedBindings(for: model)
            } else {
                current.bindings(for: model, profileID: nil)
            }
            let physicalWrites = try transferWrites(transfers, model: model, target: target, current: snapshot ?? current,
                                                    restoringFrom: baseline)
            let updated = try editBindings(edits, model: model, before: bindings, editsProfile: profile != nil,
                                           current: current, sources: sources[model] ?? [:], physicalWrites: physicalWrites,
                                           usesRequestedNotesOnly: plan.usesRequestedNotesOnly)
            if updated.bindings != bindings {
                deviceMaps[model.rawValue] = updated.bindings
                updatedSources[model] = updated.sources.isEmpty ? nil : updated.sources
            }
        }
        guard !deviceMaps.isEmpty else { throw DraftError.noChanges }
        if let startingPoint {
            for model in ShuttleModel.allCases where deviceMaps[model.rawValue] == nil {
                deviceMaps[model.rawValue] = startingPoint.bindings(for: model, in: current)
            }
        }

        let incoming: MappingSettings
        if var profile {
            profile.devices = deviceMaps
            incoming = MappingSettings(profiles: [profile])
        } else {
            incoming = MappingSettings(defaults: deviceMaps)
        }
        let encoded = try SettingsFormat.native.encode(incoming)
        return (try SettingsFormat.native.decode(encoded.data), updatedSources)
    }

    static func validatePhysicalTransfers(
        _ transfers: [ShuttlePhysicalBindingTransfer], target: AppleIntelligenceDraftTarget,
        current: MappingSettings, restoringFrom baseline: MappingSettings? = nil
    ) throws {
        for (model, edits) in Dictionary(grouping: transfers, by: \.model) {
            _ = try transferWrites(edits, model: model, target: target, current: current, restoringFrom: baseline)
        }
    }

    private struct PhysicalBindingWrite {
        let control: ShuttleControl
        let action: BindingAction?
        let source: ShuttleControl?
    }

    private static func transferWrites(
        _ transfers: [ShuttlePhysicalBindingTransfer], model: ShuttleModel, target: AppleIntelligenceDraftTarget,
        current: MappingSettings, restoringFrom baseline: MappingSettings?
    ) throws -> [PhysicalBindingWrite] {
        guard !transfers.isEmpty else { return [] }
        let profileID: String?
        let before: DeviceBindings
        let original: DeviceBindings?
        switch target {
        case .existing(let id):
            profileID = id
            if let id, current.profile(withID: id) == nil { throw DraftError.missingProfile }
            before = current.bindings(for: model, profileID: id)
            original = baseline?.bindings(for: model, profileID: id)
        case .newProfile(_, _, let startingPoint):
            profileID = nil
            before = startingPoint.bindings(for: model, in: current)
            original = nil
        }

        var written: Set<ShuttleControl> = []
        var writes: [PhysicalBindingWrite] = []
        func append(_ control: ShuttleControl, action: BindingAction?, source: ShuttleControl? = nil) throws {
            guard written.insert(control).inserted else { throw DraftError.duplicateTrigger(control.title) }
            writes.append(.init(control: control, action: action, source: source))
        }

        func copy(_ source: ShuttleControl, to destination: ShuttleControl) throws {
            let action = before[source]
            if action.kind != .none, !action.isAssigned { throw DraftError.unassignedTransfer(source.title) }
            let needsHold = action.kind == .modifier || action.holdsShortcut || action.repeatInterval(for: source) != nil
            guard !action.usesSmoothShuttleScroll, !needsHold || destination.supportsHold else {
                throw DraftError.incompatibleTransfer(destination.title)
            }
            try append(destination, action: before.storedActions[source.key], source: source)
        }

        let controls = ShuttlePhysicalBindingTransfer.supportedControls(on: model)
        for transfer in transfers {
            let source = transfer.source
            let destination = transfer.destination
            guard transfer.model == model, transfer.profileID == profileID, source != destination,
                  controls.contains(source), controls.contains(destination),
                  !transfer.restoresSource || transfer.kind == .move else { throw DraftError.invalidTransfer }
            guard before[source].isAssigned || (transfer.kind == .swap && before[destination].isAssigned) else {
                throw DraftError.unassignedTransfer(source.title)
            }
            if transfer.copiesShortcutOnly {
                guard transfer.kind == .copy, before[source].kind == .shortcut, let shortcut = before[source].shortcut else {
                    throw DraftError.invalidTransfer
                }
                let previous = before[destination]
                let action = BindingAction(kind: .shortcut, shortcut: shortcut, repeatsWhileHeld: previous.isAssigned && previous.repeatsWhileHeld,
                                           note: previous.note, repeatIntervalMilliseconds: previous.repeatIntervalMilliseconds)
                try append(destination, action: action, source: source)
                continue
            }
            try copy(source, to: destination)
            switch transfer.kind {
            case .copy:
                break
            case .move where transfer.restoresSource:
                guard let original, original.storedActions[source.key] != before.storedActions[source.key] else {
                    throw DraftError.noStagedBinding(source.title)
                }
                try append(source, action: original.storedActions[source.key])
            case .move:
                try append(source, action: nil)
            case .swap:
                try copy(destination, to: source)
            }
        }
        return writes
    }

    static func normalizeTransfers(
        _ edits: [AppleIntelligenceDraftPlan.Edit], model: ShuttleModel, bindings: DeviceBindings,
        combinations: [ShuttleCombination: BindingAction]
    ) -> [AppleIntelligenceDraftPlan.Edit] {
        var normalized = edits
        var redundant: Set<Int> = []
        for index in edits.indices where ["move", "copy"].contains(edits[index].action) {
            let move = edits[index]
            guard let source = move.value else { continue }
            let hasSwap = edits.contains {
                $0.action == "swap" && (($0.trigger == move.trigger && $0.value == source)
                    || ($0.trigger == source && $0.value == move.trigger))
            }
            if hasSwap {
                redundant.insert(index)
                continue
            }
            let replacements = edits.indices.filter {
                edits[$0].trigger == source && edits[$0].action == ActionKind.shortcut.rawValue
            }
            guard replacements.count == 1, let replacementIndex = replacements.first,
                  let destinations = try? triggers(for: move.trigger, model: model), destinations.count == 1,
                  let destination = destinations.first else { continue }
            let replacement = edits[replacementIndex]
            let key = replacement.matchedShortcut?.shortcut ?? replacement.value.flatMap(shortcut(for:))
            let previous = effectiveAction(at: destination, in: bindings, inheritedCombinations: combinations)
            if let key, let previousKey = previous.shortcut, key.keyCode == previousKey.keyCode,
               key.modifiers == previousKey.modifiers, replacement.note == nil || replacement.note == previous.note {
                normalized[index].action = "swap"
                redundant.insert(replacementIndex)
            } else if move.action == "move" {
                // The replacement already writes the source. Read its old action without clearing it.
                normalized[index].action = "copy"
            }
        }
        return normalized.indices.filter { !redundant.contains($0) }.map { normalized[$0] }
    }

    static func repairExchanges(_ edits: [AppleIntelligenceDraftPlan.Edit]) -> [AppleIntelligenceDraftPlan.Edit] {
        let swapsByModel = Dictionary(grouping: edits.filter { $0.action == "swap" }, by: \.model)
        let controlsByModel = swapsByModel.mapValues { edits in
            Set(edits.flatMap { [$0.trigger, $0.value].compactMap { $0 } })
        }
        return edits.compactMap { original in
            guard original.action == "move", let source = original.value else { return original }
            let swappedControls = controlsByModel[original.model] ?? []
            let destinationAlreadySwapped = swappedControls.contains(original.trigger)
            let sourceAlreadySwapped = swappedControls.contains(source)
            if destinationAlreadySwapped && sourceAlreadySwapped { return nil }
            var exchange = original
            exchange.action = "swap"
            return exchange
        }
    }

    static func canRestoreLabel(in plan: AppleIntelligenceDraftPlan) -> Bool {
        // A single shortcut can be placed on one equivalent control per device.
        guard let first = plan.edits.first, first.action == ActionKind.shortcut.rawValue else { return false }
        return Set(plan.edits.map(\.model)).count == plan.edits.count && plan.edits.allSatisfy {
            $0.action == first.action && $0.value == first.value && $0.matchedShortcut == first.matchedShortcut
        }
    }

    static func restoreLabel(_ label: String, in plan: AppleIntelligenceDraftPlan) -> AppleIntelligenceDraftPlan {
        guard canRestoreLabel(in: plan) else { return plan }
        var labeled = plan
        for index in labeled.edits.indices { labeled.edits[index].note = label }
        return labeled
    }

    static func validateCandidate(
        _ edits: [AppleIntelligenceDraftPlan.Edit], model: ShuttleModel, bindings: DeviceBindings,
        combinations: [ShuttleCombination: BindingAction], current: MappingSettings
    ) throws {
        _ = try editBindings(edits, model: model, before: bindings, editsProfile: true, current: current, sources: [:],
                             effectiveCombinations: combinations)
    }

    private static func editBindings(
        _ edits: [AppleIntelligenceDraftPlan.Edit], model: ShuttleModel, before: DeviceBindings, editsProfile: Bool,
        current: MappingSettings, sources: [String: AppShortcutMatch],
        effectiveCombinations: [ShuttleCombination: BindingAction]? = nil,
        physicalWrites: [PhysicalBindingWrite] = [], usesRequestedNotesOnly: Bool = false
    ) throws -> (bindings: DeviceBindings, sources: [String: AppShortcutMatch]) {
        var bindings = before
        let inheritedCombinations = effectiveCombinations ?? (editsProfile && before.inheritsCombinations != false
            ? current.localCombinationActions(for: model, profileID: nil) : [:])
        var visited: Set<Trigger> = []
        var updatedSources = sources
        for edit in edits {
            let destinations = try triggers(for: edit.trigger, model: model)
            let changes: [(Trigger, BindingAction)]
            if usesRequestedNotesOnly, edit.action == "changeLabel" || edit.action == "changeModifiers" {
                guard destinations.count == 1, let trigger = destinations.first else { throw DraftError.invalidAction(edit.action) }
                var existing = effectiveAction(at: trigger, in: before, inheritedCombinations: inheritedCombinations)
                if edit.action == "changeLabel", let note = edit.note {
                    existing.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
                } else if edit.action == "changeModifiers", let shortcut = existing.shortcut, existing.kind == .shortcut {
                    let parts = edit.value?.split(separator: ":").compactMap { UInt64($0) } ?? []
                    let valid = CGEventFlags([.maskControl, .maskAlternate, .maskShift, .maskCommand]).rawValue
                    guard parts.count == 2, (parts[0] | parts[1]) & ~valid == 0,
                          shortcut.modifiers & parts[0] == parts[0], shortcut.modifiers & parts[1] == 0 else {
                        throw DraftError.invalidAction(edit.action)
                    }
                    let modifiers = shortcut.modifiers & ~parts[0] | parts[1]
                    existing.shortcut = Shortcut(keyCode: shortcut.keyCode, modifiers: modifiers, keyLabel: shortcut.keyLabel)
                    updatedSources[trigger.key] = nil
                } else {
                    throw DraftError.invalidAction(edit.action)
                }
                changes = [(trigger, existing)]
            } else if let operation = Transfer(rawValue: edit.action.trimmingCharacters(in: .whitespacesAndNewlines)) {
                let result = try transfer(operation, edit: edit, destinations: destinations, model: model,
                                          bindings: before, inheritedCombinations: inheritedCombinations)
                changes = result.changes
                let destination = changes[0].0.key
                let source = result.source.key
                updatedSources[destination] = sources[source]
                switch operation {
                case .copy: break
                case .move: updatedSources[source] = nil
                case .swap: updatedSources[source] = sources[destination]
                }
            } else {
                changes = try destinations.map { trigger in
                    var action = try binding(for: edit, trigger: trigger, current: current)
                    let previous = effectiveAction(at: trigger, in: before, inheritedCombinations: inheritedCombinations)
                    if edit.preservesRepeat == true, edit.repeats == nil, previous.isAssigned, previous.canRepeat,
                       action.canRepeat, trigger.control?.supportsHold == true {
                        action.repeatsWhileHeld = previous.repeatsWhileHeld
                        action.repeatIntervalMilliseconds = previous.repeatIntervalMilliseconds
                    }
                    if let note = edit.note {
                        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        action.note = trimmed.isEmpty ? nil : trimmed
                    } else {
                        action.note = previous.note
                        if !usesRequestedNotesOnly, action.note == nil {
                            action.note = edit.matchedShortcut?.displayCommand
                            if action.note == nil, action.isAssigned, !previous.isAssigned { action.note = action.summary }
                        }
                    }
                    return (trigger, action)
                }
                for trigger in destinations { updatedSources[trigger.key] = edit.action == ActionKind.shortcut.rawValue ? edit.matchedShortcut : nil }
            }
            for (trigger, action) in changes {
                guard visited.insert(trigger).inserted else { throw DraftError.duplicateTrigger(trigger.title) }
                write(action, at: trigger, to: &bindings, inheritedCombinations: inheritedCombinations,
                      keepsCombinationNotes: editsProfile)
            }
        }
        for write in physicalWrites {
            let control = write.control
            guard visited.insert(.control(control)).inserted else { throw DraftError.duplicateTrigger(control.title) }
            bindings.setStoredAction(write.action, forKey: control.key)
            updatedSources[control.key] = write.source.flatMap { sources[$0.key] }
        }
        return (bindings, updatedSources)
    }

    private enum Transfer: String {
        case copy, move, swap
    }

    private static func transfer(
        _ operation: Transfer, edit: AppleIntelligenceDraftPlan.Edit, destinations: [Trigger], model: ShuttleModel,
        bindings: DeviceBindings, inheritedCombinations: [ShuttleCombination: BindingAction]
    ) throws -> (changes: [(Trigger, BindingAction)], source: Trigger) {
        guard edit.repeats == nil, destinations.count == 1, let destination = destinations.first,
              let sourceKey = edit.value else { throw DraftError.invalidTransfer }
        let sources = try triggers(for: sourceKey, model: model)
        guard sources.count == 1, let source = sources.first, source != destination else { throw DraftError.invalidTransfer }

        let sourceAction = effectiveAction(at: source, in: bindings, inheritedCombinations: inheritedCombinations)
        let destinationAction = effectiveAction(at: destination, in: bindings, inheritedCombinations: inheritedCombinations)
        guard sourceAction.isAssigned || (operation == .swap && destinationAction.isAssigned) else {
            throw DraftError.unassignedTransfer(source.title)
        }
        let changes: [(Trigger, BindingAction)]
        switch operation {
        case .copy: changes = [(destination, sourceAction)]
        case .move: changes = [(destination, sourceAction), (source, BindingAction())]
        case .swap: changes = [(destination, sourceAction), (source, destinationAction)]
        }
        for (trigger, action) in changes where action.kind == .modifier && trigger.control?.supportsHold != true {
            throw DraftError.invalidValue(action.kind.title, trigger.title)
        }
        return (changes, source)
    }

    private static func localAction(at trigger: Trigger, in bindings: DeviceBindings) -> BindingAction? {
        switch trigger {
        case .control(let control): bindings[control]
        case .combination(let combination): bindings.combinations?[combination]
        }
    }

    private static func effectiveAction(
        at trigger: Trigger, in bindings: DeviceBindings, inheritedCombinations: [ShuttleCombination: BindingAction]
    ) -> BindingAction {
        if let action = localAction(at: trigger, in: bindings) { return action }
        if case .combination(let combination) = trigger, let inherited = inheritedCombinations[combination] {
            return inherited
        }
        return BindingAction()
    }

    private static func write(
        _ action: BindingAction, at trigger: Trigger, to bindings: inout DeviceBindings,
        inheritedCombinations: [ShuttleCombination: BindingAction], keepsCombinationNotes: Bool
    ) {
        switch trigger {
        case .control(let control):
            let existing = bindings[control]
            if action.kind != .none || existing.kind != .none || action.note != existing.note {
                bindings[control] = action
            }
        case .combination(let combination):
            var combinations = bindings.combinations ?? [:]
            if action.kind != .none {
                combinations[combination] = action
            } else if inheritedCombinations[combination]?.isAssigned == true || (keepsCombinationNotes && action.note != nil) {
                let existing = combinations[combination]
                if existing?.kind != ActionKind.none || existing?.note != action.note {
                    combinations[combination] = BindingAction(kind: .none, note: action.note)
                }
            } else {
                combinations.removeValue(forKey: combination)
            }
            // An empty map records an intentional removal during settings merge.
            if combinations != (bindings.combinations ?? [:]) { bindings.combinations = combinations }
        }
    }

    private enum Trigger: Hashable {
        case control(ShuttleControl)
        case combination(ShuttleCombination)

        var control: ShuttleControl? {
            switch self {
            case .control(let control): control
            case .combination(let combination): combination.wheel
            }
        }

        var title: String {
            switch self {
            case .control(let control): control.title
            case .combination(let combination): combination.title
            }
        }

        var key: String {
            switch self {
            case .control(let control): control.key
            case .combination(let combination): combination.codingKey.stringValue
            }
        }
    }

    private struct TriggerKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    private static func triggers(for text: String, model: ShuttleModel) throws -> [Trigger] {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        if parts.count == 1 || parts.count == 2, let wheel = parts.last {
            let controls: [ShuttleControl]
            switch wheel {
            case "shuttle-all": controls = (-7...7).filter { $0 != 0 }.map(ShuttleControl.shuttle)
            case "jog-all": controls = [.jog(-1), .jog(1)]
            default: controls = []
            }
            if !controls.isEmpty {
                if parts.count == 1 { return controls.map(Trigger.control) }
                return try controls.map { control in
                    try combination(for: "\(parts[0])|\(control.key)", model: model)
                }
            }
            if parts.count == 2 || key.contains("+") {
                return [try combination(for: key, model: model)]
            }
            if let control = ShuttleControl.standard(for: model).first(where: { $0.key == key }) {
                return [.control(control)]
            }
            if let control = ShuttleControl(transitionKey: key), control.key == key {
                return [.control(control)]
            }
        }
        throw DraftError.invalidTrigger(text, model.name)
    }

    private static func combination(for key: String, model: ShuttleModel) throws -> Trigger {
        guard let combination = ShuttleCombination(codingKey: TriggerKey(stringValue: key)),
              combination.isValid(for: model) else { throw DraftError.invalidTrigger(key, model.name) }
        return .combination(combination)
    }

    private static func binding(
        for edit: AppleIntelligenceDraftPlan.Edit, trigger: Trigger, current: MappingSettings
    ) throws -> BindingAction {
        let kind = edit.action.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = edit.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let actionKind = ActionKind(rawValue: kind) else { throw DraftError.invalidAction(kind) }
        let invalidValue = DraftError.invalidValue(actionKind.title, trigger.title)
        var action = BindingAction(kind: actionKind, repeatsWhileHeld: false)
        switch actionKind {
        case .none:
            guard value.isEmpty else { throw invalidValue }
        case .shortcut:
            guard let shortcut = edit.matchedShortcut?.shortcut ?? shortcut(for: value) else {
                throw DraftError.invalidShortcut(value)
            }
            action.shortcut = shortcut
        case .scroll:
            guard let direction = scrollDirection(for: value, control: trigger.control) else { throw invalidValue }
            if case .shuttle(let position) = trigger.control, position != 0, edit.repeats != false {
                action = .shuttleScroll(direction: direction)
            } else {
                action.scrollDirection = direction
                if case .jog = trigger.control { action.scrollLines = 1 }
            }
        case .openApplication:
            action.applicationPath = value
            guard let app = action.applicationURL, Bundle(url: app)?.bundleIdentifier != nil else { throw invalidValue }
        case .openWebsite:
            action.websiteAddress = value
            guard action.websiteURL != nil else { throw invalidValue }
        case .mouse:
            guard let mouse = MouseAction(rawValue: value) else { throw invalidValue }
            action.mouseAction = mouse
        case .system:
            guard let system = SystemAction(rawValue: value) else { throw invalidValue }
            action.systemAction = system
        case .typeText:
            guard let text = edit.value, !text.isEmpty else { throw invalidValue }
            action.text = text
        case .modifier:
            guard let flags = modifierFlags(for: value), !flags.isEmpty, trigger.control?.supportsHold == true else {
                throw invalidValue
            }
            action.modifierFlags = flags.rawValue
        case .switchProfile:
            if !value.isEmpty, current.profiles.contains(where: { $0.id == value }) {
                action.profileTarget = value
            } else {
                switch value.lowercased() {
                case "automatic": action.profileTarget = ""
                case "next": break
                case "previous": action.profileSwitchDirection = -1
                default: throw invalidValue
                }
            }
        case .macro:
            guard !value.isEmpty, current.macros?.contains(where: { $0.id == value }) == true else { throw invalidValue }
            action.macroID = value
        }
        if edit.repeats == true {
            guard action.canRepeat, let control = trigger.control, control.supportsHold else {
                throw DraftError.cannotRepeat(trigger.title)
            }
            action.repeatsWhileHeld = true
            if case .button = control { action.repeatIntervalMilliseconds = 250 }
        }
        return action
    }

    private static func scrollDirection(for value: String, control: ShuttleControl?) -> ScrollDirection? {
        let value = value.lowercased()
        if let direction = ScrollDirection(rawValue: value) { return direction }
        let direction: Int
        switch control {
        case .jog(let step), .shuttle(let step): direction = step.signum()
        case .shuttleTransition(let from, let to): direction = (to - from).signum()
        default: return nil
        }
        guard direction != 0 else { return nil }
        switch value {
        case "vertical": return direction < 0 ? .up : .down
        case "horizontal": return direction < 0 ? .left : .right
        default: return nil
        }
    }

    private static let modifierNames: [String: ModifierKey] = [
        "alt": .option, "option": .option, "⌥": .option,
        "cmd": .command, "command": .command, "⌘": .command,
        "ctrl": .control, "control": .control, "⌃": .control,
        "shift": .shift, "⇧": .shift,
    ]

    private static let namedKeys: [String: Int] =
        Dictionary(uniqueKeysWithValues: Shortcut.specialKeys.map { ($0.value.lowercased(), $0.key) })
            .merging([
                "left": kVK_LeftArrow, "left arrow": kVK_LeftArrow,
                "right": kVK_RightArrow, "right arrow": kVK_RightArrow,
                "up": kVK_UpArrow, "up arrow": kVK_UpArrow,
                "down": kVK_DownArrow, "down arrow": kVK_DownArrow,
                "page up": kVK_PageUp, "pgup": kVK_PageUp,
                "page down": kVK_PageDown, "pgdn": kVK_PageDown, "pgdown": kVK_PageDown,
                "delete": kVK_Delete, "backspace": kVK_Delete, "forward delete": kVK_ForwardDelete,
                "escape": kVK_Escape, "spacebar": kVK_Space,
                "↩": kVK_Return, "⌤": kVK_ANSI_KeypadEnter, "keypad enter": kVK_ANSI_KeypadEnter,
                "⇥": kVK_Tab, "↖": kVK_Home, "↘": kVK_End,
            ], uniquingKeysWith: { original, _ in original })

    private static func normalizedShortcut(_ text: String) -> String {
        var rest = text.drop(while: \.isWhitespace)
        var modifiers: [String] = []
        while let symbol = rest.first, let modifier = modifierNames[String(symbol)] {
            modifiers.append(modifier.rawValue)
            rest.removeFirst()
            rest = rest.drop(while: \.isWhitespace)
            if rest.first == "+" {
                rest.removeFirst()
                rest = rest.drop(while: \.isWhitespace)
            }
        }
        if !rest.isEmpty { modifiers.append(String(rest)) }
        return modifiers.joined(separator: "+")
    }

    private static func modifierFlags(for text: String) -> CGEventFlags? {
        var flags: CGEventFlags = []
        for word in normalizedShortcut(text).split(separator: "+", omittingEmptySubsequences: false) {
            guard let modifier = modifierNames[word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()] else {
                return nil
            }
            flags.insert(modifier.flag)
        }
        return flags
    }

    static func shortcut(for text: String) -> Shortcut? {
        var normalized = normalizedShortcut(text)
        if normalized == "+" || normalized.hasSuffix("++") {
            normalized.removeLast()
            normalized.append("Plus")
        }
        let parts = normalized.split(separator: "+", omittingEmptySubsequences: false)
        guard let last = parts.last else { return nil }
        let key = last.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        var flags: CGEventFlags = []
        if parts.count > 1 {
            guard let modifiers = modifierFlags(for: parts.dropLast().joined(separator: "+")) else { return nil }
            flags = modifiers
        }
        if let namedCode = namedKeys[key.lowercased()] {
            return Shortcut(keyCode: UInt16(namedCode), modifiers: flags.rawValue)
        }
        let printableKey = key.lowercased() == "plus" ? "+" : key
        guard let result = printableShortcutKey(printableKey) else { return nil }
        if result.shifted { flags.insert(.maskShift) }
        return Shortcut(keyCode: result.code, modifiers: flags.rawValue, keyLabel: printableKey.uppercased())
    }

    private static func printableShortcutKey(_ key: String) -> (code: UInt16, shifted: Bool)? {
        guard key.count == 1, let (data, keyboardType) = Shortcut.keyboardLayoutSnapshot() else { return nil }
        let keyCodes = Shortcut.ansiPrintableKeyCodes.values.map(UInt16.init) +
            [UInt16(kVK_ISO_Section), UInt16(kVK_JIS_Yen), UInt16(kVK_JIS_Underscore)]

        return data.withUnsafeBytes { bytes in
            guard let layout = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            for shifted in [false, true] {
                let matches = keyCodes.filter { code in
                    var deadKey: UInt32 = 0
                    var length = 0
                    var characters = [UniChar](repeating: 0, count: 8)
                    let modifiers = shifted ? UInt32(shiftKey >> 8) : 0
                    let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), modifiers,
                                                keyboardType, OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                                &deadKey, characters.count, &length, &characters)
                    return status == noErr &&
                        String(decoding: characters.prefix(length), as: UTF16.self).caseInsensitiveCompare(key) == .orderedSame
                }
                if matches.count == 1, let code = matches.first { return (code, shifted) }
                if matches.count > 1 { return nil }
            }
            return nil
        }
    }

    enum DraftError: LocalizedError {
        case clarification(String)
        case missingProfile
        case missingName
        case missingModel
        case unselectedModel(ShuttleModel)
        case invalidTrigger(String, String)
        case duplicateTrigger(String)
        case invalidAction(String)
        case invalidValue(String, String)
        case invalidShortcut(String)
        case invalidTransfer
        case unassignedTransfer(String)
        case incompatibleTransfer(String)
        case noStagedBinding(String)
        case cannotRepeat(String)
        case noChanges

        var errorDescription: String? {
            switch self {
            case .clarification(let message): message
            case .missingProfile: String(localized: "The selected profile is no longer available.")
            case .missingName: String(localized: "Enter a name for the new profile.")
            case .missingModel: String(localized: "Specify a selected Shuttle model for each mapping.")
            case .unselectedModel(let model): String(localized: "Select \(model.name) to draft mappings for it.")
            case .invalidTrigger(let trigger, let model):
                String(localized: "“\(trigger)” is not a valid control or combination on \(model).")
            case .duplicateTrigger(let trigger):
                String(localized: "The draft mapped \(trigger) more than once. Clarify which action it should use.")
            case .invalidAction(let action):
                String(localized: "The draft returned an unsupported action “\(action)”.")
            case .invalidValue(let action, let trigger):
                String(localized: "The draft needs a valid value for \(action) on \(trigger).")
            case .invalidShortcut(let shortcut):
                String(localized: "“\(shortcut)” could not be resolved on the current keyboard layout. Specify the key and any modifiers.")
            case .invalidTransfer:
                String(localized: "Choose two different controls or combinations to copy, move, or swap a mapping.")
            case .unassignedTransfer(let trigger):
                String(localized: "\(trigger) has no mapping to transfer.")
            case .incompatibleTransfer(let trigger):
                String(localized: "\(trigger) cannot use that action or its repeat settings. Which control should receive it?")
            case .noStagedBinding(let trigger):
                String(localized: "The draft has no change to restore for \(trigger). Which mapping should I move?")
            case .cannotRepeat(let trigger):
                String(localized: "The drafted action cannot repeat while \(trigger) is held.")
            case .noChanges: String(localized: "The draft contains no mapping changes.")
            }
        }
    }
}
