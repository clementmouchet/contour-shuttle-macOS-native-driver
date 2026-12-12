import Foundation

enum PresetEditTransactionError: LocalizedError {
    case unsupportedVersion
    case malformedOperation
    case missingProfile(String)
    case duplicateChange
    case duplicateName(String)
    case duplicateWouldBecomeAutomatic(String, ShuttleModel)
    case emptyProposal
    case unavailableProposal
    case changedMappings
    case unableToSave

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion: String(localized: "This preset edit proposal version is unsupported.")
        case .malformedOperation: String(localized: "A preset edit is missing required fields or contains incompatible fields.")
        case .missingProfile(let id): String(localized: "The preset \(id) is unavailable.")
        case .duplicateChange: String(localized: "The proposal changes the same preset name more than once.")
        case .duplicateName(let name): String(localized: "A preset named \(name) already exists.")
        case .duplicateWouldBecomeAutomatic(let name, let model):
            String(localized: "Adding mappings to \(name) would make it the automatic preset on \(model.name). Choose a model that already has an automatic preset for this app.")
        case .emptyProposal: String(localized: "The proposal contains no changes to apply.")
        case .unavailableProposal: String(localized: "This preset edit proposal is no longer staged. Prepare it again.")
        case .changedMappings: String(localized: "The affected preset values have changed. Review a new proposal before applying the edit.")
        case .unableToSave: String(localized: "Shuttle OSS couldn’t save the preset edit transaction.")
        }
    }
}

struct PreparedPresetEdit {
    let review: PresetEditReview
    let settings: MappingSettings
    let changes: PresetEditChanges
    private let proposal: PresetEditProposal
    private let verifiedShortcuts: Bool
    private let physicalTransfers: [ShuttlePhysicalBindingTransfer]
    private let usesRequestedNotesOnly: Bool
    private let dependencies: PresetEditDependencies
    private let copiedSources: [CopySource]

    init(_ proposal: PresetEditProposal, current: MappingSettings, verifiedShortcuts: Bool = false,
         physicalTransfers: [ShuttlePhysicalBindingTransfer] = [], usesRequestedNotesOnly: Bool = false) throws {
        guard proposal.version == PresetEditProposal.currentVersion else { throw PresetEditTransactionError.unsupportedVersion }
        let copies = try Self.makeCopies(proposal.operations, in: current)
        let copiedProfileIDs = Set(copies.map { $0.profile.id })
        var beforeChanges = current
        beforeChanges.profiles.append(contentsOf: copies.map(\.profile))
        var next = beforeChanges
        var renames: [PresetEditChanges.Rename] = []
        var groups: [String?: [AppleIntelligenceDraftPlan.Edit]] = [:]
        var targets: [String?] = []
        for operation in proposal.operations {
            if operation.kind == .duplicateProfile { continue }
            guard operation.newProfileID == nil else { throw PresetEditTransactionError.malformedOperation }
            let profile = try operation.profileID.map { id in
                guard let profile = beforeChanges.profile(withID: id) else { throw PresetEditTransactionError.missingProfile(id) }
                return profile
            }
            switch operation.kind {
            case .duplicateProfile:
                continue
            case .renameProfile:
                guard let profile, let name = operation.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty, !copiedProfileIDs.contains(profile.id),
                      operation.model == nil, operation.trigger == nil, operation.action == nil,
                      operation.value == nil, operation.repeats == nil, operation.note == nil, operation.matchedShortcut == nil
                else { throw PresetEditTransactionError.malformedOperation }
                guard !renames.contains(where: { $0.profileID == profile.id }) else { throw PresetEditTransactionError.duplicateChange }
                let peers = current.profiles.filter {
                    $0.id != profile.id && $0.name.localizedCaseInsensitiveCompare(profile.name) == .orderedSame
                }.map(\.id)
                renames.append(.init(profileID: profile.id, before: profile.name, after: name, bundleID: profile.bundleID,
                                     originalNamePeers: peers))
            case .binding:
                guard let model = operation.model, let trigger = operation.trigger, let action = operation.action,
                      operation.name == nil, operation.matchedShortcut == nil || (verifiedShortcuts && action == "shortcut")
                else { throw PresetEditTransactionError.malformedOperation }
                if groups[profile?.id] == nil { targets.append(profile?.id) }
                groups[profile?.id, default: []].append(.init(
                    trigger: trigger, action: action, value: operation.value, repeats: operation.repeats,
                    matchedShortcut: operation.matchedShortcut, model: model, note: operation.note, preservesRepeat: operation.preservesRepeat
                ))
            }
        }
        let transfersByProfile = Dictionary(grouping: physicalTransfers, by: \.profileID)
        for transfer in physicalTransfers where !targets.contains(transfer.profileID) {
            targets.append(transfer.profileID)
        }

        // All Applications changes determine the fallback values seen by profiles in the same batch.
        if let index = targets.firstIndex(where: { $0 == nil }), index != targets.startIndex {
            targets.remove(at: index)
            targets.insert(nil, at: targets.startIndex)
        }
        var provenance: [String?: [ShuttleModel: [String: AppShortcutMatch]]] = [:]
        var devices: [PresetEditChanges.Device] = []
        for id in targets {
            let edits = groups[id, default: []]
            let transfers = transfersByProfile[id] ?? []
            let models = ShuttleModel.allCases.filter { model in
                edits.contains { $0.model == model } || transfers.contains { $0.model == model }
            }
            do {
                let result = try AppleIntelligenceDraft.makeAttributedImport(
                    plan: .init(edits: edits, physicalTransfers: transfers, usesRequestedNotesOnly: usesRequestedNotesOnly),
                    models: models, target: .existing(profileID: id), current: next, sources: [:],
                    readingPhysicalTransfersFrom: beforeChanges
                )
                next = SettingsMerge(current: next, incoming: result.imported.settings).settings
                provenance[id] = result.sources
            } catch AppleIntelligenceDraft.DraftError.noChanges {
                continue
            }
            for model in models {
                let before = PresetEditChanges.localBindings(for: id, model: model, in: beforeChanges)
                let after = PresetEditChanges.localBindings(for: id, model: model, in: next)
                if before != after, let after {
                    devices.append(.init(profileID: id, model: model, before: before, after: after,
                                         fallback: id == nil ? .editingDefaults : beforeChanges.profileSeedBindings(for: model),
                                         bundleID: beforeChanges.profile(withID: id)?.bundleID))
                }
            }
        }

        renames.removeAll { $0.before == $0.after }
        try PresetEditChanges.applyNames(renames, in: &next, undo: false)
        let createdProfiles = next.profiles.filter { copiedProfileIDs.contains($0.id) }
        try PresetEditChanges.checkCreations(createdProfiles, in: next)
        var rows = copies.map { copy in
            PresetEditReview.Row(profileID: copy.profile.id, profileName: copy.profile.name, model: nil,
                                 title: String(localized: "Create profile copy"), before: copy.source.profile.name,
                                 after: copy.profile.name)
        }
        rows += renames.map { rename in
            PresetEditReview.Row(profileID: rename.profileID, profileName: rename.before,
                                 model: nil, title: String(localized: "Profile name"), before: rename.before, after: rename.after)
        }
        var observedActions = copies.flatMap { $0.source.actions } + createdProfiles.flatMap { profile in
            CopySource(profile: profile, settings: next).actions
        }
        for device in devices {
            let id = device.profileID
            let old = AppleIntelligenceDraftReview.Baseline(settings: beforeChanges, model: device.model, profileID: id)
            let new = AppleIntelligenceDraftReview.Baseline(settings: next, model: device.model, profileID: id)
            let edits = AppleIntelligenceDraftReview.makeRows(
                model: device.model, before: old, after: new, current: beforeChanges, merged: next,
                shortcutSources: provenance[id]?[device.model] ?? [:]
            )
            if id != nil, device.before == nil {
                rows.append(.init(profileID: id, profileName: old.name ?? MappingSettings.defaultProfileDisplayName,
                                  model: device.model, title: String(localized: "Device mappings"),
                                  before: MappingSettings.defaultProfileDisplayName, after: String(localized: "Profile mappings")))
            }
            for row in edits {
                let previousAction: BindingAction?
                let nextAction: BindingAction?
                switch row.id {
                case .control(let control):
                    previousAction = old.bindings[control]
                    nextAction = new.bindings[control]
                case .combination(let combination):
                    previousAction = old.combinations[combination]
                    nextAction = new.combinations[combination]
                }
                observedActions.append(contentsOf: [previousAction, nextAction].compactMap { $0 })
                let profileName = old.name ?? MappingSettings.defaultProfileDisplayName
                rows.append(.init(profileID: id, profileName: profileName, model: row.model, title: row.title,
                                  before: Self.withNote(row.before, note: previousAction?.note),
                                  after: Self.withNote(row.after, note: nextAction?.note),
                                  shortcutSource: row.shortcutSource))
            }
        }
        guard !rows.isEmpty else { throw PresetEditTransactionError.emptyProposal }

        review = .init(id: UUID(), rows: rows)
        settings = next
        // A created profile's final device maps are part of its creation, including any edits made in the batch.
        changes = .init(renames: renames, devices: devices.filter { device in
            device.profileID.map { !copiedProfileIDs.contains($0) } ?? true
        }, createdProfiles: createdProfiles.isEmpty ? nil : createdProfiles.map { .init(profile: $0, settings: next) })
        self.proposal = proposal
        self.verifiedShortcuts = verifiedShortcuts
        self.physicalTransfers = physicalTransfers
        self.usesRequestedNotesOnly = usesRequestedNotesOnly
        dependencies = PresetEditDependencies(actions: observedActions, settings: current)
        copiedSources = copies.map(\.source)
    }

    func revalidated(in current: MappingSettings) throws -> PreparedPresetEdit {
        guard let refreshed = try? PreparedPresetEdit(proposal, current: current, verifiedShortcuts: verifiedShortcuts,
                                                     physicalTransfers: physicalTransfers, usesRequestedNotesOnly: usesRequestedNotesOnly),
              review.rows == refreshed.review.rows, changes.renames == refreshed.changes.renames,
              changes.devices.map(\.footprint) == refreshed.changes.devices.map(\.footprint),
              changes.createdProfiles == refreshed.changes.createdProfiles, copiedSources == refreshed.copiedSources,
              dependencies == refreshed.dependencies else { throw PresetEditTransactionError.changedMappings }
        return refreshed
    }

    private static func withNote(_ description: String, note: String?) -> String {
        guard let note, !note.isEmpty, note != description else { return description }
        return "\(description) · \(note)"
    }

    private struct CopySource: Equatable {
        let profile: AppProfile
        let models: [AppleIntelligenceDraftReview.Baseline]

        init(profile: AppProfile, settings: MappingSettings) {
            self.profile = profile
            models = ShuttleModel.allCases.map { .init(settings: settings, model: $0, profileID: profile.id) }
        }

        var actions: [BindingAction] {
            models.flatMap { Array($0.bindings.storedActions.values) + Array($0.combinations.values) }
        }
    }

    private struct Copy {
        let source: CopySource
        let profile: AppProfile
    }

    private static func makeCopies(_ operations: [PresetEditOperation], in current: MappingSettings) throws -> [Copy] {
        var profileIDs = Set(current.profiles.map { $0.id.lowercased() })
        return try operations.filter { $0.kind == .duplicateProfile }.map { operation in
            guard let sourceID = operation.profileID, let newID = operation.newProfileID,
                  let name = operation.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  operation.model == nil, operation.trigger == nil, operation.action == nil, operation.value == nil,
                  operation.repeats == nil, operation.note == nil, operation.matchedShortcut == nil else {
                throw PresetEditTransactionError.malformedOperation
            }
            guard let source = current.profile(withID: sourceID) else { throw PresetEditTransactionError.missingProfile(sourceID) }
            let id = newID.uuidString
            guard profileIDs.insert(id.lowercased()).inserted else { throw PresetEditTransactionError.duplicateChange }
            let profile = AppProfile(id: id, name: name, devices: source.devices, targetBundleID: source.bundleID)
            return Copy(source: .init(profile: source, settings: current), profile: profile)
        }
    }
}

struct PresetEditChanges: Codable {
    struct Creation: Codable, Equatable {
        let profile: AppProfile
        let macroIDs: Set<String>
        let profileIDs: Set<String>

        init(profile: AppProfile, settings: MappingSettings) {
            self.profile = profile
            let actions = profile.devices.values.flatMap(\.presetEditActions)
            let requestedMacroIDs = Set(actions.filter { $0.kind == .macro }.compactMap(\.macroID))
            let macros = (settings.macros ?? []).filter { requestedMacroIDs.contains($0.id) }
            macroIDs = Set(macros.map(\.id))
            let requestedProfileIDs = Set((actions + macros.flatMap(\.presetEditActions)).compactMap(\.namedPresetTarget))
            profileIDs = Set(settings.profiles.map(\.id)).intersection(requestedProfileIDs)
        }

        func checkReferences(in settings: MappingSettings) throws {
            guard macroIDs.isSubset(of: Set((settings.macros ?? []).map(\.id))),
                  profileIDs.isSubset(of: Set(settings.profiles.map(\.id))) else {
                throw PresetEditTransactionError.changedMappings
            }
        }
    }

    struct Rename: Codable, Equatable {
        let profileID: String
        let before: String
        let after: String
        let bundleID: String
        let originalNamePeers: [String]
    }

    struct Device: Codable {
        struct Slot: Equatable {
            let key: String
            let before: BindingAction?
            let after: BindingAction?
        }

        struct Footprint: Equatable {
            let profileID: String?
            let model: ShuttleModel
            let bundleID: String?
            let createsMap: Bool
            let inheritsCombinations: Bool?
            let slots: [Slot]
        }

        let profileID: String?
        let model: ShuttleModel
        let before: DeviceBindings?
        let after: DeviceBindings
        let fallback: DeviceBindings
        let bundleID: String?

        var footprint: Footprint {
            let original = before ?? fallback
            let controls = Self.slots(original.storedActions, after.storedActions)
            let combinations = Self.slots(Self.keyedCombinations(original), Self.keyedCombinations(after))
            return Footprint(profileID: profileID, model: model, bundleID: bundleID, createsMap: before == nil,
                             inheritsCombinations: original.inheritsCombinations, slots: controls + combinations)
        }

        private static func slots(_ before: [String: BindingAction], _ after: [String: BindingAction]) -> [Slot] {
            Set(before.keys).union(after.keys).sorted().compactMap { key in
                guard before[key] != after[key] else { return nil }
                return Slot(key: key, before: before[key], after: after[key])
            }
        }

        private static func keyedCombinations(_ bindings: DeviceBindings) -> [String: BindingAction] {
            Dictionary(uniqueKeysWithValues: (bindings.combinations ?? [:]).map { ($0.key.codingKey.stringValue, $0.value) })
        }

        func apply(to current: DeviceBindings?, undo: Bool) throws -> DeviceBindings? {
            let expected: DeviceBindings? = undo ? after : before
            let replacement: DeviceBindings? = undo ? before : after
            guard current != expected else { return replacement }
            guard let expected, var result = current else { throw PresetEditTransactionError.changedMappings }
            let target = replacement ?? fallback
            for slot in Self.slots(expected.storedActions, target.storedActions) {
                guard result.storedActions[slot.key] == slot.before else { throw PresetEditTransactionError.changedMappings }
                result.setStoredAction(slot.after, forKey: slot.key)
            }
            var combinations = result.combinations ?? [:]
            let old = expected.combinations ?? [:]
            let new = target.combinations ?? [:]
            for key in Set(old.keys).union(new.keys) where old[key] != new[key] {
                guard combinations[key] == old[key] else { throw PresetEditTransactionError.changedMappings }
                combinations[key] = new[key]
            }
            if result.combinations != nil || !combinations.isEmpty {
                result.combinations = combinations.isEmpty && target.combinations == nil ? nil : combinations
            }
            if expected.inheritsCombinations != target.inheritsCombinations {
                guard result.inheritsCombinations == expected.inheritsCombinations else { throw PresetEditTransactionError.changedMappings }
                result.inheritsCombinations = target.inheritsCombinations
            }
            return result
        }
    }

    let renames: [Rename]
    let devices: [Device]
    let createdProfiles: [Creation]?

    static func localBindings(for id: String?, model: ShuttleModel, in settings: MappingSettings) -> DeviceBindings? {
        if let id { return settings.profile(withID: id)?.devices[model.rawValue] }
        return settings.defaults[model.rawValue]
    }

    static func applyNames(_ renames: [Rename], in current: inout MappingSettings, undo: Bool) throws {
        for rename in renames {
            let previous = undo ? rename.after : rename.before
            guard let index = current.profiles.firstIndex(where: { $0.id == rename.profileID }),
                  current.profiles[index].bundleID == rename.bundleID, current.profiles[index].name == previous
            else { throw PresetEditTransactionError.changedMappings }
            current.profiles[index].name = undo ? rename.before : rename.after
        }
        for rename in renames {
            let name = undo ? rename.before : rename.after
            if current.profiles.contains(where: {
                $0.id != rename.profileID && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
                    && (!undo || !rename.originalNamePeers.contains($0.id))
            }) {
                throw PresetEditTransactionError.duplicateName(name)
            }
        }
    }

    static func checkCreations(_ profiles: [AppProfile], in settings: MappingSettings) throws {
        for profile in profiles {
            guard !settings.profiles.contains(where: {
                $0.id != profile.id && $0.name.localizedCaseInsensitiveCompare(profile.name) == .orderedSame
            }) else { throw PresetEditTransactionError.duplicateName(profile.name) }
            if let model = ShuttleModel.allCases.first(where: {
                settings.automaticProfile(for: profile.bundleID, model: $0)?.id == profile.id
            }) {
                throw PresetEditTransactionError.duplicateWouldBecomeAutomatic(profile.name, model)
            }
        }
    }

    func applying(to current: MappingSettings, undo: Bool) throws -> MappingSettings {
        var next = current
        let creations = createdProfiles ?? []
        for creation in creations {
            let profile = creation.profile
            if undo {
                guard let index = next.profiles.firstIndex(where: { $0 == profile }) else {
                    throw PresetEditTransactionError.changedMappings
                }
                next.profiles.remove(at: index)
            } else {
                guard next.profile(withID: profile.id) == nil else { throw PresetEditTransactionError.changedMappings }
                next.profiles.append(profile)
            }
        }
        try Self.applyNames(renames, in: &next, undo: undo)
        for device in devices {
            let model = device.model.rawValue
            if let id = device.profileID {
                guard let index = next.profiles.firstIndex(where: { $0.id == id }), next.profiles[index].bundleID == device.bundleID
                else { throw PresetEditTransactionError.changedMappings }
                next.profiles[index].devices[model] = try device.apply(to: next.profiles[index].devices[model], undo: undo)
            } else {
                next.defaults[model] = try device.apply(to: next.defaults[model], undo: undo)
            }
        }
        try PresetEditDependencies.checkReversalTargets(changes: self, settings: next, undo: undo)
        if undo, !creations.isEmpty {
            let removed = Set(creations.map { $0.profile.id.lowercased() })
            let devices = Array(next.defaults.values) + next.profiles.flatMap { $0.devices.values }
            let actions = devices.flatMap(\.presetEditActions) + (next.macros ?? []).flatMap(\.presetEditActions)
            guard !actions.contains(where: { $0.namedPresetTarget.map { removed.contains($0.lowercased()) } ?? false }) else {
                throw PresetEditTransactionError.changedMappings
            }
        } else if !undo {
            try Self.checkCreations(creations.map(\.profile), in: next)
            for creation in creations { try creation.checkReferences(in: next) }
        }
        return next
    }
}

private struct PresetEditDependencies: Equatable {
    struct Profile: Equatable {
        let id: String
        let name: String
        let bundleID: String
        let isAutomaticDefault: Bool?
    }

    let profiles: [Profile]
    let macros: [VendorMacro]

    init(actions: [BindingAction], settings: MappingSettings) {
        let macroIDs = Set(actions.filter { $0.kind == .macro }.compactMap(\.macroID))
        macros = (settings.macros ?? []).filter { macroIDs.contains($0.id) }
        let actions = actions + macros.flatMap(\.presetEditActions)
        let targetIDs = Set(actions.compactMap(\.namedPresetTarget))
        let usesAutomaticOrder = actions.contains { $0.kind == .switchProfile && ($0.profileTarget ?? "").isEmpty }
        profiles = settings.profiles.filter { usesAutomaticOrder || targetIDs.contains($0.id) }.map {
            Profile(id: $0.id, name: $0.name, bundleID: $0.bundleID, isAutomaticDefault: $0.isAutomaticDefault)
        }
    }

    static func checkReversalTargets(changes: PresetEditChanges, settings: MappingSettings, undo: Bool) throws {
        let actions = changes.devices.flatMap { $0.footprint.slots.compactMap { undo ? $0.before : $0.after } }
        for action in actions {
            if action.kind == .macro, let id = action.macroID, settings.macros?.contains(where: { $0.id == id }) != true {
                throw PresetEditTransactionError.changedMappings
            }
            if action.kind == .switchProfile, let id = action.profileTarget, !id.isEmpty,
               !settings.profiles.contains(where: { $0.id == id }) {
                throw PresetEditTransactionError.changedMappings
            }
        }
    }
}

private extension BindingAction {
    var namedPresetTarget: String? {
        guard kind == .switchProfile, let profileTarget, !profileTarget.isEmpty else { return nil }
        return profileTarget
    }
}

private extension DeviceBindings {
    var presetEditActions: [BindingAction] { Array(storedActions.values) + Array((combinations ?? [:]).values) }
}

private extension VendorMacro {
    var presetEditActions: [BindingAction] { groups.flatMap { $0.map(\.action) } }
}

struct PresetEditJournal: Codable {
    struct Entry: Codable {
        let receipt: PresetEditReceipt
        let changes: PresetEditChanges
        var applied: Bool
    }

    var entries: [Entry] = []

    mutating func record(_ entry: Entry) {
        entries.append(entry)
        if entries.count > 100 { entries.removeFirst(entries.count - 100) }
    }
}

struct PresetEditStorage: Codable {
    let settings: MappingSettings
    let journal: PresetEditJournal

    private enum CodingKeys: String, CodingKey {
        case journal = "_presetEditJournal"
    }

    init(settings: MappingSettings, journal: PresetEditJournal) {
        self.settings = settings
        self.journal = journal
    }

    init(from decoder: Decoder) throws {
        settings = try MappingSettings(from: decoder)
        let container = try decoder.container(keyedBy: CodingKeys.self)
        journal = try container.decodeIfPresent(PresetEditJournal.self, forKey: .journal) ?? PresetEditJournal()
    }

    func encode(to encoder: Encoder) throws {
        try settings.encode(to: encoder)
        guard !journal.entries.isEmpty else { return }
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(journal, forKey: .journal)
    }
}
