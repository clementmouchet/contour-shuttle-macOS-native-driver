import AppKit
import Carbon.HIToolbox

/// Contour Multimedia's version 5 settings export (JSON schema version 1).
enum LegacyV5 {
    static func decode(_ data: Data) throws -> LegacyImport {
        let document: Document
        do {
            document = try JSONDecoder().decode(Document.self, from: data)
        } catch {
            throw SettingsFileError.invalidFormat
        }
        guard document.majorVersion == 1 else { throw SettingsFileError.invalidFormat }

        var result = LegacyImport(settings: MappingSettings())
        var contexts = Set<String>()
        let applications = (document.contexts ?? []).compactMap { context -> Application? in
            guard !context.name.isEmpty, let bundleID = bundleIdentifier(for: context.path),
                  contexts.insert(context.name).inserted else { return nil }
            return Application(name: context.name, bundleID: bundleID)
        }
        let appContexts = Set(applications.map(\.name))
        let macroRecords = document.macros ?? []
        let allMacroIDs = Dictionary(
            macroRecords.filter { !$0.name.isEmpty }.map { ($0.name, macroID($0.name)) },
            uniquingKeysWith: { first, _ in first }
        )
        let profilesByModel = Dictionary(uniqueKeysWithValues: ShuttleModel.allCases.map { model in
            (model, document.profiles.filter { shuttleModel(for: $0) == model })
        })
        let mainProfiles = profilesByModel.values.compactMap { profiles in
            profiles.first { $0.name.caseInsensitiveCompare("default") == .orderedSame } ?? profiles.first
        }
        let preferredContexts = Set(mainProfiles.flatMap { $0.actions.compactMap(\.context) })
        let primaryContexts = Dictionary(
            applications.filter { preferredContexts.contains($0.name) }.map { ($0.bundleID.lowercased(), $0.name) },
            uniquingKeysWith: { _, last in last }
        )
        var macroProfileTargets = Dictionary(
            applications.map { ($0.name.lowercased(), profileID(for: $0, group: nil, primary: primaryContexts)) },
            uniquingKeysWith: { first, _ in first }
        )
        for profile in profilesByModel.values.flatMap({ $0 })
            where profile.name.caseInsensitiveCompare("default") != .orderedSame
                && profile.actions.contains(where: { $0.context?.isEmpty != false }) {
            macroProfileTargets[profile.name.lowercased()] = profileID(forGroup: profile.name)
        }
        let macros = decodeMacros(
            macroRecords, references: ActionReferences(macros: allMacroIDs, profiles: macroProfileTargets),
            omitted: &result.omitted
        )
        let validMacroIDs = Set(macros.map(\.id))
        let macroIDs = allMacroIDs.filter { validMacroIDs.contains($0.value) }
        var profileIndexes: [String: Int] = [:]

        for model in ShuttleModel.allCases {
            let profiles = profilesByModel[model] ?? []
            guard let selectedIndex = profiles.firstIndex(where: { $0.name.caseInsensitiveCompare("default") == .orderedSame })
                ?? profiles.indices.first else { continue }
            let grouped = profiles.map { Dictionary(grouping: $0.actions, by: { $0.context ?? "" }) }
            let groupTargets = Dictionary(
                profiles.enumerated().map { (index, profile) in
                    (profile.name.lowercased(), index == selectedIndex ? "" : profileID(forGroup: profile.name))
                },
                uniquingKeysWith: { first, _ in first }
            )

            for (index, profile) in profiles.enumerated() {
                let groups = grouped[index]
                let groupName = index == selectedIndex ? nil : profile.name
                var profileIDs = groupTargets
                for application in applications {
                    profileIDs[application.name.lowercased()] = profileID(
                        for: application, group: groupName, primary: primaryContexts
                    )
                }
                let references = ActionReferences(macros: macroIDs, profiles: profileIDs)

                if let global = groups[""], let bindings = decodeBindings(
                    global, model: model, settings: profile.settings, references: references, omitted: &result.omitted
                ) {
                    if let groupName {
                        addMappings(
                            id: profileID(forGroup: groupName), name: groupName, bundleID: "", model: model,
                            bindings: bindings, indexes: &profileIndexes, profiles: &result.settings.profiles
                        )
                    } else {
                        result.settings.defaults[model.rawValue] = bindings
                    }
                }
                for application in applications {
                    guard let rows = groups[application.name] else { continue }
                    var scoped = profileIDs
                    for (otherIndex, otherProfile) in profiles.enumerated()
                        where otherIndex != selectedIndex && grouped[otherIndex][application.name] != nil {
                        scoped[otherProfile.name.lowercased()] = profileID(
                            for: application, group: otherProfile.name, primary: primaryContexts
                        )
                    }
                    guard let bindings = decodeBindings(
                        rows, model: model, settings: profile.settings,
                        references: ActionReferences(macros: macroIDs, profiles: scoped), omitted: &result.omitted
                    ) else { continue }
                    let id = profileID(for: application, group: groupName, primary: primaryContexts)
                    let name = groupName.map { "\(application.name) (\($0))" } ?? application.name
                    addMappings(
                        id: id, name: name, bundleID: application.bundleID, model: model,
                        bindings: bindings, indexes: &profileIndexes, profiles: &result.settings.profiles
                    )
                }
                for (name, rows) in groups where !name.isEmpty && !appContexts.contains(name) {
                    result.omitted += configuredRows(rows)
                }
            }
        }
        for profile in document.profiles where shuttleModel(for: profile) == nil {
            result.omitted += configuredRows(profile.actions)
        }

        if !macros.isEmpty { result.settings.macros = macros }
        guard !result.settings.defaults.isEmpty || !result.settings.profiles.isEmpty || !macros.isEmpty else {
            throw SettingsFileError.noSupportedMappings
        }
        return result
    }

    static func encode(_ settings: MappingSettings) throws -> LegacyExport {
        // The v5 configuration samples contain no device record for the original ShuttlePRO.
        let originalKey = ShuttleModel.proV1.rawValue
        let originalBindings = [settings.defaults[originalKey]] + settings.profiles.map { $0.devices[originalKey] }
        var omitted = originalBindings.compactMap { $0 }.reduce(0) { count, bindings in
            let controls = ShuttleControl.standard(for: .proV1) + bindings.assignedTransitions
            return count + controls.filter { bindings[$0].isAssigned || bindings[$0].note?.isEmpty == false }.count
        }
        var contextNames = Set<String>()
        let supportedProfiles = settings.profiles.filter { profile in
            profile.devices[originalKey] == nil || deviceModels.keys.contains { profile.devices[$0.rawValue] != nil }
        }
        let applicationProfiles = supportedProfiles.filter { !$0.bundleID.isEmpty }
        // The last context for a bundle is its automatic mapping.
        let orderedProfiles = applicationProfiles.filter { $0.targetBundleID != nil }
            + applicationProfiles.filter { $0.targetBundleID == nil }
        let applications = orderedProfiles.map { profile in
            let base = profile.name.isEmpty ? profile.id : profile.name
            return (profile, Application(name: uniqueName(base, names: &contextNames), bundleID: profile.bundleID))
        }
        let macros = settings.macros ?? []
        var usedMacroNames: Set<String> = []
        let macroNames = Dictionary(macros.map { ($0.id, uniqueName($0.name, names: &usedMacroNames)) },
                                    uniquingKeysWith: { first, _ in first })
        let profilesByID = Dictionary(applications.map { ($0.0.id, $0.1.name) }, uniquingKeysWith: { first, _ in first })
        var groupNames: Set<String> = ["default"]
        let alternateGroups = supportedProfiles.filter(\.bundleID.isEmpty).map {
            ($0, uniqueName($0.name, names: &groupNames))
        }

        let profiles = ShuttleModel.allCases.flatMap { model -> [Profile] in
            guard let deviceModel = deviceModels[model] else { return [] }
            let profileName = "Profile##shuttle#\(deviceModel)#default"
            var profileTargets = profilesByID
            for (profile, group) in alternateGroups {
                profileTargets[profile.id] = "Profile##shuttle#\(deviceModel)#\(group)"
            }
            let references = ActionReferences(macros: macroNames, profiles: profileTargets)
            var actions: [Action] = []
            if let bindings = settings.defaults[model.rawValue] {
                actions = encodeBindings(
                    bindings, model: model, context: "", profileName: profileName, references: references, omitted: &omitted
                )
            }
            for (profile, application) in applications {
                guard let bindings = profile.devices[model.rawValue] else { continue }
                actions += encodeBindings(
                    bindings, model: model, context: application.name, profileName: profileName,
                    references: references, omitted: &omitted
                )
            }
            var modelProfiles: [Profile] = []
            // Keep the default group explicit when the model has only a manual profile.
            if !actions.isEmpty || alternateGroups.contains(where: { $0.0.devices[model.rawValue] != nil }) {
                modelProfiles.append(encodeProfile(actions, deviceModel: deviceModel, name: "default"))
            }
            for (profile, group) in alternateGroups {
                guard let bindings = profile.devices[model.rawValue] else { continue }
                let actions = encodeBindings(
                    bindings, model: model, context: "", profileName: "Profile##shuttle#\(deviceModel)#\(group)",
                    references: references, omitted: &omitted
                )
                modelProfiles.append(encodeProfile(actions, deviceModel: deviceModel, name: group))
            }
            return modelProfiles
        }
        var macroProfileTargets = profilesByID
        for (profile, group) in alternateGroups { macroProfileTargets[profile.id] = group }
        let macroReferences = ActionReferences(macros: macroNames, profiles: macroProfileTargets)
        let exportedMacros = encodeMacros(macros, references: macroReferences, omitted: &omitted)
        guard !profiles.isEmpty || !exportedMacros.isEmpty else { throw SettingsFileError.noSupportedMappings }

        let document = Document(
            contexts: applications.map { Context(name: $0.1.name, path: $0.1.bundleID) }, comment: "",
            macros: exportedMacros, majorVersion: 1, minorVersion: 1, profiles: profiles
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return LegacyExport(data: try encoder.encode(document), omitted: omitted)
    }

    private static func decodeBindings(
        _ actions: [Action], model: ShuttleModel, settings: DeviceSettings?, references: ActionReferences, omitted: inout Int
    ) -> DeviceBindings? {
        var rows: [ShuttleControl: Action] = [:]
        let blankReturn = !actions.contains { $0.button == "DeviceJogWheelTransition_-1to0" }
            && actions.contains { $0.button == "DeviceJogWheelTransition_1to0" }
        for action in actions {
            guard action.window?.isEmpty != false,
                  let control = control(for: action.button ?? "", model: model, blankReturn: blankReturn) else {
                if action.type != "disabled" { omitted += 1 }
                continue
            }
            if let replaced = rows.updateValue(action, forKey: control), replaced.type != "disabled" {
                omitted += 1
            }
        }
        guard !rows.isEmpty else { return nil }

        // Resolve shuttle inheritance from the center outward so inherited zones
        // use the closest lower-magnitude zone on the same side.
        let wheelPositions = [0] + (1...7).flatMap { [-$0, $0] }
        let controls = rows.keys.filter {
            if case .shuttle = $0 { return false }
            return true
        } + wheelPositions.map { .shuttle($0) }

        var decoded: [ShuttleControl: BindingAction] = [:]
        for control in controls {
            guard let row = rows[control] else { continue }
            if row.type == "same_as_lower_value" {
                guard case .shuttle(let position) = control, position != 0,
                      let inherited = decoded[.shuttle(position - position.signum())] else {
                    omitted += 1
                    decoded[control] = BindingAction()
                    continue
                }
                var action = inherited
                if let comment = row.comment, !comment.isEmpty { action.note = comment }
                decoded[control] = action
            } else {
                if let action = decodeAction(row, control: control, references: references) {
                    decoded[control] = action
                } else {
                    // Keep the slot explicitly empty instead of falling back to a default action.
                    omitted += 1
                    var action = BindingAction()
                    if let comment = row.comment, !comment.isEmpty { action.note = comment }
                    decoded[control] = action
                }
            }
        }

        var bindings = DeviceBindings()
        for (control, action) in decoded {
            bindings[inverted(control, settings: settings)] = action
        }
        return bindings
    }

    private static func decodeAction(_ row: Action, control: ShuttleControl?, references: ActionReferences) -> BindingAction? {
        var action = BindingAction(repeatsWhileHeld: false)
        if let comment = row.comment, !comment.isEmpty { action.note = comment }

        let type = row.type.lowercased()
        let flags = modifiers(in: row)
        switch type {
        case "disabled":
            break
        case "keypress":
            if let name = row.keyCode, let key = key(for: name) {
                action.kind = .shortcut
                let keyFlags = key.shift ? flags.union(.shift) : flags
                action.shortcut = Shortcut(keyCode: key.code, modifiers: UInt64(keyFlags.rawValue))
            } else if isBlank(row.keyCode), !flags.isEmpty {
                action.kind = .modifier
                action.modifierFlags = UInt64(flags.rawValue)
            } else {
                return nil
            }
        case "scroll_up", "scroll_down", "scroll_left", "scroll_right", "scrollleft", "scrollright":
            guard let direction = ScrollDirection(
                rawValue: String(type.dropFirst("scroll".count)).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
            ) else { return nil }
            action.kind = .scroll
            action.scrollDirection = direction
            action.modifierFlags = flags.isEmpty ? nil : UInt64(flags.rawValue)
        case "command", "open_file":
            guard row.commandArgs?.isEmpty != false, let path = validatedApplicationPath(row.command) else { return nil }
            action.kind = .openApplication
            action.applicationPath = path
        case "typetext", "type_text":
            guard let text = row.textToWrite, !text.isEmpty else { return nil }
            action.kind = .typeText
            action.text = text
        case "switch_to_profile", "switch_settings":
            action.kind = .switchProfile
            if let target = row.switchToProfile, !target.isEmpty {
                let name = referenceName(target, prefix: "Profile##")
                action.profileTarget = name.caseInsensitiveCompare("default") == .orderedSame
                    ? "" : references.profiles[name.lowercased()] ?? name
            }
        case "run_macro":
            guard let name = row.macroToRun, !name.isEmpty,
                  let id = references.macros[referenceName(name, prefix: "Macro##")] else { return nil }
            action.kind = .macro
            action.macroID = id
        default:
            if let mouse = mouseActions[type] {
                action.kind = .mouse
                action.mouseAction = mouse
                action.modifierFlags = flags.isEmpty ? nil : UInt64(flags.rawValue)
            } else if let system = systemActions[type] {
                action.kind = .system
                action.systemAction = system
            } else {
                return nil
            }
        }

        guard action.isAssigned else { return action }
        let count = row.repeatCount ?? 1
        let delay = row.repeatDelay ?? 0
        if case .shuttle(let position)? = control, position != 0, action.kind == .scroll,
           count == 1, delay == 0, (row.startDelay ?? 0) == 0 {
            // Factory wheel scrolling is encoded as untimed scroll actions in each zone.
            var wheel = BindingAction.shuttleScroll(direction: action.scrollDirection)
            wheel.modifierFlags = action.modifierFlags
            wheel.note = action.note
            return wheel
        }
        action.legacyRepeatCount = row.repeatCount
        action.legacyRepeatDelay = row.repeatDelay
        action.legacyStartDelay = row.startDelay
        if control?.supportsHold == true {
            action.repeatsWhileHeld = count == -1 || delay > 0 || (row.startDelay == -2)
            if count > 0 && delay > 0 {
                action.repeatIntervalMilliseconds = max(1, delay / count)
            }
        }
        return action
    }

    private static func encodeBindings(
        _ bindings: DeviceBindings, model: ShuttleModel, context: String, profileName: String,
        references: ActionReferences, omitted: inout Int
    ) -> [Action] {
        let controls = ShuttleControl.standard(for: model) + bindings.assignedTransitions
        return controls.map { control in
            encodeAction(
                bindings[control], control: control, context: context, profileName: profileName,
                references: references, omitted: &omitted
            )
        }
    }

    private static func encodeAction(
        _ action: BindingAction, control: ShuttleControl?, context: String, profileName: String,
        references: ActionReferences, omitted: inout Int
    ) -> Action {
        var row = Action(
            type: "disabled", context: context, window: "", command: "", commandArgs: "",
            comment: action.note ?? "", repeatDelay: 0, keyCode: .name(""), macroToRun: "",
            button: control.map(slot(for:)) ?? "", profile: profileName, repeatCount: 1, startDelay: 0,
            switchToProfile: "", textToWrite: "", toggle: !context.isEmpty,
            useAlt: false, useCtrl: false, useShift: false, useSpecial: false
        )
        switch action.kind {
        case .none:
            return row
        case .shortcut:
            guard let shortcut = action.shortcut else { return row }
            guard let name = namesByKeyCode[shortcut.keyCode] else {
                omitted += 1
                return row
            }
            row.type = "keypress"
            row.keyCode = .name(name)
            encodeModifiers(shortcut.modifiers, in: &row)
        case .scroll:
            row.type = "scroll_\(action.scrollDirection.rawValue)"
            encodeModifiers(action.modifierFlags ?? 0, in: &row)
            if let control, action.shuttleScrollSpeed(for: control) != nil {
                if action.scrollLines != BindingAction.shuttleScroll(direction: action.scrollDirection).scrollLines {
                    omitted += 1
                }
                return row
            }
            if action.scrollLines != BindingAction().scrollLines { omitted += 1 }
        case .openApplication:
            guard let path = validatedApplicationPath(action.applicationPath) else { return row }
            row.type = "command"
            row.command = path
        case .mouse:
            guard let mouse = action.mouseAction, let name = mouseNames[mouse] else { return row }
            row.type = name
            encodeModifiers(action.modifierFlags ?? 0, in: &row)
        case .system:
            guard let system = action.systemAction else { return row }
            guard let name = systemNames[system] else {
                omitted += 1
                return row
            }
            row.type = name
        case .typeText:
            guard let text = action.text, !text.isEmpty else { return row }
            row.type = "typetext"
            row.textToWrite = text
        case .modifier:
            guard let flags = action.modifierFlags, flags != 0 else { return row }
            row.type = "keypress"
            encodeModifiers(flags, in: &row)
        case .switchProfile:
            if let id = action.profileTarget {
                row.type = "switch_to_profile"
                if id.isEmpty {
                    row.switchToProfile = "default"
                } else if let target = references.profiles[id] {
                    row.switchToProfile = target
                } else {
                    omitted += 1
                    row.type = "disabled"
                }
            } else {
                row.type = "switch_settings"
                if let direction = action.profileSwitchDirection, direction < 0 { omitted += 1 }
            }
        case .macro:
            guard let id = action.macroID, let name = references.macros[id] else {
                if action.macroID != nil { omitted += 1 }
                return row
            }
            row.type = "run_macro"
            row.macroToRun = name
        }

        row.repeatCount = action.legacyRepeatCount ?? 1
        row.repeatDelay = action.legacyRepeatDelay ?? 0
        row.startDelay = action.legacyStartDelay ?? 0
        if let control, control.supportsHold {
            if action.repeatsWhileHeld, let interval = action.repeatIntervalMilliseconds ?? control.defaultRepeatMilliseconds {
                row.repeatDelay = action.legacyRepeatDelay ?? interval
            } else if control.defaultRepeatMilliseconds != nil, !action.repeatsWhileHeld {
                row.repeatCount = 1
                row.repeatDelay = 0
                if row.startDelay == -2 { row.startDelay = 0 }
                if action.kind == .scroll, row.startDelay == 0 { row.startDelay = -1 }
            }
        }
        return row
    }

    private static func encodeModifiers(_ modifiers: UInt64, in row: inout Action) {
        let flags = NSEvent.ModifierFlags(rawValue: UInt(modifiers))
        row.useAlt = flags.contains(.option)
        row.useShift = flags.contains(.shift)
        row.useCtrl = flags.contains(.control)
        row.useSpecial = flags.contains(.command)
    }

    private static func modifiers(in row: Action) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if row.useCtrl == true { flags.insert(.control) }
        if row.useAlt == true { flags.insert(.option) }
        if row.useShift == true { flags.insert(.shift) }
        if row.useSpecial == true { flags.insert(.command) }
        return flags
    }

    private static func validatedApplicationPath(_ value: String?) -> String? {
        guard let path = value, path.hasPrefix("/"), !path.utf8.contains(0),
              URL(fileURLWithPath: path).pathExtension.lowercased() == "app" else { return nil }
        return path
    }

    private static func isBlank(_ value: KeyValue?) -> Bool {
        switch value {
        case nil: true
        case .name(let name): name.isEmpty
        case .character(let value): value == 0
        }
    }

    private static let mouseActions: [String: MouseAction] = [
        "click": .leftClick, "right_click": .rightClick, "middle_click": .middleClick,
        "fourth_click": .fourthClick, "fifth_click": .fifthClick, "double_click": .doubleClick,
        "triple_click": .tripleClick, "right_double_click": .rightDoubleClick,
        "click_lock": .clickLock, "right_click_lock": .rightClickLock,
    ]

    private static let systemActions: [String: SystemAction] = [
        "volume_up": .volumeUp, "volume_down": .volumeDown, "mute": .mute,
        "brightnessup": .brightnessUp, "brightnessdown": .brightnessDown,
        "play_pause": .playPause, "next_track": .nextTrack, "previous_track": .previousTrack, "eject": .eject,
    ]

    private static let mouseNames = Dictionary(uniqueKeysWithValues: mouseActions.map { ($0.value, $0.key) })
    private static let systemNames: [SystemAction: String] = [
        .volumeUp: "volume_up", .volumeDown: "volume_down", .mute: "mute",
        .brightnessUp: "brightnessup", .brightnessDown: "brightnessdown",
    ]

    private struct ActionReferences {
        let macros: [String: String]
        let profiles: [String: String]
    }

    private static func referenceName(_ value: String, prefix: String) -> String {
        guard value.hasPrefix(prefix) else { return value }
        let fields = value.dropFirst(prefix.count).split(separator: "#", maxSplits: 2, omittingEmptySubsequences: false)
        return fields.count == 3 ? String(fields[2]) : value
    }

    private static func macroID(_ name: String) -> String { "v5-macro:\(name)" }

    private static func decodeMacros(_ records: [Macro], references: ActionReferences, omitted: inout Int) -> [VendorMacro] {
        var identifiers = Set<String>()
        return records.compactMap { record in
            let id = macroID(record.name)
            guard !record.name.isEmpty, !record.groups.isEmpty, !identifiers.contains(id) else {
                omitted += 1
                return nil
            }
            var groups: [[MacroStep]] = []
            for group in record.groups {
                var steps: [MacroStep] = []
                for row in group.actions where row.type.lowercased() != "disabled" {
                    guard let action = decodeAction(row, control: nil, references: references), action.kind != .macro else {
                        // Omitting an individual step can change the meaning of an imported macro.
                        omitted += 1
                        return nil
                    }
                    steps.append(MacroStep(
                        action: action, delayMilliseconds: row.startDelay.flatMap { $0 > 0 ? $0 : nil }
                    ))
                }
                groups.append(steps)
            }
            identifiers.insert(id)
            return VendorMacro(id: id, name: record.name, groups: groups)
        }
    }

    private static func encodeMacros(_ macros: [VendorMacro], references: ActionReferences, omitted: inout Int) -> [Macro] {
        var groupID = 0
        return macros.compactMap { macro in
            guard let name = references.macros[macro.id], !macro.groups.isEmpty else { return nil }
            var groups: [MacroGroup] = []
            for group in macro.groups {
                groupID += 1
                var rows: [Action] = []
                for step in group {
                    guard step.action.kind != .macro else {
                        omitted += 1
                        return nil
                    }
                    var row = encodeAction(
                        step.action, control: nil, context: "", profileName: "", references: references, omitted: &omitted
                    )
                    if step.action.isAssigned && row.type == "disabled" { return nil }
                    if let delay = step.delayMilliseconds { row.startDelay = max(0, delay) }
                    rows.append(row)
                }
                groups.append(MacroGroup(actions: rows, comment: "", deviceModel: "all", deviceType: "all", id: groupID))
            }
            return Macro(name: name, comment: "", deviceModel: "all", deviceType: "all", groups: groups)
        }
    }

    private static func profileID(forGroup group: String) -> String {
        "v5-profile:\(group.lowercased())"
    }

    private static func profileID(for application: Application, group: String?, primary: [String: String]) -> String {
        let bundle = application.bundleID.lowercased()
        if group == nil, primary[bundle] == application.name { return application.bundleID }
        return "v5-context:\(bundle):\(group?.lowercased() ?? ""):\(application.name)"
    }

    private static func addMappings(
        id: String, name: String, bundleID: String, model: ShuttleModel, bindings: DeviceBindings,
        indexes: inout [String: Int], profiles: inout [AppProfile]
    ) {
        if let index = indexes[id] {
            profiles[index].devices[model.rawValue] = bindings
        } else {
            indexes[id] = profiles.count
            profiles.append(AppProfile(
                id: id, name: name, devices: [model.rawValue: bindings], targetBundleID: id == bundleID ? nil : bundleID
            ))
        }
    }

    private static func encodeProfile(_ actions: [Action], deviceModel: String, name: String) -> Profile {
        Profile(
            actions: actions, comment: "", deviceModel: deviceModel, deviceType: "shuttle", name: name,
            settings: DeviceSettings(appSpecificActive: true, comment: "", invertDial: false, invertJog: false)
        )
    }

    private static func uniqueName(_ base: String, names: inout Set<String>) -> String {
        var name = base
        var number = 2
        while !names.insert(name.lowercased()).inserted {
            name = "\(base) (\(number))"
            number += 1
        }
        return name
    }

    private static func control(for slot: String, model: ShuttleModel, blankReturn: Bool) -> ShuttleControl? {
        if slot == "DeviceDialLeft" { return .jog(-1) }
        if slot == "DeviceDialRight" { return .jog(1) }
        // Some v5 exports leave the negative return slot unnamed while retaining
        // the corresponding positive return and, in some contexts, a separate center zone.
        if slot.isEmpty && blankReturn { return .shuttleTransition(from: -1, to: 0) }
        let buttonPrefix = "DeviceButton_"
        if slot.hasPrefix(buttonPrefix), let number = Int(slot.dropFirst(buttonPrefix.count)),
           (1...model.buttonCount).contains(number) { return .button(number) }
        let zonePrefix = "DeviceJogWheelZone"
        if slot.hasPrefix(zonePrefix), let position = Int(slot.dropFirst(zonePrefix.count)),
           (-7...7).contains(position) { return .shuttle(position) }
        let transitionPrefix = "DeviceJogWheelTransition_"
        if slot.hasPrefix(transitionPrefix) {
            let values = slot.dropFirst(transitionPrefix.count).components(separatedBy: "to")
            if values.count == 2, let from = Int(values[0]), let to = Int(values[1]),
               (-7...7).contains(from), (-7...7).contains(to), from != to {
                return .shuttleTransition(from: from, to: to)
            }
        }
        return nil
    }

    private static func slot(for control: ShuttleControl) -> String {
        switch control {
        case .button(let number): "DeviceButton_\(number)"
        case .jog(let direction): direction < 0 ? "DeviceDialLeft" : "DeviceDialRight"
        case .shuttle(let position): "DeviceJogWheelZone\(position)"
        case .shuttleTransition(let from, let to): "DeviceJogWheelTransition_\(from)to\(to)"
        }
    }

    private static func inverted(_ control: ShuttleControl, settings: DeviceSettings?) -> ShuttleControl {
        switch control {
        case .jog(let direction) where settings?.invertDial == true:
            return .jog(-direction)
        case .shuttle(let position) where settings?.invertJog == true:
            return .shuttle(-position)
        case .shuttleTransition(let from, let to) where settings?.invertJog == true:
            return .shuttleTransition(from: -from, to: -to)
        default:
            return control
        }
    }

    private static func bundleIdentifier(for path: String) -> String? {
        if path.hasPrefix("/") {
            return Bundle(url: URL(fileURLWithPath: path))?.bundleIdentifier
        }
        let identifier = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard identifier.contains("."), !identifier.contains("/") else { return nil }
        return identifier
    }

    private static let deviceModels: [ShuttleModel: String] = [
        .express: "shuttlexpress",
        .proV2: "shuttleproV2",
    ]

    private static func shuttleModel(for profile: Profile) -> ShuttleModel? {
        guard profile.deviceType?.lowercased() == "shuttle" || profile.deviceType == nil else { return nil }
        return deviceModels.first { $0.value.caseInsensitiveCompare(profile.deviceModel) == .orderedSame }?.key
    }

    private static func configuredRows(_ rows: [Action]) -> Int {
        rows.filter { $0.type != "disabled" }.count
    }

    private struct Application {
        let name: String
        let bundleID: String
    }

    private struct Document: Codable {
        var contexts: [Context]?
        var comment: String?
        var macros: [Macro]?
        var majorVersion: Int
        var minorVersion: Int?
        var profiles: [Profile]

        enum CodingKeys: String, CodingKey {
            case contexts = "AppContextConfigurations"
            case comment = "Comment"
            case macros = "Macros"
            case majorVersion = "MajorVersion"
            case minorVersion = "MinorVersion"
            case profiles = "ProfilesPreferences"
        }
    }

    private struct Macro: Codable {
        var name: String
        var comment: String?
        var deviceModel: String?
        var deviceType: String?
        var groups: [MacroGroup]

        enum CodingKeys: String, CodingKey {
            case name = "Name"
            case comment = "Comment"
            case deviceModel = "DeviceModel"
            case deviceType = "DeviceType"
            case groups = "MacroGroups"
        }
    }

    private struct MacroGroup: Codable {
        var actions: [Action]
        var comment: String?
        var deviceModel: String?
        var deviceType: String?
        var id: Int?

        enum CodingKeys: String, CodingKey {
            case actions = "Actions"
            case comment = "Comment"
            case deviceModel = "DeviceModel"
            case deviceType = "DeviceType"
            case id = "MacroGroupID"
        }
    }

    private struct Context: Codable {
        var name: String
        var path: String

        enum CodingKeys: String, CodingKey {
            case name = "ConfigName"
            case path = "ProgramContextPath"
        }
    }

    private struct Profile: Codable {
        var actions: [Action]
        var comment: String?
        var deviceModel: String
        var deviceType: String?
        var name: String
        var settings: DeviceSettings?

        enum CodingKeys: String, CodingKey {
            case actions = "Actions"
            case comment = "Comment"
            case deviceModel = "DeviceModel"
            case deviceType = "DeviceType"
            case name = "Name"
            case settings = "Settings"
        }
    }

    private struct DeviceSettings: Codable {
        var appSpecificActive: Bool?
        var comment: String?
        var invertDial: Bool?
        var invertJog: Bool?

        init(appSpecificActive: Bool, comment: String, invertDial: Bool, invertJog: Bool) {
            self.appSpecificActive = appSpecificActive
            self.comment = comment
            self.invertDial = invertDial
            self.invertJog = invertJog
        }

        init(from decoder: Decoder) throws {
            if (try? decoder.unkeyedContainer()) != nil { return }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            appSpecificActive = try container.decodeIfPresent(Bool.self, forKey: .appSpecificActive)
            comment = try container.decodeIfPresent(String.self, forKey: .comment)
            invertDial = try container.decodeIfPresent(Bool.self, forKey: .invertDial)
            invertJog = try container.decodeIfPresent(Bool.self, forKey: .invertJog)
        }

        enum CodingKeys: String, CodingKey {
            case appSpecificActive = "AppSpecificActive"
            case comment = "Comment"
            case invertDial = "InvertScrollDial"
            case invertJog = "InvertScrollJog"
        }
    }

    private struct Action: Codable {
        var type: String
        var context: String?
        var window: String?
        var command: String?
        var commandArgs: String?
        var comment: String?
        var repeatDelay: Int?
        var keyCode: KeyValue?
        var macroToRun: String?
        var button: String?
        var profile: String?
        var repeatCount: Int?
        var startDelay: Int?
        var switchToProfile: String?
        var textToWrite: String?
        var toggle: Bool?
        var useAlt: Bool?
        var useCtrl: Bool?
        var useShift: Bool?
        var useSpecial: Bool?

        enum CodingKeys: String, CodingKey {
            case type = "ActionType"
            case context = "AppContextConfig"
            case window = "AppWindowName"
            case command = "Command"
            case commandArgs = "CommandArgs"
            case comment = "Comment"
            case repeatDelay = "DelayRepeat"
            case keyCode = "KeyCode"
            case macroToRun = "MacroToRun"
            case button = "MouseButton"
            case profile = "Profile"
            case repeatCount = "Repeat"
            case startDelay = "StartDelay"
            case switchToProfile = "SwitchToProfile"
            case textToWrite = "TextToWrite"
            case toggle = "Toggle"
            case useAlt = "UseAlt"
            case useCtrl = "UseCtrl"
            case useShift = "UseShift"
            case useSpecial = "UseSpecial"
        }
    }

    private enum KeyValue: Codable {
        case name(String)
        case character(Int)

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let name = try? container.decode(String.self) {
                self = .name(name)
            } else {
                self = .character(try container.decode(Int.self))
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .name(let name): try container.encode(name)
            case .character(let character): try container.encode(character)
            }
        }
    }

    private static func key(for value: KeyValue) -> (code: UInt16, shift: Bool)? {
        let name: String
        switch value {
        case .name(let token):
            guard token.hasPrefix("KEY_") else { return nil }
            name = String(token.dropFirst(4))
        case .character(let character):
            guard let scalar = UnicodeScalar(character) else { return nil }
            switch character {
            case 8: name = "DELETE"
            case 9: name = "TAB"
            case 10, 13: name = "RETURN"
            case 27: name = "ESCAPE"
            case 32: name = "SPACE"
            case NSDeleteFunctionKey, NSDeleteCharFunctionKey: name = "FORWARDDELETE"
            case NSUpArrowFunctionKey: name = "UP"
            case NSDownArrowFunctionKey: name = "DOWN"
            case NSLeftArrowFunctionKey: name = "LEFT"
            case NSRightArrowFunctionKey: name = "RIGHT"
            case NSHomeFunctionKey: name = "HOME"
            case NSEndFunctionKey: name = "END"
            case NSPageUpFunctionKey: name = "PAGEUP"
            case NSPageDownFunctionKey: name = "PAGEDOWN"
            case NSF1FunctionKey...NSF20FunctionKey: name = "F\(character - NSF1FunctionKey + 1)"
            default: name = String(scalar).uppercased()
            }
        }
        let base = shiftedSymbols[name] ?? name
        guard let code = keyCodesByName[base] else { return nil }
        return (code, base != name)
    }

    private static let shiftedSymbols: [String: String] = [
        "~": "`", "!": "1", "@": "2", "#": "3", "$": "4", "%": "5", "^": "6", "&": "7",
        "*": "8", "(": "9", ")": "0", "_": "-", "+": "=", "{": "[", "}": "]", "|": "\\",
        ":": ";", "\"": "'", "<": ",", ">": ".", "?": "/",
    ]

    private static let keys: [(String, Int)] = [
        ("A", kVK_ANSI_A), ("B", kVK_ANSI_B), ("C", kVK_ANSI_C), ("D", kVK_ANSI_D),
        ("E", kVK_ANSI_E), ("F", kVK_ANSI_F), ("G", kVK_ANSI_G), ("H", kVK_ANSI_H),
        ("I", kVK_ANSI_I), ("J", kVK_ANSI_J), ("K", kVK_ANSI_K), ("L", kVK_ANSI_L),
        ("M", kVK_ANSI_M), ("N", kVK_ANSI_N), ("O", kVK_ANSI_O), ("P", kVK_ANSI_P),
        ("Q", kVK_ANSI_Q), ("R", kVK_ANSI_R), ("S", kVK_ANSI_S), ("T", kVK_ANSI_T),
        ("U", kVK_ANSI_U), ("V", kVK_ANSI_V), ("W", kVK_ANSI_W), ("X", kVK_ANSI_X),
        ("Y", kVK_ANSI_Y), ("Z", kVK_ANSI_Z), ("0", kVK_ANSI_0), ("1", kVK_ANSI_1),
        ("2", kVK_ANSI_2), ("3", kVK_ANSI_3), ("4", kVK_ANSI_4), ("5", kVK_ANSI_5),
        ("6", kVK_ANSI_6), ("7", kVK_ANSI_7), ("8", kVK_ANSI_8), ("9", kVK_ANSI_9),
        ("-", kVK_ANSI_Minus), ("=", kVK_ANSI_Equal), ("[", kVK_ANSI_LeftBracket),
        ("]", kVK_ANSI_RightBracket), ("\\", kVK_ANSI_Backslash), (";", kVK_ANSI_Semicolon),
        ("'", kVK_ANSI_Quote), (",", kVK_ANSI_Comma), (".", kVK_ANSI_Period),
        ("/", kVK_ANSI_Slash), ("`", kVK_ANSI_Grave),
        ("LEFT", kVK_LeftArrow), ("RIGHT", kVK_RightArrow), ("UP", kVK_UpArrow), ("DOWN", kVK_DownArrow),
        ("PAGEUP", kVK_PageUp), ("PAGEDOWN", kVK_PageDown), ("HOME", kVK_Home), ("END", kVK_End),
        ("DELETE", kVK_Delete), ("FORWARDDELETE", kVK_ForwardDelete), ("ESCAPE", kVK_Escape),
        ("RETURN", kVK_Return), ("ENTER", kVK_ANSI_KeypadEnter), ("SPACE", kVK_Space), ("TAB", kVK_Tab),
        ("F1", kVK_F1), ("F2", kVK_F2), ("F3", kVK_F3), ("F4", kVK_F4), ("F5", kVK_F5),
        ("F6", kVK_F6), ("F7", kVK_F7), ("F8", kVK_F8), ("F9", kVK_F9), ("F10", kVK_F10),
        ("F11", kVK_F11), ("F12", kVK_F12), ("F13", kVK_F13), ("F14", kVK_F14), ("F15", kVK_F15),
        ("F16", kVK_F16), ("F17", kVK_F17), ("F18", kVK_F18), ("F19", kVK_F19), ("F20", kVK_F20),
    ]

    private static let keyCodesByName = Dictionary(uniqueKeysWithValues: keys.map { ($0.0, UInt16($0.1)) })
    private static let namesByKeyCode = Dictionary(uniqueKeysWithValues: keys.map { (UInt16($0.1), "KEY_\($0.0)") })
}
