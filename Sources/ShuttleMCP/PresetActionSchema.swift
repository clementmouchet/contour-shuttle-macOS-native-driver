import Carbon.HIToolbox

enum PresetActionSchema {
    private typealias Field = [String: Any]

    static var commonFields: [String: Any] {
        [
            "kind": field("string", "The action to perform. See actions for the payload fields for each value.",
                          required: true, details: ["enum": rawValues(ActionKind.self)]),
            "scrollDirection": field("string", "Scroll axis and direction. Supply down when the action does not scroll.",
                                     required: true, details: ["enum": rawValues(ScrollDirection.self), "example": "down"]),
            "scrollLines": field("integer", "Lines per discrete scroll event, clamped to 1 through 200 by the driver. Supply 3 when the action does not scroll.",
                                 required: true, details: ["effective_range": [1, 200], "example": 3]),
            "repeatsWhileHeld": field("boolean", "Set false for once only. Set true with repeatIntervalMilliseconds to repeat an eligible action on a button or noncenter ring zone. Without a custom interval, the ring zone has a built-in interval. Button-only combinations, jog clicks, ring Center, and directed transitions have no timed repeat.",
                                       required: true, details: ["example": false]),
            "note": field("string", "Optional description shown in Settings."),
            "repeatIntervalMilliseconds": field("integer", "Positive custom repeat interval in milliseconds. The driver runs timers at intervals of at least 8 ms. Omit for the ring zone interval, smooth scrolling, or Hold Key Down.",
                                                 details: ["recommended_minimum": 1, "effective_minimum": 8]),
            "legacyRepeatCount": field("integer", "Preserve this Contour timing field when editing an existing action. Set -1 with kind shortcut and repeatsWhileHeld true for Hold Key Down on a button or noncenter ring zone. A macro step with a repeatable action uses positive counts as its number of executions (default 1)."),
            "legacyRepeatDelay": field("integer", "Preserved Contour repeat delay. Macro playback divides it by the repeat count to get the delay in milliseconds between repetitions."),
            "legacyStartDelay": field("integer", "Preserved Contour start delay for export. Native macro steps use delayMilliseconds."),
        ]
    }

    static var actions: [String: Any] {
        Dictionary(uniqueKeysWithValues: ActionKind.allCases.map { kind in
            (kind.rawValue, action(kind))
        })
    }

    private static func action(_ kind: ActionKind) -> [String: Any] {
        let description: String
        let fields: [String: Field]
        switch kind {
        case .none:
            description = "Leave a control unassigned. In a profile's combinations map, use this to mask the same inherited combination."
            fields = [:]
        case .shortcut:
            description = "Send a macOS keyboard shortcut. Look up application-specific shortcuts and verify the keyboard layout when choosing the virtual key code."
            fields = ["shortcut": field("object", "Keystroke to send.", requiredForEffect: true, details: ["fields": [
                "keyCode": keyCodeField,
                "modifiers": modifierField("Bitmask of modifier keys to include with the keystroke. Use 0 for no modifiers.", required: true),
                "keyLabel": field("string", "Display label for the key in Settings.", required: true, details: ["example": "Space"]),
            ]])]
        case .scroll:
            description = "Scroll up, down, left, or right using scrollDirection and scrollLines. A noncenter ring zone also supports continuous pixel scrolling."
            fields = [
                "smoothShuttleScroll": field("boolean", "Set true for continuous scrolling on noncenter ring zones, including held-button ring-zone combinations. Set repeatsWhileHeld true and omit repeatIntervalMilliseconds. Speed increases with distance from Center. The driver uses pixels instead of scrollLines in this mode."),
                "modifierFlags": modifierField("Optional modifiers to include with the scroll event."),
            ]
        case .openApplication:
            description = "Open a macOS application bundle."
            fields = ["applicationPath": field("string", "Absolute local path to an installed .app bundle, including the .app extension.",
                                              requiredForEffect: true, details: ["example": "/System/Applications/Calculator.app"])]
        case .openWebsite:
            description = "Open a URL in the system's default handler."
            fields = ["websiteAddress": field("string", "Absolute HTTP or HTTPS URL with a hostname.", requiredForEffect: true,
                                             details: ["schemes": ["http", "https"], "example": "https://example.com/"])]
        case .mouse:
            description = "Click at the pointer or toggle a mouse-button hold. Click locks do not repeat."
            fields = [
                "mouseAction": field("string", "Mouse event to send.", requiredForEffect: true, details: [
                    "enum": rawValues(MouseAction.self),
                    "repeatable_values": MouseAction.allCases.filter { BindingAction(kind: .mouse, mouseAction: $0).canRepeat }.map(\.rawValue),
                ]),
                "modifierFlags": modifierField("Optional modifiers to include with the mouse event."),
            ]
        case .system:
            description = "Perform a macOS media, display, desktop, session, power, or audio control. The energyMode action opens the Energy Mode settings."
            fields = ["systemAction": field("string", "System action to perform.", requiredForEffect: true, details: [
                "enum": rawValues(SystemAction.self),
                "repeatable_values": SystemAction.allCases.filter(\.canRepeat).map(\.rawValue),
            ])]
        case .typeText:
            description = "Type literal Unicode text into the active app."
            fields = ["text": field("string", "Nonempty text to type.", requiredForEffect: true, details: ["minLength": 1])]
        case .modifier:
            description = "Hold the chosen modifier keys while a button or noncenter ring zone is held. On a momentary trigger, such as a jog click or button-only combination, press and release the modifiers immediately."
            fields = ["modifierFlags": modifierField("Bitmask of modifier keys to press. Choose at least one.", requiredForEffect: true)]
        case .switchProfile:
            description = "Select a named profile, restore automatic selection, or cycle profiles for the active app on this device."
            fields = [
                "profileTarget": field("string", "Use the exact case-sensitive ID of a target profile. Use an empty string for automatic selection. Omit this field to cycle between profiles for the current app and model.",
                                       details: ["references": "mappings.profiles[].id"]),
                "profileSwitchDirection": field("integer", "When profileTarget is omitted, negative values cycle backward and nonnegative values cycle forward. Use -1 for previous or omit for next.",
                                                details: ["examples": [-1, 1]]),
            ]
        case .macro:
            description = "Run a saved macro. Each activation plays the next step group, wrapping to the first. Nested macro calls are unsupported."
            fields = ["macroID": field("string", "Exact case-sensitive ID of a saved macro. Include the macro in a portable preset.",
                                       requiredForEffect: true, details: ["references": "mappings.macros[].id", "minLength": 1])]
        }
        return ["title": kind.title, "description": description, "fields": fields, "allowed_in_macro_steps": kind != .macro]
    }

    private static var keyCodeField: Field {
        let namedCodes = Dictionary(uniqueKeysWithValues: Shortcut.specialKeys.map { ($0.value, $0.key) })
        return field("integer", "Unsigned macOS virtual key code (UInt16). named_codes lists common named keys. ansi_printable_codes maps US ANSI characters to key positions. Verify printable key positions on other keyboard layouts.",
                     required: true, details: [
                        "minimum": 0, "maximum": Int(UInt16.max), "example": kVK_Space,
                        "named_codes": namedCodes, "ansi_printable_codes": Shortcut.ansiPrintableKeyCodes,
                     ])
    }

    private static func modifierField(_ description: String, required: Bool = false, requiredForEffect: Bool = false) -> Field {
        let flags = Dictionary(uniqueKeysWithValues: ModifierKey.allCases.map { ($0.rawValue, $0.flag.rawValue) })
        return field("integer", description + " Combine flags by bitwise OR or sum their distinct values.",
                     required: required, requiredForEffect: requiredForEffect, details: ["flags": flags])
    }

    private static func field(_ type: String, _ description: String, required: Bool = false,
                              requiredForEffect: Bool = false, details: Field = [:]) -> Field {
        var field = details
        field["type"] = type
        field["description"] = description
        field["required"] = required
        if requiredForEffect { field["required_for_effect"] = true }
        return field
    }

    private static func rawValues<Value: CaseIterable & RawRepresentable>(_ type: Value.Type) -> [String] where Value.RawValue == String {
        Value.allCases.map(\.rawValue)
    }
}
