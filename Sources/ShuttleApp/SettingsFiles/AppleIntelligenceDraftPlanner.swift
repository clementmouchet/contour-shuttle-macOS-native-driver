import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

enum AppleIntelligenceDraftPlanner {
    struct GeneratedDraft: Decodable {
        enum Kind: String, CaseIterable, Decodable { case edit, transfer, lookup, reply, wheelLayout }
        var kind: Kind
        var edits: [Edit]? = nil
        var transfers: [Transfer]? = nil
        var lookup: Lookup? = nil
        var message: String? = nil
        var missing: AppleIntelligenceDraftModel.ClarificationReason? = nil
    }

    struct Edit: Decodable {
        struct Action: Decodable {
            let kind: String
            let value: String?
            let evidence: String?
            let alternateMenuTitle: String?
            let shortcut: Int?
        }

        let model: String?
        let control: String
        let targetEvidence: String?
        let action: Action
        let repeats: Bool?
        let note: String?
        let referenceDevice: ShuttleModel?
        let literalButtonNumber: Bool?
    }

    struct Transfer: Decodable {
        let kind: ShuttlePhysicalBindingTransfer.Kind
        let model: String?
        let source: String
        let sourceEvidence: String?
        let destination: String
        let destinationEvidence: String?
        let referenceDevice: ShuttleModel?
        let literalButtonNumber: Bool?
    }

    struct Lookup: Decodable {
        let command: String?
        let evidence: String?
        let alternateMenuTitle: String?
        let topic: String?
    }

    struct Input: Sendable {
        let context: String
        let conversation: String
        let request: String
        let singleShortcut: Bool
    }

    static func input(
        messages: [AppleIntelligenceDraftMessage], devices: [AppleIntelligenceDraftModel.DeviceContext],
        target: String, current: MappingSettings, reference: ShuttleModel, previousChoices: [AppShortcutMatch],
        grounding: ShuttleRequestGrounding, standardShortcuts: [AppShortcutMatch] = []
    ) -> Input {
        let request = messages.last(where: { $0.role == .user })?.text ?? ""
        var rows = [
            "Profile: \(target.prefix(100))",
            "Reference for shared button positions: \(reference.name)",
        ]
        let budget = 1150 / max(1, devices.count)
        for device in devices {
            let positions = WheelButtonPosition.allCases.map {
                "\($0.controlKey)=button-\($0.number(on: device.model))"
            }.joined(separator: ", ")
            rows.append("\(device.model.rawValue) (\(device.model.name), buttons 1–\(device.model.buttonCount)): \(positions)")
            if let focus = device.focusedTrigger { rows.append("Selection: \(focus)") }
            if !device.changedTriggers.isEmpty {
                rows.append("Staged changes: " + device.changedTriggers.prefix(12).joined(separator: ", "))
            }
            rows += DraftMappingContext.mappingDescriptions(
                for: device.model, bindings: device.bindings, combinations: device.combinations, current: current,
                latestRequest: request, changedTriggers: device.changedTriggers, focusedTrigger: device.focusedTrigger,
                characterBudget: budget
            )
        }
        let macros = (current.macros ?? []).filter { request.localizedStandardContains($0.name) }
        let profiles = current.profiles.filter { request.localizedStandardContains($0.name) }
        if !macros.isEmpty {
            rows.append("Referenced macros: " + macros.prefix(8).map { "\($0.name.prefix(70)) [\($0.id)]" }.joined(separator: ", "))
        }
        if !profiles.isEmpty {
            rows.append("Referenced profiles: " + profiles.prefix(8).map { "\($0.name.prefix(70)) [\($0.id)]" }.joined(separator: ", "))
        }
        if !standardShortcuts.isEmpty {
            rows.append("Available standard macOS commands (use the matching title as alternateMenuTitle when translating): "
                        + standardShortcuts.map(\.command).joined(separator: ", "))
        }
        for (index, match) in previousChoices.prefix(6).enumerated() {
            rows.append("Previous option \(index + 1): \(match.command.prefix(80)) · \(match.shortcut.label)")
        }
        let controlReferences = grounding.literalControlReferences
        if !controlReferences.isEmpty {
            rows.append("Hardware control references (request text = ID): \(controlReferences.joined(separator: ", "))")
        }
        let shortcutReferences = grounding.literalShortcutReferences
        if !shortcutReferences.isEmpty {
            rows.append("Keyboard shortcut references (request text = keys): \(shortcutReferences.joined(separator: ", "))")
        }
        let conversation = messages.dropLast().suffix(4).map {
            "\($0.role.rawValue): \($0.text.prefix(220))"
        }.joined(separator: "\n")
        let singleShortcut = devices.count == 1 && grounding.mentionedControls.count == 1 && shortcutReferences.count == 1
        return Input(context: rows.joined(separator: "\n"), conversation: conversation, request: request,
                     singleShortcut: singleShortcut)
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    static func infer(
        _ input: Input, models: [ShuttleModel], kinds: [GeneratedDraft.Kind], previousChoiceCount: Int,
        model: SystemLanguageModel
    ) async throws -> GeneratedDraft {
        let schema = try schema(models: models, kinds: kinds, previousChoiceCount: previousChoiceCount, singleShortcut: input.singleShortcut)
        let session = LanguageModelSession(model: model, instructions: """
            Interpret the latest Shuttle OSS mapping request in the user's language. Earlier messages only resolve references.
            Output kind edit to assign keys or actions, transfer to copy, move, or swap existing bindings, lookup to find
            app shortcuts, wheelLayout only when asked to suggest mappings for buttons near the wheel, or reply to answer
            a question or ask for a missing detail. Never claim to apply changes. Return only changes requested this turn.
            Use button-N for buttons, jog-right for clockwise, and jog-left for counterclockwise. Direction in a key name
            like Right Arrow does not name a control. Ring positions use shuttle--2, shuttle-0, shuttle-2, and so on.
            In an edit, control is the hardware input and action.value is the key shortcut or action it should send.
            For a hardware control reference, use its ID as control. If including targetEvidence, quote its request text.
            shuttle-transition:-2:0 is Left 2 to Center. shuttle-all is the 14 noncenter positions. jog-all is both jog turns.
            Use button numbers joined by '+' for a chord, or N|jog-right and N|shuttle-all for held-button turns.
            Holding Button 3 and turning clockwise is one control 3|jog-right. Never assign it to Button 3 by itself.
            Use a wheel position button key shown in context if the user names a physical location.
            Use the focused trigger only if the user refers to the selection. Use model all for a shared mapping. When
            naming buttons, use the reference model's numbers unless the user requests the same hardware number on all
            devices or names a different reference model. Explicit named model assignments use that model's numbering.
            Use shortcut for the exact keys the user supplied. A named app menu command uses appCommand with the full name
            in the user's words. Use alternateMenuTitle only to give the equivalent translated command. Use appShortcut
            with an explicit previous option number. Never invent or translate keys.
            Each hardware control appears once. Put all modifier keys and the main key in a single shortcut value.
            Use the modifier action only for a modifier held on its own, with no main key.
            Copy keeps the source. Move clears it. Swap exchanges both mapping actions. Return one transfer with its source
            and destination, not two independent edits. Trade means swap. Do not output new keys for a transfer.
            For each named turn, output its own scroll edit with the requested up, down, left, or right value. Use vertical
            or horizontal only for a whole-wheel axis request. Only set repeats for an explicit repeat request.
            Only add a label when the user provides the note. For typeText keep the exact words they want typed.
            A request for information about the user's mappings uses reply. For app shortcut lookup name the whole command,
            or omit it to list shortcuts. Use topic for a named category. Ask one short question when a detail is missing.
            """)
        let response: LanguageModelSession.Response<GeneratedContent>
        do {
            response = try await session.respond(
                to: "\(input.context)\n\nEarlier conversation:\n\(input.conversation)\n\nLatest request:\n\(input.request)",
                schema: schema, includeSchemaInPrompt: true, options: GenerationOptions(temperature: 0)
            )
        } catch {
            try Task.checkCancellation()
            throw DraftModelError.generationFailed((error as? LocalizedError)?.recoverySuggestion)
        }
        do {
            return try JSONDecoder().decode(GeneratedDraft.self, from: Data(response.content.jsonString.utf8))
        } catch {
            throw DraftModelError.invalidResponse
        }
    }

    @available(macOS 26.0, *)
    private static func schema(
        models: [ShuttleModel], kinds: [GeneratedDraft.Kind], previousChoiceCount: Int, singleShortcut: Bool
    ) throws -> GenerationSchema {
        typealias Field = DynamicGenerationSchema.Property
        let text = DynamicGenerationSchema(type: String.self)
        let boolean = DynamicGenerationSchema(type: Bool.self)
        func optional(_ name: String, _ description: String? = nil) -> Field {
            .init(name: name, description: description, schema: text, isOptional: true)
        }
        let modelScope = Field(name: "model", description: "A single selected device or all.",
                               schema: .init(name: "DeviceScope", anyOf: models.map(\.rawValue) + ["all"]), isOptional: true)
        let reference = Field(name: "referenceDevice", description: "Explicit named numbering reference.",
                              schema: .init(name: "ReferenceDevice", anyOf: ShuttleModel.allCases.map(\.rawValue)), isOptional: true)
        let identical = Field(name: "literalButtonNumber", description: "Only for explicitly identical hardware numbers.",
                              schema: boolean, isOptional: true)
        var fields: [Field] = [
            .init(name: "kind", schema: .init(name: "Intent", anyOf: kinds.map(\.rawValue))),
        ]
        if kinds.contains(.edit) {
            var values = ActionKind.allCases.map(\.rawValue) + ["appCommand"]
            if previousChoiceCount > 0 { values.append("appShortcut") }
            if singleShortcut { values.removeAll { $0 == ActionKind.modifier.rawValue } }
            var action: [Field] = [
                .init(name: "kind", schema: .init(name: "ActionKind", anyOf: values)),
                optional("value", "Exact keys, literal text, native action identifier, or complete quoted app command."),
                optional("evidence", "Exact words in the latest request naming this action."),
                optional("alternateMenuTitle", "Equivalent translated app command title."),
            ]
            if previousChoiceCount > 0 {
                action.append(.init(name: "shortcut", description: "Explicitly selected option number.",
                                    schema: .init(type: Int.self, guides: [.range(1...previousChoiceCount)]), isOptional: true))
            }
            let edit = DynamicGenerationSchema(name: "MappingEdit", properties: [
                modelScope,
                .init(name: "control", description: "Stable Shuttle control or combination key.",
                      schema: text),
                optional("targetEvidence", "Exact words in the latest request naming this input."),
                .init(name: "action", schema: .init(name: "MappingAction", properties: action)),
                .init(name: "repeats", schema: boolean, isOptional: true),
                optional("note", "Exact label only when requested."),
                reference, identical,
            ])
            fields.append(.init(name: "edits", schema: .init(arrayOf: edit, maximumElements: 36), isOptional: true))
        }
        if kinds.contains(.transfer) {
            let transfer = DynamicGenerationSchema(name: "BindingTransfer", properties: [
                .init(name: "kind", schema: .init(name: "TransferKind", anyOf: ["copy", "move", "swap"])),
                modelScope,
                .init(name: "source", schema: text),
                optional("sourceEvidence", "Exact words naming the source."),
                .init(name: "destination", schema: text),
                optional("destinationEvidence", "Exact words naming the destination."),
                reference, identical,
            ])
            fields.append(.init(name: "transfers", schema: .init(arrayOf: transfer, maximumElements: 12), isOptional: true))
        }
        if kinds.contains(.lookup) || kinds.contains(.wheelLayout) {
            let lookup = DynamicGenerationSchema(name: "Lookup", properties: [
                optional("command", "Full app command name. Omit to list shortcuts."),
                optional("evidence", "Exact words naming that command."),
                optional("alternateMenuTitle", "Equivalent translated app command title."),
                optional("topic", "Requested shortcut category."),
            ])
            fields.append(.init(name: "lookup", schema: lookup, isOptional: true))
        }
        fields += [
            optional("message", "Short answer or one clarifying question."),
            .init(name: "missing", schema: .init(name: "Clarification", anyOf: ["missingControl", "missingAction", "missingProfile"]),
                  isOptional: true),
        ]
        return try GenerationSchema(root: .init(name: "ShuttleDraft", properties: fields), dependencies: [])
    }
    #endif
}
