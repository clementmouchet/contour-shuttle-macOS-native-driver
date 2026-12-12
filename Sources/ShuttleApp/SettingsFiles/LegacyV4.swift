import AppKit
import CoreGraphics
import Foundation

enum LegacyV4 {
    private struct Archive: Codable {
        struct Settings: Codable {
            let version: Int
            let apps: [Profile]
        }

        let settings: Settings
    }

    private struct Profile: Codable {
        var category: String?
        var uid: Int?
        var active: Bool?
        var devices: [String: Device]
        var versMax: Int?
        var preset: Bool?
        var signature: String?
        var execName: String?
        var bundleID: String?
        var bundleName: String?
        var versMin: Int?
        var displayName: String?
    }

    private struct Device: Codable {
        var address: Int? = 0
        let actions: [String: Action]
    }

    private struct Action: Codable {
        let cmd: Int
        var key: Int?
        var mod: Int?
        var delay: Int?
        var note: String?
        var data: String?
        var repeatCount: Int?
        var macro: [[Action]]?

        enum CodingKeys: String, CodingKey {
            case cmd, key, mod, delay, note, data, macro
            case repeatCount = "repeat"
        }

        init(cmd: Int, key: Int? = nil, mod: Int? = nil, delay: Int? = nil, note: String? = nil,
             data: String? = nil, repeatCount: Int? = nil, macro: [[Action]]? = nil) {
            self.cmd = cmd
            self.key = key
            self.mod = mod
            self.delay = delay
            self.note = note
            self.data = data
            self.repeatCount = repeatCount
            self.macro = macro
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            cmd = try values.decode(Int.self, forKey: .cmd)
            key = try values.decodeIfPresent(Int.self, forKey: .key)
            mod = try values.decodeIfPresent(Int.self, forKey: .mod)
            delay = try values.decodeIfPresent(Int.self, forKey: .delay)
            note = try values.decodeIfPresent(String.self, forKey: .note)
            // Older commands have heterogeneous payloads. A single unsupported
            // action must not prevent importing the other controls in its profile.
            data = try? values.decode(String.self, forKey: .data)
            repeatCount = try? values.decode(Int.self, forKey: .repeatCount)
            macro = try? values.decode([[Action]].self, forKey: .macro)
        }
    }

    // The v4 driver lists these command IDs in ActionNames.strings.
    private static let scrollActions: [Int: ScrollDirection] = [
        16: .up, 17: .down, 18: .left, 19: .right,
    ]
    private static let mouseActions: [Int: MouseAction] = [
        24: .leftClick, 25: .rightClick, 26: .doubleClick, 27: .tripleClick, 28: .clickLock,
        29: .middleClick, 30: .fourthClick, 31: .fifthClick,
    ]
    private static let systemActions: [Int: SystemAction] = [
        64: .volumeUp, 65: .volumeDown, 66: .mute, 67: .brightnessUp, 68: .brightnessDown, 69: .eject,
    ]
    private static let modifierFlags: [(carbon: Int, event: CGEventFlags)] = [
        (0x0100, .maskCommand),
        (0x0200, .maskShift),
        (0x0800, .maskAlternate),
        (0x1000, .maskControl),
    ]
    private static let carbonMask = modifierFlags.reduce(0) { $0 | $1.carbon }
    private static let holdDelay = 32_766
    private static let shuttleScrollMode = 6

    static func decode(_ data: Data) throws -> LegacyImport {
        guard let archive = try? PropertyListDecoder().decode(Archive.self, from: data),
              archive.settings.version == 3 else { throw SettingsFileError.invalidFormat }

        var result = LegacyImport(settings: MappingSettings())
        var macros: [VendorMacro] = []
        for profile in archive.settings.apps where profile.active != false {
            let bundleID = profile.bundleID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let label = [profile.displayName, profile.bundleName, profile.execName]
                .compactMap { $0 }.first { !$0.isEmpty } ?? bundleID
            let isGlobal = bundleID == "*" || (bundleID.isEmpty && (
                profile.category == "Global Settings" || label == "Global Settings" || label == "All Applications"
            ))
            guard isGlobal || !bundleID.isEmpty else {
                result.omitted += 1
                continue
            }

            let matchingProfiles = result.settings.profiles.filter {
                $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame
            }
            let matchingName = matchingProfiles.first { $0.name == label }
            let profileID: String
            if isGlobal {
                profileID = "global"
            } else if let matchingName {
                profileID = matchingName.id
            } else if matchingProfiles.isEmpty {
                profileID = bundleID
            } else {
                let tag = profile.uid.map(String.init) ?? label
                profileID = "v4:\(bundleID.lowercased()):\(tag)"
            }

            var devices: [ShuttleModel.RawValue: DeviceBindings] = [:]
            for model in ShuttleModel.allCases {
                guard let device = profile.devices[deviceID(for: model)] else { continue }
                devices[model.rawValue] = decode(
                    device, for: model, profileID: profileID, macros: &macros, omitted: &result.omitted
                )
            }
            guard !devices.isEmpty else { continue }
            if isGlobal {
                result.settings.defaults.merge(devices) { _, imported in imported }
            } else if let index = result.settings.profiles.firstIndex(where: { $0.id == profileID }) {
                let existing = result.settings.profiles[index].devices
                result.omitted += devices.keys.filter { existing[$0] != nil }.count
                result.settings.profiles[index].devices.merge(devices) { current, _ in current }
            } else {
                result.settings.profiles.append(AppProfile(
                    id: profileID, name: label, devices: devices,
                    targetBundleID: profileID == bundleID ? nil : bundleID
                ))
            }
        }
        result.settings.macros = macros.isEmpty ? nil : macros
        guard !result.settings.defaults.isEmpty || !result.settings.profiles.isEmpty else {
            throw SettingsFileError.noSupportedMappings
        }
        return result
    }

    static func encode(_ settings: MappingSettings) throws -> LegacyExport {
        var profiles: [Profile] = []
        let macros = settings.macros ?? []
        let referencedMacroIDs = settings.referencedMacroIDs
        var omitted = macros.filter { !referencedMacroIDs.contains($0.id) }.count
        if !settings.defaults.isEmpty {
            profiles.append(encodeProfile(id: "", bundleID: "", name: "All Applications", devices: settings.defaults,
                                          macros: macros, omitted: &omitted))
        }
        for profile in settings.profiles {
            guard !profile.bundleID.isEmpty else {
                omitted += profile.devices.count
                continue
            }
            profiles.append(encodeProfile(id: profile.id, bundleID: profile.bundleID, name: profile.name,
                                          devices: profile.devices, macros: macros, omitted: &omitted))
        }
        guard !profiles.isEmpty else { throw SettingsFileError.noSupportedMappings }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let archive = Archive(settings: .init(version: 3, apps: profiles))
        return LegacyExport(data: try encoder.encode(archive), omitted: omitted)
    }

    private static func deviceID(for model: ShuttleModel) -> String {
        switch model {
        case .express: "xp"
        case .proV2: "sp2"
        case .proV1: "sp"
        }
    }

    private static func controls(for model: ShuttleModel) -> [(id: Int, control: ShuttleControl)] {
        let firstButton = model == .express ? 64 : 60
        var entries: [(Int, ShuttleControl)] = [(0, .jog(-1)), (1, .jog(1)), (12, .shuttle(0))]
        entries.append(contentsOf: (0..<model.buttonCount).map { (firstButton + $0, .button($0 + 1)) })
        // Visit zones outward from center to resolve Same as Lower Value.
        for level in 1...7 {
            entries.append((12 - level, .shuttle(-level)))
            entries.append((12 + level, .shuttle(level)))
        }
        for source in -7..<7 {
            entries.append((source + 32, .shuttleTransition(from: source, to: source + 1)))
            entries.append((49 - source, .shuttleTransition(from: source + 1, to: source)))
        }
        return entries
    }

    private static func slot(_ index: Int) -> String {
        index < 10 ? "0\(index)" : String(index)
    }

    private static func decode(_ device: Device, for model: ShuttleModel, profileID: String,
                               macros: inout [VendorMacro], omitted: inout Int) -> DeviceBindings {
        var actions = device.actions
        let scrollWheel = actions["02"]?.cmd == shuttleScrollMode
        if scrollWheel { actions.removeValue(forKey: "02") }
        var bindings = DeviceBindings()
        for (id, control) in controls(for: model) {
            let entry = actions.removeValue(forKey: slot(id))
            if scrollWheel, case .shuttle(let position) = control, position != 0 {
                var wheel = BindingAction.shuttleScroll(direction: position < 0 ? .up : .down)
                wheel.note = entry?.note
                bindings[control] = wheel
                continue
            }
            guard let entry else { continue }
            if entry.cmd == 1, case let .shuttle(position) = control, position != 0 {
                var inherited = bindings[.shuttle(position - position.signum())]
                inherited.note = entry.note ?? inherited.note
                bindings[control] = inherited
                continue
            }
            if entry.cmd == 3 {
                let macroID = "v4:\(profileID):\(model.rawValue):\(id)"
                var action = BindingAction(note: entry.note)
                if let groups = decodeMacro(entry, at: control, omitted: &omitted) {
                    action.kind = .macro
                    action.macroID = macroID
                    action.repeatsWhileHeld = false
                    if !macros.contains(where: { $0.id == macroID }) {
                        macros.append(VendorMacro(id: macroID, name: entry.note ?? control.legacyTitle, groups: groups))
                    }
                }
                bindings[control] = action
            } else {
                bindings[control] = decode(entry, at: control, omitted: &omitted)
            }
        }
        omitted += actions.values.filter { $0.cmd != 0 }.count
        return bindings
    }

    private static func decode(_ entry: Action, at control: ShuttleControl, omitted: inout Int) -> BindingAction {
        var action = BindingAction()
        action.note = entry.note
        guard entry.cmd != 0 else { return action }
        if entry.cmd == 8, entry.key == 255, (entry.mod ?? 0) == 0 { return action }
        let modifiers = entry.mod ?? 0
        let flags = modifierFlags.reduce(into: CGEventFlags()) { flags, mapping in
            if modifiers & mapping.carbon != 0 { flags.insert(mapping.event) }
        }

        switch entry.cmd {
        case 2:
            action.kind = .switchProfile
        case 8:
            if let key = entry.key, (0...127).contains(key) {
                action.kind = .shortcut
                action.shortcut = Shortcut(keyCode: UInt16(key), modifiers: flags.rawValue)
            }
        case 9:
            if !flags.isEmpty {
                action.kind = .modifier
                action.modifierFlags = flags.rawValue
            }
        case 10, 11:
            if let path = applicationPath(from: entry.data) {
                action.kind = .openApplication
                action.applicationPath = path
            }
        case 13, 15:
            if let value = entry.data, !value.isEmpty {
                action.kind = .typeText
                action.text = value
            }
        case let cmd where scrollActions[cmd] != nil:
            action.kind = .scroll
            action.scrollDirection = scrollActions[cmd] ?? .down
            action.scrollLines = max(entry.repeatCount ?? 1, 1)
            if !flags.isEmpty { action.modifierFlags = flags.rawValue }
        case let cmd where mouseActions[cmd] != nil:
            action.kind = .mouse
            action.mouseAction = mouseActions[cmd]
            if !flags.isEmpty { action.modifierFlags = flags.rawValue }
        case let cmd where systemActions[cmd] != nil:
            action.kind = .system
            action.systemAction = systemActions[cmd]
        default:
            break
        }
        guard action.kind != .none else {
            omitted += 1
            return action
        }

        action.repeatsWhileHeld = false
        let delay = entry.delay ?? 0
        if delay == holdDelay, control.supportsHold, [.shortcut, .scroll].contains(action.kind) {
            action.legacyRepeatCount = -1
            action.repeatsWhileHeld = true
        } else if action.canRepeat, control.supportsHold, delay > 0, delay < holdDelay {
            action.repeatsWhileHeld = true
            action.repeatIntervalMilliseconds = delay
        } else if delay >= holdDelay {
            omitted += 1
        }
        if modifiers & ~carbonMask != 0 { omitted += 1 }
        return action
    }

    private static func applicationPath(from payload: String?) -> String? {
        guard let payload, !payload.isEmpty else { return nil }
        let path = (payload as NSString).expandingTildeInPath
        let url = URL(string: payload).flatMap { $0.isFileURL ? $0 : nil }
            ?? (path.hasPrefix("/") ? URL(fileURLWithPath: path) : nil)
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: payload)
        guard let url, url.isFileURL, url.pathExtension.lowercased() == "app" else { return nil }
        return url.path
    }

    private static func decodeMacro(_ entry: Action, at control: ShuttleControl,
                                    omitted: inout Int) -> [[MacroStep]]? {
        guard let rows = entry.macro, !rows.isEmpty else {
            omitted += 1
            return nil
        }
        var groups: [[MacroStep]] = []
        for row in rows {
            var steps: [MacroStep] = []
            for source in row {
                let delay = source.delay.flatMap { $0 > 0 ? $0 : nil }
                if source.cmd == 0, delay == nil { continue }
                guard [8, 15].contains(source.cmd) else {
                    omitted += 1
                    return nil
                }
                var step = source
                step.delay = nil
                var omittedStep = 0
                let action = decode(step, at: control, omitted: &omittedStep)
                // A partial macro may cause a different operation in the target app.
                guard action.isAssigned, omittedStep == 0 else {
                    omitted += 1
                    return nil
                }
                steps.append(MacroStep(action: action, delayMilliseconds: delay))
            }
            groups.append(steps)
        }
        guard groups.contains(where: { !$0.isEmpty }) else {
            omitted += 1
            return nil
        }
        return groups
    }

    private static func encodeMacro(_ macro: VendorMacro, at control: ShuttleControl) -> [[Action]]? {
        var groups: [[Action]] = []
        for group in macro.groups {
            var steps: [Action] = []
            for step in group {
                let action = step.action
                if action.kind == .none, (step.delayMilliseconds ?? 0) == 0 { continue }
                guard [.shortcut, .typeText].contains(action.kind), (action.legacyRepeatCount ?? 1) == 1 else {
                    return nil
                }
                var omittedStep = 0
                var encoded = encode(action, at: control, macros: [], omitted: &omittedStep)
                guard encoded.cmd != 0, omittedStep == 0 else { return nil }
                encoded.delay = step.delayMilliseconds ?? 0
                encoded.key = encoded.key ?? 65_535
                encoded.mod = encoded.mod ?? 0
                encoded.data = encoded.data ?? ""
                steps.append(encoded)
            }
            groups.append(steps)
        }
        return groups.contains(where: { !$0.isEmpty }) ? groups : nil
    }

    private static func encodeProfile(
        id: String, bundleID: String, name: String, devices: [ShuttleModel.RawValue: DeviceBindings],
        macros: [VendorMacro], omitted: inout Int
    ) -> Profile {
        var records: [String: Device] = [:]
        for model in ShuttleModel.allCases {
            guard let bindings = devices[model.rawValue] else { continue }
            let scrollWheel = canEncodeScrollWheel(bindings)
            var actions = ["02": Action(cmd: scrollWheel ? shuttleScrollMode : 0), "03": Action(cmd: 0)]
            for (index, control) in controls(for: model) {
                let binding = bindings[control]
                if scrollWheel, case .shuttle(let position) = control, position != 0 {
                    actions[slot(index)] = Action(cmd: 0, note: binding.note)
                } else {
                    if binding.shuttleScrollSpeed(for: control) != nil { omitted += 1 }
                    actions[slot(index)] = encode(binding, at: control, macros: macros, omitted: &omitted)
                }
            }
            omitted += bindings.assignedTransitions.filter {
                guard case let .shuttleTransition(from, to) = $0 else { return false }
                return abs(from - to) != 1
            }.count
            records[deviceID(for: model)] = Device(actions: actions)
        }

        let application = bundleID.isEmpty ? nil : NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let bundle = application.flatMap(Bundle.init(url:))
        let creator = bundle?.object(forInfoDictionaryKey: "CFBundleSignature") as? String
        let bundleName = bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
        let hash = id.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
        let alternatePrefix = "v4:\(bundleID.lowercased()):"
        let legacyUID = id.hasPrefix(alternatePrefix) ? Int(id.dropFirst(alternatePrefix.count)) : nil
        let uid = legacyUID ?? Int((hash & 0x3FFF_FFFF) | 0x1000_0000)
        return Profile(
            category: bundleID.isEmpty ? "Global Settings" : "User", uid: bundleID.isEmpty ? 1 : uid, active: true,
            devices: records, versMax: 0, preset: false, signature: creator ?? "????",
            execName: bundle?.executableURL?.lastPathComponent ?? name,
            bundleID: bundleID, bundleName: bundleName ?? name, versMin: 0, displayName: name
        )
    }

    private static func canEncodeScrollWheel(_ bindings: DeviceBindings) -> Bool {
        guard !bindings[.shuttle(0)].isAssigned else { return false }
        return (-7...7).filter { $0 != 0 }.allSatisfy { position in
            var binding = bindings[.shuttle(position)]
            binding.note = nil
            return binding == BindingAction.shuttleScroll(direction: position < 0 ? .up : .down)
        }
    }

    private static func encode(_ action: BindingAction, at control: ShuttleControl, macros: [VendorMacro],
                               omitted: inout Int) -> Action {
        guard action.isAssigned else { return Action(cmd: 0, note: action.note) }
        let flags = CGEventFlags(rawValue: action.shortcut?.modifiers ?? action.modifierFlags ?? 0)
        let modifiers = modifierFlags.reduce(0) { value, mapping in
            flags.contains(mapping.event) ? value | mapping.carbon : value
        }
        let delay: Int?
        if action.repeatsWhileHeld, action.legacyRepeatCount == -1, control.supportsHold,
           [.shortcut, .scroll].contains(action.kind) {
            delay = holdDelay
        } else if let repeatInterval = action.repeatInterval(for: control) {
            let interval = max(repeatInterval, 1)
            if interval >= holdDelay { omitted += 1 }
            delay = min(interval, holdDelay - 1)
        } else {
            delay = nil
        }

        switch action.kind {
        case .none:
            break
        case .shortcut:
            if let shortcut = action.shortcut, shortcut.keyCode <= 127 {
                return Action(cmd: 8, key: Int(shortcut.keyCode), mod: modifiers, delay: delay, note: action.note)
            }
        case .switchProfile:
            if action.profileTarget == nil, (action.profileSwitchDirection ?? 1) >= 0 {
                return Action(cmd: 2, note: action.note)
            }
        case .modifier:
            if modifiers != 0 { return Action(cmd: 9, mod: modifiers, note: action.note) }
        case .openApplication:
            if let path = applicationPath(from: action.applicationPath) {
                return Action(cmd: 11, note: action.note, data: path)
            }
        case .openWebsite:
            break
        case .typeText:
            return Action(cmd: 15, note: action.note, data: action.text)
        case .scroll:
            if let cmd = scrollActions.first(where: { $0.value == action.scrollDirection })?.key {
                return Action(cmd: cmd, mod: modifiers == 0 ? nil : modifiers, delay: delay,
                              note: action.note, repeatCount: action.scrollLines)
            }
        case .mouse:
            if let cmd = mouseActions.first(where: { $0.value == action.mouseAction })?.key {
                return Action(cmd: cmd, mod: modifiers, delay: delay, note: action.note)
            }
        case .system:
            if let cmd = systemActions.first(where: { $0.value == action.systemAction })?.key {
                return Action(cmd: cmd, delay: delay, note: action.note)
            }
        case .macro:
            if let macro = macros.first(where: { $0.id == action.macroID }), let groups = encodeMacro(macro, at: control) {
                return Action(cmd: 3, note: action.note ?? macro.name, macro: groups)
            }
        }
        omitted += 1
        return Action(cmd: 0, note: action.note)
    }
}
