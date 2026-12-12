import Foundation

enum PresetFileSchema {
    static let fileFormat: [String: Any] = [
        "extension": ".\(SettingsFormat.native.rawValue)",
        "encoding": "JSON",
        "version": SettingsFormat.nativeVersion,
        "root": "Backup",
        "description": "Standalone presets and full backups use the same envelope. A standalone app preset usually has empty defaults and the intended profiles and their dependencies.",
        "definitions": [
            "Backup": object([
                "version": field("integer", "Native format version.", details: ["const": SettingsFormat.nativeVersion]),
                "mappings": field("object", "Saved mappings.", details: ["ref": "MappingSettings"]),
            ]),
            "MappingSettings": object([
                "defaults": deviceMap("All Applications mappings."),
                "profiles": field("array", "Application presets. Keep their order when editing a backup because it affects automatic selection.",
                                  details: ["items": ["ref": "AppProfile"]]),
                "macros": field("array", "Reusable macros referenced by bindings.", required: false,
                                details: ["items": ["ref": "Macro"]]),
            ]),
            "AppProfile": object([
                "id": field("string", "Stable profile ID. Use IDs unique regardless of case."),
                "name": field("string", "Display name."),
                "targetBundleID": field("string", "Target application's macOS bundle ID. Defaults to the profile ID.", required: false),
                "isAutomaticDefault": field("boolean", "True makes this layout the preferred automatic profile for its app on import. Automatic selection considers only profiles that map the current model.", required: false),
                "devices": deviceMap("Mappings for this preset. An omitted model falls back to its All Applications bindings if this preset is selected."),
            ]),
            "DeviceBindings": object([
                "actions": field("object", "Bindings by standard control key or directed ring transition. An omitted control within an existing device map is unassigned.",
                                 details: ["key_refs": ["models", "controls"], "value_ref": "BindingAction"]),
                "combinations": field("object", "Local bindings keyed by held buttons with an optional wheel input.", required: false,
                                      details: ["key_ref": "combinations", "value_ref": "BindingAction"]),
                "inheritsCombinations": field("boolean", "A profile inherits All Applications combinations unless this is false. See combinations.inheritance for import behavior.", required: false),
            ]),
            "BindingAction": ["type": "object", "fields_ref": "action_fields", "discriminator": "kind", "variants_ref": "actions"],
            "Macro": object([
                "id": field("string", "Stable, case-sensitive macro ID referenced by macroID."),
                "name": field("string", "Display name."),
                "groups": field("array", "Each group contains an ordered sequence. Each invocation advances to the next group for that device, wrapping after the last group.",
                                details: ["items": ["type": "array", "items": ["ref": "MacroStep"]]]),
            ]),
            "MacroStep": object([
                "action": field("object", "An action to perform once the delay elapses. A group with an assigned nested macro cannot run. An unassigned action can be used as a pause.",
                                details: ["ref": "BindingAction"]),
                "delayMilliseconds": field("integer", "Delay before this step. The runtime clamps the delay to 0 through 2147483647 milliseconds.", required: false,
                                            details: ["default": 0]),
            ]),
        ],
        "import_behavior": [
            "A same-ID import replaces ordinary actions for each supplied model, preserves the existing profile name, and can change its target application.",
            "Omitted profiles, model maps, and macros remain in live settings. Supplied macros merge by exact ID.",
            "Include referenced profiles and macros in a portable standalone preset. Validate the native file and preview the merge before applying it.",
        ],
    ]

    static let models: [String: Any] = Dictionary(uniqueKeysWithValues: ShuttleModel.allCases.map { model in
        let buttonKeys = (1...model.buttonCount).map { ShuttleControl.button($0).key }
        return (model.rawValue, [
            "name": model.name,
            "button_count": model.buttonCount,
            "button_keys": buttonKeys,
        ] as [String: Any])
    })

    static let controls: [String: Any] = {
        let standardControls = ShuttleControl.standard(for: .express)
        let jogKeys = standardControls.compactMap { control -> (String, String)? in
            guard case .jog(let direction) = control else { return nil }
            return (control.key, direction < 0 ? "counterclockwise" : "clockwise")
        }
        let zones = standardControls.compactMap { control -> (String, Int)? in
            guard case .shuttle(let position) = control else { return nil }
            return (control.key, position)
        }
        return [
            "button": [
                "description": "Numbered physical button. Buttons support hold actions. See each model's button_keys.",
                "key_template": "button-{number}",
            ],
            "jog": [
                "description": "A detent of the inner wheel. Jog bindings are momentary.",
                "keys": Dictionary(uniqueKeysWithValues: jogKeys),
            ],
            "shuttle_zone": [
                "description": "Outer ring position. Negative is left, positive is right, and zero is Center. Noncenter zones support hold actions. Returning to Center is momentary.",
                "keys": Dictionary(uniqueKeysWithValues: zones),
            ],
            "shuttle_transition": [
                "description": "Momentary movement between two distinct outer ring positions. Order determines direction. If no exact movement binding is assigned, a larger movement can fire the adjacent transitions it crosses.",
                "key_template": "shuttle-transition:{from}:{to}",
                "positions": zones.map(\.1),
                "distinct_endpoints": true,
                "example": ShuttleControl.shuttleTransition(from: -2, to: 0).key,
            ],
        ]
    }()

    static let combinations: [String: Any] = [
        "button_only": [
            "key_template": "{button}+{button}[+{button}…]",
            "minimum_buttons": 2,
            "description": "Fires once on a match.",
        ],
        "held_buttons_with_wheel": [
            "key_template": "{button}[+{button}…]|{wheel_key}",
            "minimum_buttons": 1,
            "wheel_key_types": ["jog", "shuttle_zone", "shuttle_transition"],
            "description": "Uses the matching combination action in place of the regular wheel action for that jog, zone, or transition. A noncenter zone may repeat or scroll smoothly under the same rules as an ordinary zone.",
        ],
        "button_order": "Use unique button numbers for the model in ascending order, separated by +. The held button set must match exactly.",
        "tap_behavior": "A participating button can defer its standalone action until release. A successful combination consumes its participating presses.",
        "examples": [
            "1+5": "Buttons 1 and 5.",
            "1+5|jog-right": "Hold Buttons 1 and 5 and turn the jog clockwise.",
            "14|shuttle--1": "Hold Pro v2 Button 14 and move the ring to Left 1.",
        ],
        "inheritance": [
            "The default for a profile is to inherit All Applications combinations. Its local action wins for the same key. A fully formed kind=none action masks the inherited combination.",
            "To ship an independent snapshot, set inheritsCombinations to false and provide a combinations object with the desired bindings.",
            "On import, omitting both combination fields preserves existing local settings for that device map. An explicit empty combinations object clears the local map, subject to inheritance.",
        ],
    ]

    static func editProposal() throws -> [String: Any] {
        let copyID = UUID(uuidString: "A503A73F-16FE-4CCB-ACD4-2CC604DA0AB8")!
        let sourceID = "com.example.reader"
        let example = PresetEditProposal(operations: [
            .init(kind: .duplicateProfile, profileID: sourceID, name: "Library Browsing", newProfileID: copyID),
            .init(kind: .binding, profileID: copyID.uuidString, model: .proV2,
                  trigger: "button-7", action: ActionKind.shortcut.rawValue, value: "Return", note: "Open selected book"),
        ])
        let profile = field("string", "Existing saved profile ID from list_presets.")
        let name = field("string", "New display name.")
        return [
            "description": "A JSON batch for preparing an approved change to live Shuttle OSS settings.",
            "fields": [
                "version": field("integer", "Edit proposal version.", details: ["const": PresetEditProposal.currentVersion]),
                "operations": field("array", "Operations to review together.", details: ["discriminator": "kind"]),
            ],
            "operations": [
                PresetEditOperation.Kind.renameProfile.rawValue: object([
                    "profileID": profile, "name": name,
                ]),
                PresetEditOperation.Kind.duplicateProfile.rawValue: object([
                    "profileID": profile, "name": name,
                    "newProfileID": field("string", "Fresh UUID for the copy. Use this ID when editing the copy in the same batch.",
                                          details: ["format": "uuid"]),
                ]),
                PresetEditOperation.Kind.binding.rawValue: object([
                    "profileID": field("string", "Target preset ID, including a copy from this proposal. Omit for All Applications.",
                                      required: false),
                    "model": field("string", "Device to modify.", details: ["enum": ShuttleModel.allCases.map(\.rawValue)]),
                    "trigger": field("string", "Destination control or combination key.", details: ["key_refs": ["controls", "combinations"]]),
                    "action": field("string", "Action kind, or a transfer from another control on this model.",
                                    details: ["enum": ActionKind.allCases.map(\.rawValue) + ["copy", "move", "swap"]]),
                    "value": field("string", "Action value. Use a key chord such as Command+L for shortcut, or a source control key for copy, move, or swap.",
                                   required: false),
                    "note": field("string", "Readable action note.", required: false),
                    "repeats": field("boolean", "Whether an action repeats while held where supported.", required: false),
                ]),
            ],
            "example": try JSONSerialization.jsonObject(with: JSONEncoder().encode(example)),
            "apply_workflow": [
                "Save the proposal as JSON and run the bundled shuttle-oss-agent prepare <file> on the Mac with Shuttle OSS.",
                "Review the returned changes. Run shuttle-oss-agent apply <review-id> after approval.",
                "Shuttle OSS applies the batch as one undoable edit.",
            ],
        ]
    }

    private static func field(_ type: String, _ description: String, required: Bool = true,
                              details: [String: Any] = [:]) -> [String: Any] {
        ["type": type, "description": description, "required": required].merging(details) { _, detail in detail }
    }

    private static func object(_ fields: [String: Any]) -> [String: Any] {
        ["type": "object", "fields": fields]
    }

    private static func deviceMap(_ description: String) -> [String: Any] {
        field("object", description, details: ["key_ref": "models", "value_ref": "DeviceBindings"])
    }
}
