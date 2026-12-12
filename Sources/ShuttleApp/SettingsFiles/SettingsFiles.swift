import Foundation
import UniformTypeIdentifiers

struct LegacyImport {
    var settings: MappingSettings
    var omitted = 0

    func selecting(profileIDs: Set<String>, includeDefaults: Bool) -> LegacyImport {
        let profiles = settings.profiles.filter { profileIDs.contains($0.id) }
        var selection = MappingSettings(
            defaults: includeDefaults ? settings.defaults : [:],
            profiles: includeDefaults ? profiles : profiles.map(settings.snapshotCombinations)
        )
        let referenced = selection.referencedMacroIDs
        selection.macros = settings.macros?.filter { referenced.contains($0.id) }
        return LegacyImport(settings: selection, omitted: omitted)
    }
}

struct LegacyExport {
    var data: Data
    var omitted = 0
}

enum SettingsFileError: LocalizedError {
    case unknownExtension
    case invalidFormat
    case noSupportedMappings

    var errorDescription: String? {
        switch self {
        case .unknownExtension:
            String(localized: "Choose a settings file ending in .contourshuttle, .shuttleSettings, or .contourmmcfgm.",
                   comment: "Keep the three file extensions unchanged.")
        case .invalidFormat: String(localized: "The file does not match the selected settings format.")
        case .noSupportedMappings: String(localized: "The file contains no supported Shuttle settings.")
        }
    }
}

enum SettingsFormat: String, CaseIterable {
    case native = "contourshuttle"
    case v4 = "shuttleSettings"
    case v5 = "contourmmcfgm"

    static let nativeVersion = 1

    var name: String {
        switch self {
        case .native: String(localized: "Shuttle OSS Backup")
        case .v4: String(localized: "Contour Shuttle (v4)", comment: "Keep the application name Contour Shuttle unchanged.")
        case .v5:
            String(localized: "Contour Design Multimedia (v5)", comment: "Keep the application name Contour Design Multimedia unchanged.")
        }
    }

    var contentType: UTType { UTType(filenameExtension: rawValue) ?? .data }

    init(url: URL) throws {
        guard let format = Self.allCases.first(where: {
            $0.rawValue.caseInsensitiveCompare(url.pathExtension) == .orderedSame
        }) else { throw SettingsFileError.unknownExtension }
        self = format
    }

    func decode(_ data: Data) throws -> LegacyImport {
        do {
            let result: LegacyImport
            switch self {
            case .native:
                let backup = try JSONDecoder().decode(Backup.self, from: data)
                guard backup.version == Self.nativeVersion, backup.mappings.hasValidCombinations else {
                    throw SettingsFileError.invalidFormat
                }
                result = LegacyImport(settings: backup.mappings)
            case .v4:
                result = try LegacyV4.decode(data)
            case .v5:
                result = try LegacyV5.decode(data)
            }
            return result
        } catch let error as SettingsFileError {
            throw error
        } catch {
            throw SettingsFileError.invalidFormat
        }
    }

    func encode(_ settings: MappingSettings) throws -> LegacyExport {
        switch self {
        case .native:
            guard settings.hasValidCombinations else { throw SettingsFileError.invalidFormat }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return LegacyExport(data: try encoder.encode(Backup(version: Self.nativeVersion, mappings: settings)))
        case .v4, .v5:
            let stripped = settings.removingCombinations()
            var exported = self == .v4 ? try LegacyV4.encode(stripped) : try LegacyV5.encode(stripped)
            exported.omitted += settings.assignedCombinationCount
            return exported
        }
    }

    private struct Backup: Codable {
        let version: Int
        let mappings: MappingSettings
    }
}

struct SettingsMerge {
    struct ProfileTargetChange: Equatable {
        let name: String
        let oldBundleID: String
        let newBundleID: String
    }

    let settings: MappingSettings
    let profileCount: Int
    let defaultCount: Int
    let macroCount: Int
    let replacementCount: Int
    let profileTargetChanges: [ProfileTargetChange]

    init(current: MappingSettings, incoming: MappingSettings) {
        let incoming = incoming.normalizingCombinationProfileTargets(against: current.profiles)
        var merged = current
        var replacements = 0
        var targetChanges: [ProfileTargetChange] = []
        for (model, bindings) in incoming.defaults {
            let existing = merged.defaults[model]
            let imported = bindings.includingExistingCombinations(from: existing)
            if let existing, existing != imported { replacements += 1 }
            merged.defaults[model] = imported
        }
        for profile in incoming.profiles {
            let previousDefaultID = merged.automaticProfile(for: profile.bundleID)?.id
            if let index = merged.profiles.firstIndex(where: {
                $0.id.caseInsensitiveCompare(profile.id) == .orderedSame
            }) {
                let existingProfile = merged.profiles[index]
                if existingProfile.bundleID.caseInsensitiveCompare(profile.bundleID) != .orderedSame {
                    targetChanges.append(ProfileTargetChange(
                        name: existingProfile.name, oldBundleID: existingProfile.bundleID, newBundleID: profile.bundleID
                    ))
                    merged.profiles[index].targetBundleID = profile.targetBundleID
                    merged.profiles[index].isAutomaticDefault = nil
                }
                for (model, bindings) in profile.devices {
                    let existing = merged.profiles[index].devices[model]
                    let imported = bindings.includingExistingCombinations(from: existing)
                    if let existing, existing != imported { replacements += 1 }
                    merged.profiles[index].devices[model] = imported
                }
            } else {
                merged.profiles.append(profile)
            }
            if profile.isAutomaticDefault == true {
                merged.setAutomaticProfile(profile.id)
                if let previousDefaultID, previousDefaultID.caseInsensitiveCompare(profile.id) != .orderedSame {
                    replacements += 1
                }
            }
        }
        if let importedMacros = incoming.macros, !importedMacros.isEmpty {
            var macros = merged.macros ?? []
            for macro in importedMacros {
                if let index = macros.firstIndex(where: { $0.id == macro.id }) {
                    if macros[index] != macro { replacements += 1 }
                    macros[index] = macro
                } else {
                    macros.append(macro)
                }
            }
            merged.macros = macros
        }
        settings = merged
        profileCount = incoming.profiles.count
        defaultCount = incoming.defaults.count
        macroCount = incoming.macros?.count ?? 0
        replacementCount = replacements
        profileTargetChanges = targetChanges
    }
}


extension MappingSettings {
    func profileExportSettings(_ id: String, includeCombinationDependencies: Bool) -> MappingSettings {
        var pendingIDs = [id]
        var includedProfiles: [String: AppProfile] = [:]
        var visitedMacros: Set<String> = []
        let macrosByID = Dictionary((macros ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        func enqueueTarget(of action: BindingAction) {
            if action.kind == .switchProfile, let target = action.profileTarget, !target.isEmpty {
                pendingIDs.append(target)
            }
        }

        while let profileID = pendingIDs.popLast() {
            guard let profile = profile(withID: profileID), includedProfiles[profile.id] == nil else { continue }
            let snapshot = snapshotCombinations(profile)
            includedProfiles[profile.id] = snapshot
            guard includeCombinationDependencies else { continue }
            for action in snapshot.devices.values.flatMap({ ($0.combinations ?? [:]).values }) {
                enqueueTarget(of: action)
                guard action.kind == .macro, let id = action.macroID, visitedMacros.insert(id).inserted,
                      let macro = macrosByID[id] else { continue }
                for step in macro.groups.flatMap({ $0 }) { enqueueTarget(of: step.action) }
            }
        }

        var export = MappingSettings(profiles: profiles.compactMap { includedProfiles[$0.id] })
        let referenced = export.referencedMacroIDs
        export.macros = macros?.filter { referenced.contains($0.id) }
        return export
    }

    fileprivate func snapshotCombinations(_ profile: AppProfile) -> AppProfile {
        var snapshot = profile
        for model in ShuttleModel.allCases where snapshot.devices[model.rawValue] != nil {
            guard let combinations = combinationSnapshot(for: model, profileID: profile.id) else { continue }
            snapshot.devices[model.rawValue]?.combinations = combinations
            snapshot.devices[model.rawValue]?.inheritsCombinations = false
        }
        return snapshot
    }

    fileprivate var hasValidCombinations: Bool {
        func valid(_ devices: [ShuttleModel.RawValue: DeviceBindings]) -> Bool {
            devices.allSatisfy { modelID, bindings in
                guard let combinations = bindings.combinations else { return true }
                guard let model = ShuttleModel(rawValue: modelID) else { return false }
                return combinations.keys.allSatisfy { $0.isValid(for: model) }
            }
        }
        return valid(defaults) && profiles.allSatisfy { valid($0.devices) }
    }

    fileprivate var assignedCombinationCount: Int {
        combinationBindings.reduce(0) { count, bindings in
            count + (bindings.combinations ?? [:]).values.filter(\.isAssigned).count
        }
    }

    private var combinationBindings: [DeviceBindings] {
        Array(defaults.values) + profiles.flatMap { $0.devices.values }
    }

    fileprivate func removingCombinations() -> MappingSettings {
        func strip(_ bindings: DeviceBindings) -> DeviceBindings {
            var bindings = bindings
            bindings.combinations = nil
            bindings.inheritsCombinations = nil
            return bindings
        }

        var result = self
        result.defaults = defaults.mapValues(strip)
        for index in result.profiles.indices {
            result.profiles[index].devices = profiles[index].devices.mapValues(strip)
        }
        return result
    }

    fileprivate func normalizingCombinationProfileTargets(against current: [AppProfile]) -> MappingSettings {
        guard combinationBindings.contains(where: { $0.combinations?.isEmpty == false }) else { return self }
        let targets = Dictionary((current + profiles).map { ($0.id.lowercased(), $0.id) },
                                 uniquingKeysWith: { first, _ in first })

        func update(_ action: BindingAction) -> BindingAction {
            guard action.kind == .switchProfile, let target = action.profileTarget,
                  let canonical = targets[target.lowercased()], canonical != target else { return action }
            var action = action
            action.profileTarget = canonical
            return action
        }

        func updateBindings(_ bindings: DeviceBindings) -> DeviceBindings {
            var bindings = bindings
            bindings.combinations = bindings.combinations?.mapValues(update)
            return bindings
        }

        let combinationMacroIDs = Set(combinationBindings.flatMap { bindings in
            (bindings.combinations ?? [:]).values.compactMap { $0.kind == .macro ? $0.macroID : nil }
        })

        var result = self
        result.defaults = defaults.mapValues(updateBindings)
        for index in result.profiles.indices {
            result.profiles[index].devices = profiles[index].devices.mapValues(updateBindings)
        }
        result.macros = macros?.map { macro in
            guard combinationMacroIDs.contains(macro.id) else { return macro }
            var macro = macro
            macro.groups = macro.groups.map { group in
                group.map { step in
                    var step = step
                    step.action = update(step.action)
                    return step
                }
            }
            return macro
        }
        return result
    }
}

private extension DeviceBindings {
    func includingExistingCombinations(from existing: DeviceBindings?) -> DeviceBindings {
        // Backups predating combinations have no combination fields.
        guard combinations == nil, inheritsCombinations == nil, let existing else { return self }
        var imported = self
        imported.combinations = existing.combinations
        imported.inheritsCombinations = existing.inheritsCombinations
        return imported
    }
}
