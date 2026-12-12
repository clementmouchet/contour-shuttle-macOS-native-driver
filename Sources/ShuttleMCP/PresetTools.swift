import Carbon.HIToolbox
import Darwin
import Foundation

enum PresetTools {
    private static let shortcutSourcesDescription = "Checks live menus first and bundled Help when available. The documentation_urls field lists web references declared by the installed app. The harness can use its own research tools to consult those URLs or find the publisher's shortcut guide."

    static func make(
        lookUpShortcuts: @escaping (String, String) async -> AppShortcutLookupResult = AppShortcutLookup.lookUp,
        searchShortcuts: @escaping (String, [String]) async -> AppShortcutSearchResult = AppShortcutLookup.discover,
        documentationURLs: @escaping (String) -> [URL] = AppShortcutDocumentation.referenceURLs,
        loadSettings: @escaping () throws -> MappingSettings
    ) -> [MCPTool] {
        [
            MCPTool(
                name: "describe_preset_schema",
                description: "Describe native .contourshuttle presets and approved live edit proposals. Includes supported device models, control keys, combinations, action kinds, payload fields, and examples.",
                inputSchema: objectSchema()
            ) { arguments in
                guard arguments.isEmpty else { throw PresetToolError.unexpectedArguments }
                return [
                    "file_format": PresetFileSchema.fileFormat,
                    "models": PresetFileSchema.models,
                    "controls": PresetFileSchema.controls,
                    "combinations": PresetFileSchema.combinations,
                    "action_fields": PresetActionSchema.commonFields,
                    "actions": PresetActionSchema.actions,
                    "example": try schemaExample(),
                    "edit_proposal": try PresetFileSchema.editProposal(),
                ]
            },
            MCPTool(
                name: "get_preset_starting_point",
                description: "Get a native starting preset for the selected Shuttle models. Ask the user to choose blank or inherit All Applications if they have not said which to use. The backup includes a portable starter profile and its dependencies. Use devices for the starter profile's maps when keeping shared combination inheritance on this installation.",
                inputSchema: startingPointSchema
            ) { arguments in
                try presetStartingPoint(arguments, loadSettings: loadSettings)
            },
            MCPTool(
                name: "list_presets",
                description: "List saved Shuttle OSS presets with their profile IDs, target apps, and device models.",
                inputSchema: objectSchema()
            ) { arguments in
                guard arguments.isEmpty else { throw PresetToolError.unexpectedArguments }
                let profiles = PresetCatalog.summaries(in: try loadSettings())
                return ["profiles": try JSONSerialization.jsonObject(with: JSONEncoder().encode(profiles))]
            },
            MCPTool(
                name: "lookup_app_shortcuts",
                description: "Find macOS shortcuts for one app command. Use a saved Shuttle profile ID or an app bundle ID. Returns native shortcut fields and source details. Multiple matches may require clarification. \(shortcutSourcesDescription)",
                inputSchema: shortcutSchema(field: "query", schema: [
                    "type": "string", "minLength": 1, "maxLength": 200,
                    "description": "One command, such as Split Layer or Edit > Duplicate.",
                ])
            ) { arguments in
                guard arguments.count == 2,
                      let query = (arguments["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      AppShortcutLookup.isValidQuery(query) else { throw PresetToolError.invalidShortcutLookup }
                let bundleID = try shortcutBundleID(arguments, loadSettings: loadSettings)
                let result = await lookUpShortcuts(bundleID, query)
                let matches = try JSONSerialization.jsonObject(with: JSONEncoder().encode(result.matches))
                var value: [String: Any] = [
                    "bundle_id": result.bundleID, "query": result.query, "matches": matches,
                    "documentation_urls": documentationURLs(bundleID).map(\.absoluteString),
                ]
                value["live_menu_status"] = result.liveMenuStatus
                return value
            },
            MCPTool(
                name: "search_app_shortcuts",
                description: "Find sourced keyboard shortcuts for a workflow, such as browsing a book library. Search by terms when you do not know the command titles. Use a saved Shuttle profile ID or an app bundle ID. \(shortcutSourcesDescription)",
                inputSchema: shortcutSchema(field: "terms", schema: [
                    "type": "array", "minItems": 1, "maxItems": 8,
                    "items": ["type": "string", "minLength": 1, "maxLength": 200],
                    "description": "Workflow keywords in the app's language, such as library, book, view, and search.",
                ])
            ) { arguments in
                guard arguments.count == 2, let terms = arguments["terms"] as? [String],
                      (1...8).contains(terms.count), terms.allSatisfy(AppShortcutLookup.isValidQuery)
                else { throw PresetToolError.invalidShortcutSearch }
                let bundleID = try shortcutBundleID(arguments, loadSettings: loadSettings)
                let result = await searchShortcuts(bundleID, terms)
                var value: [String: Any] = [
                    "bundle_id": result.bundleID, "terms": result.terms,
                    "matches": try JSONSerialization.jsonObject(with: JSONEncoder().encode(result.matches)),
                    "documentation_urls": documentationURLs(bundleID).map(\.absoluteString),
                ]
                value["live_menu_status"] = result.liveMenuStatus
                return value
            },
            MCPTool(
                name: "export_preset",
                description: "Return a saved preset as native Shuttle OSS backup JSON, including linked profiles and macros.",
                inputSchema: objectSchema("profile_id", description: "Profile ID from list_presets.")
            ) { arguments in
                let id = try requiredString("profile_id", in: arguments)
                let settings = try loadSettings()
                guard let profile = settings.profile(withID: id) else { throw PresetToolError.unknownProfile(id) }
                let export = try SettingsFormat.native.encode(presetExport(profile.id, from: settings))
                return ["backup": try JSONSerialization.jsonObject(with: export.data)]
            },
            MCPTool(
                name: "validate_backup",
                description: "Validate a native .contourshuttle backup with the Shuttle OSS codec.",
                inputSchema: objectSchema("path", description: "Absolute path to a local .contourshuttle file.")
            ) { arguments in
                let (_, backup) = try readBackup(arguments, nativeOnly: true)
                return [
                    "valid": true,
                    "profile_count": backup.settings.profiles.count,
                    "default_count": backup.settings.defaults.count,
                    "macro_count": backup.settings.macros?.count ?? 0,
                ]
            },
            MCPTool(
                name: "preview_import",
                description: "Preview merging a native or Contour backup into saved mappings without applying changes.",
                inputSchema: objectSchema("path", description: "Absolute local path to a .contourshuttle, .shuttleSettings, or .contourmmcfgm file.")
            ) { arguments in
                let (format, backup) = try readBackup(arguments, nativeOnly: false)
                return preview(backup, format: format, current: try loadSettings())
            },
        ]
    }

    private static var startingPointSchema: [String: Any] {
        [
            "type": "object", "additionalProperties": false,
            "properties": [
                "starting_point": ["type": "string", "enum": ProfileStartingPoint.allCases.map(\.rawValue),
                                   "description": "Blank or the saved All Applications mappings."],
                "models": ["type": "array", "items": ["type": "string", "enum": ShuttleModel.allCases.map(\.rawValue)],
                           "uniqueItems": true, "minItems": 1, "description": "Device models to seed. Defaults to all models."],
            ],
            "required": ["starting_point"],
        ]
    }

    private static func presetStartingPoint(
        _ arguments: [String: Any], loadSettings: () throws -> MappingSettings
    ) throws -> [String: Any] {
        guard Set(arguments.keys).isSubset(of: ["starting_point", "models"]),
              let value = arguments["starting_point"] as? String,
              let startingPoint = ProfileStartingPoint(rawValue: value) else { throw PresetToolError.invalidStartingPoint }

        let models: [ShuttleModel]
        if let value = arguments["models"] {
            guard let ids = value as? [String], !ids.isEmpty, Set(ids).count == ids.count else {
                throw PresetToolError.invalidStartingModels
            }
            models = ids.compactMap(ShuttleModel.init(rawValue:))
            guard models.count == ids.count else { throw PresetToolError.invalidStartingModels }
        } else {
            models = ShuttleModel.allCases
        }

        var settings = try startingPoint == .blank ? MappingSettings() : loadSettings()
        let devices = Dictionary(uniqueKeysWithValues: models.map { model in
            (model.rawValue, startingPoint.bindings(for: model, in: settings))
        })
        let modelIDs = Set(devices.keys)
        // Keep linked profiles scoped to the device mappings this preset needs.
        for index in settings.profiles.indices {
            settings.profiles[index].devices = settings.profiles[index].devices.filter { modelIDs.contains($0.key) }
        }
        var portableDevices = devices
        for model in models {
            portableDevices[model.rawValue]?.combinations = startingPoint.combinations(for: model, in: settings)
            portableDevices[model.rawValue]?.inheritsCombinations = false
        }
        let starter = AppProfile(id: UUID().uuidString, name: String(localized: "New Profile"),
                                 devices: portableDevices, targetBundleID: "")
        settings.profiles.insert(starter, at: 0)
        let export = try SettingsFormat.native.encode(presetExport(starter.id, from: settings))
        return [
            "starting_point": startingPoint.rawValue, "profile_id": starter.id,
            "backup": try JSONSerialization.jsonObject(with: export.data),
            "devices": try JSONSerialization.jsonObject(with: JSONEncoder().encode(devices)),
        ]
    }

    private static func shortcutSchema(field: String, schema: [String: Any]) -> [String: Any] {
        [
            "type": "object", "additionalProperties": false,
            "properties": [
                field: schema,
                "profile_id": ["type": "string", "minLength": 1, "description": "Profile ID from list_presets."],
                "bundle_id": ["type": "string", "minLength": 1, "maxLength": 255,
                              "description": "macOS app bundle identifier for a new or unsaved preset."],
            ],
            "required": [field],
            "oneOf": [["required": ["profile_id"]], ["required": ["bundle_id"]]],
        ]
    }

    private static func shortcutBundleID(
        _ arguments: [String: Any], loadSettings: () throws -> MappingSettings
    ) throws -> String {
        let bundleID: String
        if let profileID = arguments["profile_id"] as? String, !profileID.isEmpty {
            guard let profile = try loadSettings().profile(withID: profileID) else {
                throw PresetToolError.unknownProfile(profileID)
            }
            bundleID = profile.bundleID
        } else if let id = arguments["bundle_id"] as? String {
            bundleID = id
        } else {
            throw PresetToolError.invalidShortcutTarget
        }
        guard AppShortcutLookup.isValidBundleID(bundleID) else { throw PresetToolError.invalidShortcutApp }
        return bundleID
    }

    private static func objectSchema(_ field: String? = nil, description: String = "") -> [String: Any] {
        var schema: [String: Any] = ["type": "object", "additionalProperties": false, "properties": [String: Any]()]
        if let field {
            schema["properties"] = [field: ["type": "string", "description": description, "minLength": 1]]
            schema["required"] = [field]
        }
        return schema
    }

    private static func requiredString(_ field: String, in arguments: [String: Any]) throws -> String {
        guard arguments.count == 1, let value = arguments[field] as? String, !value.isEmpty else {
            throw PresetToolError.requiredString(field)
        }
        return value
    }

    private static func schemaExample() throws -> [String: Any] {
        var bindings = DeviceBindings()
        bindings[.button(3)] = BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: UInt16(kVK_Space)))
        let clockwiseJog = ShuttleCombination(buttons: [1], wheel: .jog(1))
        bindings.combinations = [
            clockwiseJog: BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: UInt16(kVK_RightArrow))),
        ]
        bindings.inheritsCombinations = false
        let profile = AppProfile(id: "com.example.editor", name: "Example Editor", devices: [ShuttleModel.express.rawValue: bindings])
        let backup = try SettingsFormat.native.encode(MappingSettings(profiles: [profile]))
        return [
            "description": "On ShuttleXpress, Button 3 sends Space. Holding Button 1 and turning the jog clockwise sends Right Arrow.",
            "backup": try JSONSerialization.jsonObject(with: backup.data),
        ]
    }

    private static func readBackup(_ arguments: [String: Any], nativeOnly: Bool) throws -> (SettingsFormat, LegacyImport) {
        let path = try requiredString("path", in: arguments)
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { throw PresetToolError.invalidPath }
        let url = URL(fileURLWithPath: path)
        let format = try SettingsFormat(url: url)
        guard !nativeOnly || format == .native else { throw PresetToolError.nativeBackupRequired }

        // Opening nonblocking allows us to reject a named pipe even when nobody has it open to write.
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw PresetToolError.unreadableFile }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw PresetToolError.unreadableFile
        }
        return (format, try format.decode(file.readToEnd() ?? Data()))
    }

    private static func presetExport(_ id: String, from settings: MappingSettings) -> MappingSettings {
        var pending = [id]
        var profiles: [String: AppProfile] = [:]
        var macroIDs: Set<String> = []

        func enqueueTarget(_ action: BindingAction) {
            guard action.kind == .switchProfile, let target = action.profileTarget, !target.isEmpty else { return }
            pending.append(target)
        }

        while let id = pending.popLast() {
            guard let source = settings.profile(withID: id), profiles[source.id] == nil else { continue }
            // Reuse the Settings export for the effective combination snapshot and referenced macros.
            let export = settings.profileExportSettings(source.id, includeCombinationDependencies: false)
            guard let profile = export.profiles.first else { continue }
            profiles[profile.id] = profile
            for (modelID, bindings) in profile.devices {
                if let model = ShuttleModel(rawValue: modelID) {
                    for control in ShuttleControl.standard(for: model) + bindings.assignedTransitions {
                        enqueueTarget(bindings[control])
                    }
                }
                for action in (bindings.combinations ?? [:]).values { enqueueTarget(action) }
            }
            for macro in export.macros ?? [] where macroIDs.insert(macro.id).inserted {
                for step in macro.groups.joined() { enqueueTarget(step.action) }
            }
        }

        return MappingSettings(profiles: settings.profiles.compactMap { profiles[$0.id] },
                               macros: settings.macros?.filter { macroIDs.contains($0.id) })
    }

    private static func preview(_ backup: LegacyImport, format: SettingsFormat, current: MappingSettings) -> [String: Any] {
        let merge = SettingsMerge(current: current, incoming: backup.settings)
        let profileChanges = merge.settings.profiles.compactMap { profile -> [String: Any]? in
            let previous = current.profile(withID: profile.id)
            guard previous != profile else { return nil }
            var change: [String: Any] = [
                "id": profile.id,
                "name": profile.name,
                "change": previous == nil ? "added" : "updated",
                "model_changes": modelChanges(from: previous?.devices ?? [:], to: profile.devices),
            ]
            if let previous, previous.bundleID != profile.bundleID {
                change["bundle_id_change"] = ["from": previous.bundleID, "to": profile.bundleID]
            }
            if let previous, previous.isAutomaticDefault != profile.isAutomaticDefault {
                change["automatic_default_change"] = [
                    "from": previous.isAutomaticDefault == true, "to": profile.isAutomaticDefault == true,
                ]
            }
            return change
        }
        let previousMacros = Dictionary((current.macros ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let macroChanges = (merge.settings.macros ?? []).compactMap { macro -> [String: String]? in
            let previous = previousMacros[macro.id]
            guard previous != macro else { return nil }
            return ["id": macro.id, "name": macro.name, "change": previous == nil ? "added" : "updated"]
        }
        return [
            "format": format.rawValue,
            "omitted_count": backup.omitted,
            "profile_count": merge.profileCount,
            "default_count": merge.defaultCount,
            "macro_count": merge.macroCount,
            "replacement_count": merge.replacementCount,
            "profile_changes": profileChanges,
            "default_changes": modelChanges(from: current.defaults, to: merge.settings.defaults),
            "macro_changes": macroChanges,
        ]
    }

    private static func modelChanges(from current: [String: DeviceBindings], to merged: [String: DeviceBindings]) -> [[String: String]] {
        merged.keys.sorted().compactMap { model in
            let previous = current[model]
            guard previous != merged[model] else { return nil }
            return ["model": model, "change": previous == nil ? "added" : "updated"]
        }
    }
}

private enum PresetToolError: LocalizedError {
    case unexpectedArguments
    case requiredString(String)
    case unknownProfile(String)
    case invalidPath
    case unreadableFile
    case nativeBackupRequired
    case invalidShortcutLookup
    case invalidShortcutSearch
    case invalidShortcutTarget
    case invalidShortcutApp
    case invalidStartingPoint
    case invalidStartingModels

    var errorDescription: String? {
        switch self {
        case .unexpectedArguments: "This tool does not take arguments."
        case .requiredString(let name): "Supply a nonempty \(name) string as the only argument."
        case .unknownProfile(let id): "No saved preset has the profile ID \(id)."
        case .invalidPath: "Supply an absolute path to a local backup file."
        case .unreadableFile: "The backup path must refer to a readable regular file."
        case .nativeBackupRequired: "Supply a native .contourshuttle backup."
        case .invalidShortcutLookup: "Supply a command query and either profile_id or bundle_id."
        case .invalidShortcutSearch: "Supply one to eight shortcut search terms and either profile_id or bundle_id."
        case .invalidShortcutTarget: "Supply either a saved profile_id or a valid app bundle_id."
        case .invalidShortcutApp: "The lookup needs a valid macOS app bundle identifier."
        case .invalidStartingPoint: "Supply starting_point as blank or all_applications."
        case .invalidStartingModels: "Supply a nonempty list of unique Shuttle model IDs."
        }
    }
}
