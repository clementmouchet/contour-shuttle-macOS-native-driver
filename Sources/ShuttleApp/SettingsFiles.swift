import Foundation
import UniformTypeIdentifiers

struct LegacyImport {
    var settings: MappingSettings
    var omitted = 0

    func selecting(profileIDs: Set<String>, includeDefaults: Bool) -> LegacyImport {
        var selection = MappingSettings(
            defaults: includeDefaults ? settings.defaults : [:],
            profiles: settings.profiles.filter { profileIDs.contains($0.id) }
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
        case .unknownExtension: "Choose a settings file ending in .contourshuttle, .shuttleSettings, or .contourmmcfgm."
        case .invalidFormat: "The file does not match the selected settings format."
        case .noSupportedMappings: "The file contains no supported Shuttle settings."
        }
    }
}

enum SettingsFormat: String, CaseIterable {
    case native = "contourshuttle"
    case v4 = "shuttleSettings"
    case v5 = "contourmmcfgm"

    var name: String {
        switch self {
        case .native: "Shuttle OSS Backup"
        case .v4: "Contour Shuttle (v4)"
        case .v5: "Contour Design Multimedia (v5)"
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
                guard backup.version == 1 else { throw SettingsFileError.invalidFormat }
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
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return LegacyExport(data: try encoder.encode(Backup(version: 1, mappings: settings)))
        case .v4:
            return try LegacyV4.encode(settings)
        case .v5:
            return try LegacyV5.encode(settings)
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
        var merged = current
        var replacements = 0
        var targetChanges: [ProfileTargetChange] = []
        for (model, bindings) in incoming.defaults {
            if let existing = merged.defaults[model], existing != bindings {
                replacements += 1
            }
            merged.defaults[model] = bindings
        }
        for profile in incoming.profiles {
            if let index = merged.profiles.firstIndex(where: {
                $0.id.caseInsensitiveCompare(profile.id) == .orderedSame
            }) {
                let existingProfile = merged.profiles[index]
                if existingProfile.bundleID.caseInsensitiveCompare(profile.bundleID) != .orderedSame {
                    targetChanges.append(ProfileTargetChange(
                        name: existingProfile.name, oldBundleID: existingProfile.bundleID, newBundleID: profile.bundleID
                    ))
                    merged.profiles[index].targetBundleID = profile.targetBundleID
                }
                for (model, bindings) in profile.devices {
                    if let existing = merged.profiles[index].devices[model], existing != bindings {
                        replacements += 1
                    }
                    merged.profiles[index].devices[model] = bindings
                }
            } else {
                merged.profiles.append(profile)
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
