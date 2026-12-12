import Carbon.HIToolbox
import CoreGraphics
import Foundation

struct AssistantSpecialistStage: Codable, Equatable, Sendable {
    typealias Reporter = @Sendable (Self) -> Void

    let stage: String
    let outcome: String
    var references: [String] = []
}

@MainActor
struct ShuttleAssistantSpecialists {
    enum Intent: String, CaseIterable, Decodable, Sendable {
        case bind, revise, label, transfer, lookup, overview, layout, profile, inspect, clarify, unchanged

        var specialist: Role {
            switch self {
            case .lookup, .overview: .lookup
            case .revise, .label, .transfer: .revision
            case .layout: .layout
            case .profile: .profile
            default: .binding
            }
        }
    }

    enum Role: String, Sendable {
        case intent, lookup, binding, revision, layout, profile, review, repair
    }

    struct ModelInput: Sendable {
        let role: Role
        var intent: Intent? = nil
        let request: String
        var context: String = ""
        var candidate: String? = nil
        var issue: String? = nil
        var deviceIDs: [String] = []
        var operationLimit: Int? = nil
        var allowedActions: [String]? = nil
    }

    struct ModelOutput: Decodable, Sendable {
        enum Decision: String, CaseIterable, Decodable, Sendable { case accept, repair, clarify }

        struct Operation: Encodable, Decodable, Sendable {
            var control: String
            var evidence: String? = nil
            var action: String
            var value: String? = nil
            var actionEvidence: String? = nil
            var source: String? = nil
            var model: String? = nil
            var note: String? = nil
            var repeats: Bool? = nil
            var repeatEvidence: String? = nil
            var option: Int? = nil
            var menuRecord: Int? = nil
            var restoreSource: Bool? = nil
            var shortcutOnly: Bool? = nil
        }

        var intent: Intent? = nil
        var language: String? = nil
        var skipsLookup: Bool? = nil
        var profile: Int? = nil
        var command: String? = nil
        var menuRecord: Int? = nil
        var evidence: String? = nil
        var operations: [Operation]? = nil
        var decision: Decision? = nil
        var issue: String? = nil
        var missing: AppleIntelligenceDraftModel.ClarificationReason? = nil
    }

    typealias Model = @Sendable (ModelInput) async throws -> ModelOutput
    typealias Reason = AppleIntelligenceDraftModel.ClarificationReason

    struct Validation: LocalizedError {
        let reason: Reason
        let detail: String

        var errorDescription: String? { detail }
    }

    let messages: [AppleIntelligenceDraftMessage]
    let scope: ShuttleDraftControlScope
    let target: AppleIntelligenceDraftTarget
    let targetName: String
    let bundleID: String?
    let current: MappingSettings
    let original: MappingSettings?
    let sources: AppleIntelligenceDraftModel.ShortcutSources
    let activity: AppleIntelligenceDraftActivity.Reporter?
    let progress: (@Sendable (PresetEditStage) async -> Void)?
    let trace: AppleIntelligenceDraftModel.Tracer?
    let stages: AssistantSpecialistStage.Reporter?
    let model: Model?
    var initialMenu: DriverResponse? = nil

    private var request: String { scope.request }
    private var latest: String { messages.last(where: { $0.role == .user })?.text ?? request }
    private var grounding: ShuttleRequestGrounding {
        .init(request: request, focus: scope.focus, model: scope.reference, usesHardwareAliases: true)
    }

    func run(intent inherited: ModelOutput? = nil) async throws -> AppleIntelligenceDraftPlan {
        try Task.checkCancellation()
        guard !scope.devices.isEmpty, !scope.hasUnavailableDevices else { return reply(.incompatibleControl) }
        let canBind = inherited?.intent == nil || inherited?.intent == .bind
        let standard = canBind ? explicitStandardShortcut() : nil
        if standard == nil, case .existing(let id) = target {
            let requested = Self.exactProfiles(namedIn: latest, settings: current)
            let requestsFallback = Self.contains(MappingSettings.defaultProfileDisplayName, in: latest)
                || Self.contains(MappingSettings.fallbackProfileName, in: latest)
            let ambiguous = requested.count > 1 && PresetEditPlanner.explicitlyScopedProfileID(in: current, request: latest) != id
            guard !ambiguous, !(requestsFallback && id != nil), requested.isEmpty
                || requested.contains(where: { current.profiles[$0].id == id }) else {
                emit("validation", "rejected")
                return reply(.missingProfile)
            }
        }
        if canBind, !grounding.negatesRequestedEdit,
           let literal = standard.map({ [$0] }) ?? grounding.explicitEdits(), !literal.isEmpty,
           literal.allSatisfy({ $0.action == ActionKind.shortcut.rawValue || $0.action == ActionKind.scroll.rawValue }),
           grounding.explicitShortcutChoice == nil {
            trace?(.route(.literalEdit))
            var plan = AppleIntelligenceDraftPlan(edits: try scope.models.flatMap { model in
                try literal.map { edit in
                    var mapped = try scope.remap(edit, to: model)
                    mapped.preservesRepeat = true
                    return mapped
                }
            }, usesRequestedNotesOnly: true)
            do {
                _ = try prepare(plan)
                emit("validation", "completed")
                emit("preview", "completed", plan.edits.map(\.trigger))
                return plan
            } catch AppleIntelligenceDraft.DraftError.noChanges {
                plan = .init(edits: [], clarification: String(localized: "That mapping already uses the requested action."))
                return plan
            } catch {
                return reply(.incompatibleControl)
            }
        }

        emit("context", "started")
        await activity?(.init(.readingPreset))
        let lookup = ShuttleDraftShortcutLookup.forTarget(
            target, bundleID: bundleID, sources: sources, activity: activity, progress: progress, menu: initialMenu
        )
        let layout = Self.keyboardLayout()
        let previous = previousChoices(for: layout)
        let menu: [AppShortcutMatch]
        if inherited?.skipsLookup != true, !grounding.hasLiteralKey, !grounding.negatesRequestedEdit, let lookup {
            menu = try await lookup.readMenu().appMenuShortcuts ?? []
        } else {
            menu = []
        }
        let context = contextText(menu: menu, previous: previous)
        emit("context", "completed", scope.models.map(\.rawValue))
        await activity?(.init(.interpreting))
        let intent: ModelOutput
        if let inherited {
            intent = inherited
        } else {
            intent = try await ask(.init(role: .intent, request: latest, context: context))
        }
        let language = intent.language
        switch intent.intent ?? .clarify {
        case .unchanged:
            trace?(.route(.reply))
            return .init(edits: [], clarification: String(localized: "I’ll leave the mappings as they are."))
        case .clarify:
            return reply(intent.missing ?? .missingAction, language: language)
        case .inspect:
            trace?(.route(.reply))
            let description = DraftMappingContext.describeDraft(scope.devices)
            return .init(edits: [], clarification: description)
        case .lookup, .overview:
            trace?(.route(.lookup))
            guard let lookup, lookup.hasLinkedApp else { return reply(.missingApp, language: language) }
            guard intent.skipsLookup != true else { return reply(.unverifiedShortcut, language: language) }
            await activity?(.init(.lookingUpShortcuts))
            if intent.intent == .lookup, let exact = exactLookupTitle(menu: menu) {
                emit("lookup", "started")
                let matches = scopedMenuRecords(try await lookup.lookUp(exact, exactTitle: true))
                if !matches.isEmpty, Self.keyboardLayout() == layout {
                    emit("lookup", "completed", [matches[0].source.kind.rawValue])
                    if ShuttleDraftShortcutLookup.distinctKeys(matches) { trace?(.clarification(.ambiguousShortcut)) }
                    return .init(edits: [], shortcutAnswer: tag(matches.prefix(6), layout: layout))
                }
            }
            let selection = try await ask(.init(role: .lookup, intent: intent.intent, request: latest, context: context,
                                                candidate: intent.command))
            return try await lookupReply(intent: intent, selection: selection, lookup: lookup, menu: menu, layout: layout, context: context)
        case .profile:
            return reply(.missingProfile, language: language)
        case .layout where grounding.hasLiteralKey || !grounding.mentionedControls.isEmpty:
            emit("validation", "rejected")
            return reply(.missingAction, language: language)
        case .bind, .revise, .label, .transfer, .layout:
            guard !grounding.negatesRequestedEdit else {
                return .init(edits: [], clarification: String(localized: "I’ll leave the mappings as they are."))
            }
            return try await draft(intent: intent, context: context, lookup: intent.skipsLookup == true ? nil : lookup,
                                   menu: menu, previous: previous, layout: layout)
        }
    }

    private func explicitStandardShortcut() -> ShuttleDraftEdit? {
        guard case .existing(profileID: nil) = target, bundleID == nil,
              !grounding.hasLiteralKey, !grounding.negatesRequestedEdit, grounding.hasEditEvidence else { return nil }
        let catalog = DraftShortcuts.standardMacOS()
        // A complete assignment gives the matching word its role, even if a preset happens to share its name.
        guard let assignment = ShuttleDraftShortcutSyntax.mapping(
            request, grounding: grounding, reference: scope.reference, focus: scope.focus,
            hasLinkedApp: false, standardShortcuts: catalog
        ), case .command(let title) = assignment.binding,
        let match = catalog.first(where: { ShuttleDraftShortcutLookup.titleMatches($0, query: title) }) else { return nil }
        return .init(trigger: assignment.trigger, action: ActionKind.shortcut.rawValue, matchedShortcut: match, note: assignment.note)
    }

    private func draft(intent: ModelOutput, context: String, lookup: ShuttleDraftShortcutLookup?,
                       menu: [AppShortcutMatch], previous: [AppShortcutMatch], layout: String?) async throws -> AppleIntelligenceDraftPlan {
        let intended = intent.intent ?? .bind
        let stagedModifier = (intended == .bind || intended == .revise) ? modifierContext : nil
        let kind = if stagedModifier != nil { Intent.revise }
            else if grounding.transferIntent != nil, intended == .bind || intended == .revise { Intent.transfer }
            else { intended }
        let allowedActions = if stagedModifier != nil { ["modifyShortcut"] }
            else if kind == .label { ["changeLabel"] }
            else if kind == .transfer { ["copy", "move", "swap"] }
            else { nil as [String]? }
        trace?(.route(kind == .transfer ? .transfer : kind == .layout ? .wheelLayout : .draft))
        await progress?(.planning)
        await activity?(.init(kind == .revise || kind == .transfer ? .revising : .planning))
        let parsedRequest = AssistantRequestSyntax.instructionAndNote(latest)
        if kind == .bind, AssistantRequestSyntax.quotedRanges(in: parsedRequest.instruction).isEmpty,
           let literal = grounding.scopedLiteralBinding {
            let prepared = AppleIntelligenceDraftPlan(edits: try scope.models.map { try scope.remap(literal, to: $0) },
                                                      usesRequestedNotesOnly: true)
            do {
                await activity?(.init(.checkingBindings))
                let diff = try prepare(prepared)
                emit("validation", "completed", references(of: prepared))
                await progress?(.reviewing)
                await activity?(.init(.reviewing))
                let audit = try await ask(.init(role: .review, intent: kind, request: latest, context: context, candidate: diff))
                if audit.decision == .accept {
                    guard Self.keyboardLayout() == layout else { return reply(.unverifiedShortcut, language: intent.language) }
                    emit("preview", "completed", references(of: prepared))
                    return prepared
                }
                if audit.decision == .clarify { return reply(audit.missing ?? .missingAction, language: intent.language) }
                let repair = try await ask(.init(role: .repair, intent: kind, request: latest, context: context,
                                                 candidate: diff, issue: audit.issue, deviceIDs: scope.models.map(\.rawValue),
                                                 operationLimit: 1))
                return try await validateRepair(repair, intent: intent, context: context, menu: menu, previous: previous,
                                                layout: layout, lookup: lookup)
            } catch AppleIntelligenceDraft.DraftError.noChanges {
                return .init(edits: [], clarification: String(localized: "That mapping already uses the requested action."))
            } catch let invalid as AppleIntelligenceDraft.DraftError {
                emit("validation", "rejected")
                return .init(edits: [], clarification: invalid.localizedDescription)
            }
        }
        let inputs = grounding.mentionedControls
        let limit = if stagedModifier != nil || kind == .label || grounding.combinedTrigger != nil { 1 }
            else if kind == .transfer { max(1, inputs.count / 2) }
            else { max(1, inputs.count) }
        var output = try await ask(.init(role: kind.specialist, intent: kind, request: latest, context: context,
                                         candidate: intent.command, deviceIDs: scope.models.map(\.rawValue),
                                         operationLimit: limit, allowedActions: allowedActions))
        for attempt in 0...1 {
            let issue: Validation
            do {
                let possible = try await proposed(output, intent: kind, menu: menu, previous: previous, layout: layout,
                                                  lookup: lookup, language: intent.language, modifierContext: stagedModifier)
                guard possible.hasChanges else { return possible }
                await activity?(.init(.checkingBindings))
                let diff = try prepare(possible)
                emit("validation", "completed", references(of: possible))
                await progress?(.reviewing)
                await activity?(.init(.reviewing))
                let audit = try await ask(.init(role: .review, intent: kind, request: latest, context: context,
                                                candidate: diff))
                switch audit.decision {
                case .accept:
                    try Task.checkCancellation()
                    guard Self.keyboardLayout() == layout else { return reply(.unverifiedShortcut, language: intent.language) }
                    emit("preview", "completed", references(of: possible))
                    return possible
                case .clarify:
                    return reply(audit.missing ?? .missingAction, language: intent.language)
                default:
                    issue = Validation(reason: audit.missing ?? .missingAction,
                                       detail: audit.issue ?? "The actual changes do not match the request.")
                }
            } catch let invalid as Validation {
                emit("validation", "rejected", [invalid.reason.rawValue])
                issue = invalid
            } catch AppleIntelligenceDraft.DraftError.noChanges {
                return .init(edits: [], clarification: String(localized: "That mapping already uses the requested action."))
            } catch is CancellationError {
                throw CancellationError()
            } catch let failure as AppleIntelligenceDraft.DraftError {
                emit("validation", "rejected")
                issue = Validation(reason: .incompatibleControl, detail: failure.localizedDescription)
            }
            guard attempt == 0 else { return reply(issue.reason, language: intent.language) }
            await activity?(.init(.revising))
            output = try await ask(.init(role: .repair, intent: kind, request: latest, context: context,
                                         candidate: Self.json(output.operations ?? []), issue: String(issue.detail.prefix(300)),
                                         deviceIDs: scope.models.map(\.rawValue), operationLimit: limit,
                                         allowedActions: allowedActions))
        }
        return reply(.missingAction, language: intent.language)
    }

    private func validateRepair(_ repair: ModelOutput, intent: ModelOutput, context: String, menu: [AppShortcutMatch],
                                previous: [AppShortcutMatch], layout: String?, lookup: ShuttleDraftShortcutLookup?) async throws -> AppleIntelligenceDraftPlan {
        do {
            let proposal = try await proposed(repair, intent: .bind, menu: menu, previous: previous, layout: layout,
                                              lookup: lookup, language: intent.language)
            guard proposal.hasChanges else { return proposal }
            let diff = try prepare(proposal)
            emit("validation", "completed", references(of: proposal))
            let audit = try await ask(.init(role: .review, intent: .bind, request: latest, context: context, candidate: diff))
            guard audit.decision == .accept, Self.keyboardLayout() == layout else {
                return reply(audit.missing ?? .missingAction, language: intent.language)
            }
            emit("preview", "completed", references(of: proposal))
            return proposal
        } catch let invalid as Validation {
            emit("validation", "rejected")
            return reply(invalid.reason, language: intent.language)
        }
    }

    private func lookupReply(intent: ModelOutput, selection: ModelOutput, lookup: ShuttleDraftShortcutLookup,
                             menu: [AppShortcutMatch], layout: String?, context: String) async throws -> AppleIntelligenceDraftPlan {
        let unscoped: [AppShortcutMatch]
        if intent.intent == .overview, selection.command == nil && intent.command == nil {
            unscoped = try await lookup.overview(topic: nil)
        } else if let reference = verifiedQuery(selection.evidence ?? intent.evidence ?? intent.command),
                  let title = selectedTitle(id: selection.menuRecord, name: selection.command ?? intent.command, in: menu) {
            unscoped = try await findCommand(named: title, evidence: reference, menu: menu, lookup: lookup)
        } else {
            return reply(.unverifiedShortcut, language: intent.language)
        }
        let records = intent.intent == .overview ? unscoped : scopedMenuRecords(unscoped)
        guard !records.isEmpty, Self.keyboardLayout() == layout else {
            return reply(.unverifiedShortcut, language: intent.language)
        }
        if intent.intent == .lookup, records.contains(where: { !Self.contains($0.command, in: latest) }) {
            let presented = records.prefix(6).map {
                "\($0.command) · \(($0.menuPath ?? []).joined(separator: " › ")) · \($0.shortcut.label) · \($0.source.title)"
            }.joined(separator: "\n")
            let audit = try await ask(.init(role: .review, intent: .lookup, request: latest, context: context, candidate: presented))
            guard audit.decision == .accept, Self.keyboardLayout() == layout else {
                return reply(.unverifiedShortcut, language: intent.language)
            }
        }
        if ShuttleDraftShortcutLookup.distinctKeys(records), intent.intent != .overview { trace?(.clarification(.ambiguousShortcut)) }
        return .init(edits: [], shortcutAnswer: tag(records.prefix(6), layout: layout))
    }

    private func proposed(_ output: ModelOutput, intent: Intent, menu: [AppShortcutMatch], previous: [AppShortcutMatch],
                          layout: String?, lookup: ShuttleDraftShortcutLookup?, language: String?,
                          modifierContext: ModifierContext? = nil) async throws -> AppleIntelligenceDraftPlan {
        if output.decision == .clarify { return reply(output.missing ?? .missingAction, language: language) }
        if intent == .layout {
            guard !grounding.hasLiteralKey, grounding.mentionedControls.isEmpty, let lookup,
                  let subject = verifiedQuery(output.evidence) else { throw actionIssue("The requested wheel layout needs its own explicit scope.") }
            let matches = try await lookup.overview(topic: subject)
            guard !matches.isEmpty else { return reply(.unverifiedShortcut, language: language) }
            let unambiguous = matches.filter { match in
                !ShuttleDraftShortcutLookup.distinctKeys(matches.filter { $0.command == match.command })
            }
            var layoutPlan = DraftShortcuts.suggestedWheelLayout(devices: scope.devices, shortcuts: tag(unambiguous, layout: layout))
            layoutPlan.usesRequestedNotesOnly = true
            return layoutPlan
        }

        guard let operations = output.operations, !operations.isEmpty, operations.count <= 24 else {
            throw actionIssue("The binding request needs a specific action.")
        }
        if intent == .transfer {
            guard operations.allSatisfy({ ShuttlePhysicalBindingTransfer.Kind(rawValue: $0.action) != nil }),
                  operations.count <= max(1, grounding.mentionedControls.count / 2) else {
                throw actionIssue("Use one atomic transfer per source and destination, including the existing label and repeat.")
            }
        }
        if intent == .label, operations.count != 1 || operations[0].action != "changeLabel" {
            throw actionIssue("Change only the existing binding's label.")
        }
        if modifierContext != nil, operations.count != 1 || operations[0].action != "modifyShortcut" {
            throw actionIssue("Only change the staged shortcut's modifiers and retain its key and metadata.")
        }
        if let combined = grounding.combinedTrigger,
           operations.count != 1 || operations[0].control != combined {
            throw controlIssue("This request is for the combined input \(combined). Preserve the standalone controls.")
        }
        var edits: [ShuttleDraftEdit] = []
        var transfers: [ShuttlePhysicalBindingTransfer] = []
        var explicitShortcuts: [(trigger: String, key: Shortcut)] = []
        for operation in operations {
            try Task.checkCancellation()
            let requestedDevice = operation.model.flatMap { name in
                scope.models.first { model in
                    Self.canonical(model.rawValue) == Self.canonical(name) || Self.canonical(model.name) == Self.canonical(name)
                }?.rawValue ?? name
            }
            let selected = scope.targets(for: requestedDevice)
            guard !selected.isEmpty else { throw Validation(reason: .incompatibleControl, detail: "Select a model in the current scope.") }
            let edit: ShuttleDraftEdit
            switch try await resolve(operation, intent: intent, menu: menu, previous: previous, layout: layout,
                                     lookup: lookup, modifierContext: modifierContext) {
            case .edit(let value): edit = value
            case .reply(let reply): return reply
            }
            if operation.action == "shortcut", scope.physicalControl(edit.trigger, on: scope.reference) != nil,
               let value = edit.value, let key = AppleIntelligenceDraft.shortcut(for: value) {
                let duplicates = explicitShortcuts.filter { Self.sameKeys($0.key, key) }
                let destinations = Set(duplicates.map(\.trigger) + [edit.trigger])
                let occurrences = grounding.literalShortcuts.filter { Self.sameKeys($0, key) }.count
                if destinations.count > 1, destinations.count > occurrences {
                    throw controlIssue("Use the one combined input, or identify a separate explicit shortcut for each standalone input.")
                }
                explicitShortcuts.append((edit.trigger, key))
            }
            for model in selected {
                let mapped = try scope.remap(edit, to: model)
                if modifierContext != nil,
                   !scope.devices.contains(where: { $0.model == model && $0.changedTriggers.contains(mapped.trigger) }) {
                    throw controlIssue("The requested binding is not staged on this model.")
                }
                if let kind = ShuttlePhysicalBindingTransfer.Kind(rawValue: mapped.action),
                   case .existing(let profileID) = target, let sourceKey = mapped.value,
                   let source = scope.physicalControl(sourceKey, on: model),
                   let destination = scope.physicalControl(mapped.trigger, on: model),
                   ShuttlePhysicalBindingTransfer.supportedControls(on: model).contains(source),
                   ShuttlePhysicalBindingTransfer.supportedControls(on: model).contains(destination) {
                    let restore = operation.restoreSource == true
                    let shortcutOnly = operation.shortcutOnly == true
                    guard (!restore || kind == .move && original != nil && scope.devices.contains(where: {
                        $0.model == model && $0.changedTriggers.contains(sourceKey)
                    })), !shortcutOnly || kind == .copy else {
                        throw actionIssue("Restore only a staged source, and copy only the requested portion of a binding.")
                    }
                    let transfer = ShuttlePhysicalBindingTransfer(kind: kind, model: model, profileID: profileID,
                                                                  source: source, destination: destination,
                                                                  restoresSource: restore, copiesShortcutOnly: shortcutOnly)
                    if !transfers.contains(transfer) { transfers.append(transfer) }
                    continue
                }
                guard operation.restoreSource != true, operation.shortcutOnly != true else {
                    throw actionIssue("That input does not support a partial or restored transfer.")
                }
                if !edits.contains(mapped) { edits.append(mapped) }
            }
        }
        return .init(edits: edits, physicalTransfers: transfers.isEmpty ? nil : transfers, usesRequestedNotesOnly: true)
    }

    private enum EditResolution {
        case edit(ShuttleDraftEdit)
        case reply(AppleIntelligenceDraftPlan)
    }

    private func resolve(_ operation: ModelOutput.Operation, intent: Intent, menu: [AppShortcutMatch], previous: [AppShortcutMatch],
                         layout: String?, lookup: ShuttleDraftShortcutLookup?,
                         modifierContext: ModifierContext?) async throws -> EditResolution {
        let trigger: String
        if let modifierContext, operation.control == "stagedControl" || operation.control == modifierContext.trigger {
            trigger = modifierContext.trigger
        } else {
            trigger = try resolveControl(operation.control, evidence: operation.evidence, useStaged: intent == .revise)
        }
        if let modifierContext, trigger != modifierContext.trigger {
            throw controlIssue("Change modifiers only on the requested staged binding.")
        }
        var edit = ShuttleDraftEdit(trigger: trigger, action: operation.action, preservesRepeat: true)
        if let note = operation.note,
           grounding.note(note) == note || (operation.value != note && verbatimQuote(note)) {
            edit.note = note
        }
        if let repeats = operation.repeats, let evidence = verifiedQuery(operation.repeatEvidence),
           Self.contains(evidence, in: AssistantRequestSyntax.unquotedText(latest)),
           evidence.contains(#/(?i)\b(?:repeat\w*|r[ée]p[ée]t\w*|wiederhol\w*|repet\w*|once|one time|une seule fois|einmal|una sola vez)\b/#) {
            edit.repeats = repeats
        }
        let isVerbatimText = operation.action == "typeText" && isTextPayload(operation.value)
        if grounding.hasLiteralKey, operation.action != "shortcut", operation.action != "modifyShortcut", !isVerbatimText {
            throw actionIssue("The request contains a literal shortcut. Keep those exact keys on the requested control.")
        }
        switch operation.action {
        case "shortcut":
            guard let value = operation.value, let grounded = exactShortcut(value, evidence: operation.actionEvidence) else {
                throw actionIssue("The keyboard chord must match keys in the current request.")
            }
            edit.value = grounded
        case "modifyShortcut" where intent == .revise:
            guard let evidence = verifiedQuery(operation.actionEvidence) ?? verifiedQuery(latest),
                  let replacement = operation.value,
                  let currentKey = action(for: trigger, device: scope.reference)?.shortcut else {
                throw actionIssue("Identify the old modifier and its requested replacement.")
            }
            let named = Self.referencedModifiers(evidence)
            let parsed = AppleIntelligenceDraft.shortcut(for: Self.keySyntax(replacement))
            let replacementFlags = Self.referencedModifiers(replacement)
            let after: UInt64
            if let parsed, parsed.keyCode == currentKey.keyCode {
                after = parsed.modifiers
            } else if parsed == nil, replacementFlags.nonzeroBitCount == 1 {
                after = currentKey.modifiers & ~named | replacementFlags
            } else {
                throw actionIssue("The existing physical key must stay the same.")
            }
            let changed = after ^ currentKey.modifiers
            let mentioned = modifierContext?.modifiers ?? named
            guard changed != 0, changed & ~mentioned == 0,
                  modifierContext == nil || changed == mentioned else {
                throw actionIssue("Keep the existing key and change only the requested modifiers.")
            }
            edit.action = "changeModifiers"
            let remove = currentKey.modifiers & ~after
            let insert = after & ~currentKey.modifiers
            edit.value = "\(remove):\(insert)"
            edit.note = nil
            edit.repeats = nil
        case "changeLabel":
            guard !grounding.hasLiteralKey, let label = operation.note ?? operation.value,
                  verbatimQuote(label) || grounding.note(label) == label else {
                throw actionIssue("Use the verbatim requested label while preserving the current action and repeat.")
            }
            edit.note = label
            edit.repeats = nil
        case "appCommand", "previousChoice":
            guard let lookup else { throw Validation(reason: .missingApp, detail: "A linked application is required.") }
            let records: [AppShortcutMatch]
            if operation.action == "previousChoice" {
                let option = operation.option ?? (previous.count == 1 ? 1 : 0)
                guard verifiedQuery(operation.actionEvidence) != nil || operation.option != nil, previous.indices.contains(option - 1),
                      Self.matchesChoice(option, evidence: latest, previous: previous) else {
                    throw Validation(reason: .unverifiedShortcut, detail: "Choose an option from the previous verified reply.")
                }
                let choice = previous[option - 1]
                let current = try await lookup.lookUp(choice.command, exactTitle: true)
                records = current.filter { Self.sameRecord($0, choice) }
            } else {
                guard let evidence = verifiedQuery(operation.actionEvidence ?? operation.value),
                      let command = selectedTitle(id: operation.menuRecord, name: operation.value, in: menu) else {
                    throw actionIssue("The named menu command must come from the request.")
                }
                records = scopedMenuRecords(try await findCommand(named: command, evidence: evidence, menu: menu, lookup: lookup))
            }
            let tagged = tag(records.prefix(6), layout: layout)
            guard let shortcut = tagged.first else { return .reply(reply(.unverifiedShortcut)) }
            if ShuttleDraftShortcutLookup.distinctKeys(tagged) {
                trace?(.clarification(.ambiguousShortcut))
                return .reply(.init(edits: [], clarification: question(.ambiguousShortcut), shortcutAnswer: tagged))
            }
            edit.action = "shortcut"
            edit.matchedShortcut = shortcut
        case "copy", "move", "swap":
            guard intent == .transfer || intent == .revise, let source = operation.source else {
                throw actionIssue("A transfer needs a source and destination.")
            }
            if let expected = grounding.transferIntent, expected.rawValue != operation.action {
                throw actionIssue("Use the requested transfer kind and preserve complete mappings.")
            }
            edit.value = try resolveControl(source, evidence: operation.actionEvidence, useStaged: intent == .revise,
                                            readsOnly: operation.action == "copy")
            guard edit.value != edit.trigger, edit.note == nil, edit.repeats == nil else {
                throw actionIssue("Transfer the entire binding between two different controls.")
            }
        case "none":
            guard verifiedQuery(operation.actionEvidence) != nil else { throw actionIssue("A clear needs an explicit request.") }
        case "typeText":
            let quotes = AssistantRequestSyntax.quotedRanges(in: latest)
            guard let value = operation.value, value != AssistantRequestSyntax.instructionAndNote(latest).note,
                  quotes.isEmpty ? verifiedQuery(value) != nil : verbatimQuote(value) else {
                throw actionIssue("Keep the user's exact text payload.")
            }
            edit.value = value
        default:
            guard let kind = ActionKind(rawValue: operation.action), let value = operation.value,
                  let evidence = verifiedQuery(operation.actionEvidence) else {
                throw actionIssue("The action needs explicit evidence in the request.")
            }
            switch kind {
            case .openApplication, .openWebsite:
                guard verifiedQuery(value) != nil else { throw actionIssue("Keep the exact app or site named by the user.") }
            case .macro:
                guard current.macros?.contains(where: { $0.id == value && Self.contains($0.name, in: evidence) }) == true else {
                    throw actionIssue("Identify an existing macro actually named in the request.")
                }
            default: break
            }
            edit.value = value
        }
        return .edit(edit)
    }

    private func resolveControl(_ identifier: String, evidence: String?, useStaged: Bool, readsOnly: Bool = false) throws -> String {
        let device = scope.devices.first { $0.model == scope.reference } ?? scope.devices[0]
        let staged = Array(Set(device.changedTriggers))
        let known = grounding.mentionedControls
        let supplied = verifiedQuery(evidence)
        guard readsOnly || !grounding.protects(identifier) else { throw controlIssue("This control was explicitly left unchanged.") }
        if !known.isEmpty, identifier == "focusedControl", let focused = scope.focus, !known.contains(focused) {
            throw controlIssue("An explicit control takes precedence over Preview focus.")
        }
        if identifier == "stagedControl", useStaged, staged.count == 1, known.isEmpty, supplied != nil,
           let stagedControl = staged.first, !grounding.protects(stagedControl) {
            return stagedControl
        }
        if identifier == "focusedControl", let focused = scope.focus,
           supplied != nil || grounding.mentionedControls == [focused], readsOnly || !grounding.protects(focused) {
            return focused
        }
        if let resolved = grounding.control(identifier, evidence: evidence, readsOnly: readsOnly) {
            if known.count > 1, let supplied {
                let references = ShuttleRequestGrounding(request: supplied, focus: scope.focus, model: scope.reference,
                                                         usesHardwareAliases: true).mentionedControls
                if references.count == 1, !references.contains(resolved) {
                    throw controlIssue("The supplied evidence names a different input.")
                }
            }
            return resolved
        }
        let matchingLabels = bindingKeys(for: device).filter { key in
            guard let supplied, let stored = action(for: key, device: device.model),
                  let note = stored.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { return false }
            return Self.canonical(note) == Self.canonical(supplied) || Self.canonical(note) == Self.canonical(AssistantRequestSyntax.operand(supplied))
        }
        if matchingLabels.count == 1, let match = matchingLabels.first, readsOnly || !grounding.protects(match),
           identifier == match || identifier == "mappingLabel" {
            return match
        }
        if let combination = ShuttleCombination(codingKey: DraftControlKey(stringValue: identifier)) {
            let members = combination.buttons.map { ShuttleControl.button($0).key } + [combination.wheel?.key].compactMap { $0 }
            guard combination.isValid(for: scope.reference), Set(members).isSubset(of: known),
                  evidence == nil || supplied != nil else {
                throw controlIssue("Ground each button and wheel motion in the proposed combination.")
            }
            return combination.codingKey.stringValue
        }
        guard let supplied else { throw controlIssue("Identify an exact hardware input, a mapping label, or the selected control.") }
        // Localized physical descriptions have no canonical alias. Accept only a control that actually exists,
        // with an exact excerpt for the independent reviewer. A conflicting explicit input cannot use this path.
        let explicitNote = AssistantRequestSyntax.instructionAndNote(latest).note
        let isPhysical = scope.physicalControl(identifier, on: device.model) != nil
        let quotedPayload = AssistantRequestSyntax.quotedRanges(in: latest).contains { range in
            Self.canonical(AssistantRequestSyntax.operand(latest[range])) == Self.canonical(supplied)
        }
        guard known.isEmpty, (isPhysical || bindingKeys(for: device).contains(identifier)),
              !quotedPayload, supplied != explicitNote, grounding.shortcut(supplied) == nil else {
            throw controlIssue("The proposed input conflicts with the explicit control or its context.")
        }
        return identifier
    }

    private func action(for key: String, device model: ShuttleModel) -> BindingAction? {
        guard let device = scope.devices.first(where: { $0.model == model }) else { return nil }
        if let control = scope.physicalControl(key, on: model) { return device.bindings[control] }
        return device.combinations.first { $0.key.codingKey.stringValue == key }?.value
    }

    private func bindingKeys(for device: AppleIntelligenceDraftModel.DeviceContext) -> [String] {
        (ShuttleControl.standard(for: device.model) + device.bindings.assignedTransitions).map(\.key)
            + device.combinations.keys.map { $0.codingKey.stringValue }.sorted()
    }

    private func exactShortcut(_ value: String, evidence: String?) -> String? {
        if let evidence, !isWholeKeyExpression(evidence) { return nil }
        if let verified = grounding.shortcut(value, evidence: evidence) {
            if evidence == nil, verifiedQuery(value) != nil, !isWholeKeyExpression(value) { return nil }
            return verified
        }
        guard !grounding.hasLiteralKey, let literal = verifiedQuery(evidence) ?? verifiedQuery(value),
              isWholeKeyExpression(literal),
              let actual = AppleIntelligenceDraft.shortcut(for: Self.keySyntax(literal)),
              let proposed = AppleIntelligenceDraft.shortcut(for: Self.keySyntax(value)),
              actual.keyCode == proposed.keyCode, actual.modifiers == proposed.modifiers else { return nil }
        return Self.keySyntax(literal)
    }

    private static func sameKeys(_ lhs: Shortcut, _ rhs: Shortcut) -> Bool {
        lhs.keyCode == rhs.keyCode && lhs.modifiers == rhs.modifiers
    }

    private func isWholeKeyExpression(_ evidence: String) -> Bool {
        guard let literal = verifiedQuery(evidence),
              ShuttleRequestGrounding.isUnambiguousLiteral(literal, quoted: verbatimQuote(literal)),
              let range = latest.range(of: literal, options: [.caseInsensitive, .diacriticInsensitive]) else { return false }
        let previous = latest[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).last
        let next = latest[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines).first
        return previous.map { !"+⌘⌃⌥⇧".contains($0) } != false && next != "+"
    }

    private static func keySyntax(_ text: String) -> String {
        let words: [String: String] = [
            "comando": "Command", "befehl": "Command", "commande": "Command",
            "contrôle": "Control", "strg": "Control", "opción": "Option",
            "maj": "Shift", "mayús": "Shift", "umschalt": "Shift"
        ]
        let components = text.components(separatedBy: "+")
        if components.count > 1 {
            return components.map { component in
                let token = component.trimmingCharacters(in: .whitespacesAndNewlines)
                return words[token.lowercased()] ?? token
            }.joined(separator: "+")
        }
        return text
    }

    private struct ModifierContext {
        let trigger: String
        let modifiers: UInt64
    }

    private var modifierContext: ModifierContext? {
        let modifiers = Self.referencedModifiers(AssistantRequestSyntax.unquotedText(latest))
        guard modifiers.nonzeroBitCount == 2, let device = scope.devices.first(where: { $0.model == scope.reference }),
              Set(device.changedTriggers).count == 1, let trigger = device.changedTriggers.first,
              grounding.mentionedControls.isEmpty || grounding.mentionedControls == [trigger],
              let shortcut = action(for: trigger, device: device.model)?.shortcut,
              (shortcut.modifiers & modifiers).nonzeroBitCount == 1,
              grounding.literalShortcuts.allSatisfy({ $0.keyCode == shortcut.keyCode && $0.modifiers == 0 })
        else { return nil }
        return .init(trigger: trigger, modifiers: modifiers)
    }

    private static func referencedModifiers(_ text: String) -> UInt64 {
        let names: [(CGEventFlags, [String])] = [
            (.maskCommand, ["command", "cmd", "commande", "befehl", "comando", "⌘"]),
            (.maskControl, ["ctrl", "control", "contrôle", "strg", "⌃"]),
            (.maskAlternate, ["option", "opción", "alt", "⌥"]),
            (.maskShift, ["shift", "maj", "mayús", "umschalt", "⇧"]),
        ]
        return names.reduce(into: UInt64(0)) { flags, item in
            if item.1.contains(where: { $0.count == 1 ? text.contains($0) : contains($0, in: text) }) {
                flags |= item.0.rawValue
            }
        }
    }

    private static func matchesChoice(_ option: Int, evidence: String, previous: [AppShortcutMatch]) -> Bool {
        let choiceText = evidence.replacing(#/(?i)\b(?:button|btn|taste|bouton|bot[oó]n)\s*[-#]?\s*\d+\b/#, with: "")
        let numbers = Set(choiceText.split { !$0.isNumber }.compactMap { Int($0) }.filter { (1...6).contains($0) })
        if !numbers.isEmpty { return numbers == [option] }
        if previous.count == 1 { return option == 1 }
        let ordinals = [
            ["first", "premier", "première", "primero", "primera", "erste", "ersten"],
            ["second", "deuxième", "second", "segunda", "segundo", "zweite", "zweiten"],
            ["third", "troisième", "tercera", "tercero", "dritte", "dritten"],
            ["fourth", "quatrième", "cuarta", "cuarto", "vierte", "vierten"],
            ["fifth", "cinquième", "quinta", "quinto", "fünfte", "fünften"],
            ["sixth", "sixième", "sexta", "sexto", "sechste", "sechsten"]
        ]
        if let match = ordinals.firstIndex(where: { values in values.contains { contains($0, in: choiceText) } }) {
            return match == option - 1
        }
        let numberCues = #/(?i)\b(?:number|num[eé]ro|n[uú]mero|nummer)\s+([\p{L}]+)/#
        if let word = choiceText.firstMatch(of: numberCues)?.1 {
            for locale in ["en", "fr", "es", "de"] {
                let formatter = NumberFormatter()
                formatter.locale = Locale(identifier: locale)
                formatter.numberStyle = .spellOut
                if let selected = formatter.number(from: String(word)), (1...6).contains(selected.intValue) {
                    return selected.intValue == option
                }
            }
        }
        return previous.indices.filter { contains(previous[$0].command, in: evidence) } == [option - 1]
    }

    private func previousChoices(for layout: String?) -> [AppShortcutMatch] {
        guard let prior = messages.dropLast().last, prior.role == .assistant else { return [] }
        let choices = Array((prior.shortcuts ?? []).prefix(6))
        // Preserve the displayed numbering. A partially stale list is not a valid list to index.
        return choices.allSatisfy {
            ($0.source.kind == .standardMacOS) == (bundleID == nil)
                && ($0.verifiedBundleID == nil || $0.verifiedBundleID == bundleID)
                && ($0.verifiedKeyboardLayout == nil || $0.verifiedKeyboardLayout == layout)
        } ? choices : []
    }

    private func tag(_ records: some Sequence<AppShortcutMatch>, layout: String?) -> [AppShortcutMatch] {
        records.map { match in
            var tagged = match
            tagged.verifiedBundleID = bundleID
            tagged.verifiedKeyboardLayout = layout
            return tagged
        }
    }

    private static func sameRecord(_ candidate: AppShortcutMatch, _ previous: AppShortcutMatch) -> Bool {
        candidate.command == previous.command && candidate.menuPath == previous.menuPath
            && candidate.shortcut == previous.shortcut && candidate.source == previous.source
    }

    private func findCommand(named title: String, evidence: String, menu: [AppShortcutMatch],
                             lookup: ShuttleDraftShortcutLookup) async throws -> [AppShortcutMatch] {
        guard AppShortcutLookup.isValidQuery(title) else { return [] }
        let instruction = AssistantRequestSyntax.instructionAndNote(latest).instruction
        let quotes = AssistantRequestSyntax.quotedRanges(in: instruction).map { AssistantRequestSyntax.operand(instruction[$0]) }
            .filter(AppShortcutLookup.isValidQuery)
        if quotes.count == 1, let exact = quotes.first, Self.contains(evidence, in: exact) || Self.contains(exact, in: evidence) {
            return try await lookup.lookUp(exact, exactTitle: true)
        }
        let explicitTitles = Array(Set(menu.map(\.command))).filter { Self.contains($0, in: instruction) }
        let maximal = explicitTitles.filter { candidate in
            !explicitTitles.contains { Self.canonical($0) != Self.canonical(candidate) && Self.contains(candidate, in: $0) }
        }
        let exactQuery = AssistantRequestSyntax.operand(evidence)
        let quotedTitle = verbatimQuote(exactQuery)
        if maximal.count > 1 { return [] }
        if let exact = maximal.first {
            // Exact evidence from the request wins only when the quoted subject has not named a more specific command.
            guard quotes.isEmpty || quotes.contains(where: { Self.canonical($0) == Self.canonical(exact) }) else { return [] }
            return try await lookup.lookUp(exact, exactTitle: true)
        }
        if quotedTitle || Self.canonical(exactQuery) == Self.canonical(title) {
            let exact = try await lookup.lookUp(exactQuery, exactTitle: true)
            if !exact.isEmpty || quotedTitle { return exact }
        }
        // A model may expand a paraphrase into a menu title. Require the specialist to name a
        // real captured entry before it can override the request phrase.
        guard quotes.isEmpty, menu.contains(where: { Self.canonical($0.command) == Self.canonical(title) }) else { return [] }
        return try await lookup.lookUp(title, exactTitle: true)
    }

    private func scopedMenuRecords(_ records: [AppShortcutMatch]) -> [AppShortcutMatch] {
        let titles = Set(records.map(\.command))
        let pathEvidence = titles.reduce(latest) { request, title in
            request.replacingOccurrences(of: title, with: " ", options: [.caseInsensitive, .diacriticInsensitive])
        }
        let depth = records.map { record in
            (record.menuPath ?? []).filter { Self.contains($0, in: pathEvidence) }.count
        }
        guard let mostSpecific = depth.max(), mostSpecific > 0 else { return records }
        return zip(records, depth).compactMap { record, count in count == mostSpecific ? record : nil }
    }

    private func exactLookupTitle(menu: [AppShortcutMatch]) -> String? {
        let instruction = AssistantRequestSyntax.instructionAndNote(latest).instruction
        let quotes = AssistantRequestSyntax.quotedRanges(in: instruction)
        guard quotes.count <= 1 else { return nil }
        let mentioned = Array(Set(menu.map(\.command))).filter { Self.contains($0, in: instruction) }
        let maximal = mentioned.filter { candidate in
            !mentioned.contains { Self.canonical($0) != Self.canonical(candidate) && Self.contains(candidate, in: $0) }
        }
        if let quote = quotes.first {
            let title = AssistantRequestSyntax.operand(instruction[quote])
            guard AppShortcutLookup.isValidQuery(title), maximal.allSatisfy({ Self.contains($0, in: title) }) else { return nil }
            return title
        }
        return maximal.count == 1 ? maximal.first : nil
    }

    private func menuCatalog(_ menu: [AppShortcutMatch]) -> [AppShortcutMatch] {
        Array(AppShortcutLookup.suggestions(from: menu, terms: [latest]).prefix(16))
    }

    private func selectedTitle(id: Int?, name: String?, in menu: [AppShortcutMatch]) -> String? {
        guard let id else { return name }
        let rows = menuCatalog(menu)
        guard id > 0, rows.indices.contains(id - 1) else { return nil }
        return rows[id - 1].command
    }

    private func prepare(_ plan: AppleIntelligenceDraftPlan) throws -> String {
        let result = try AppleIntelligenceDraft.makeAttributedImport(plan: plan, models: scope.models, target: target,
                                                                    current: current, sources: [:], restoringFrom: original)
        let start: ProfileStartingPoint?
        if case .newProfile(_, _, let startingPoint) = target { start = startingPoint } else { start = nil }
        let review = AppleIntelligenceDraftReview(models: scope.models, current: current, incoming: result.imported.settings,
                                                  shortcutSources: result.sources, startingPoint: start)
        let updated = SettingsMerge(current: current, incoming: result.imported.settings).settings
        let profileID = result.imported.settings.profiles.first?.id
        guard !review.rows.isEmpty else { throw AppleIntelligenceDraft.DraftError.noChanges }
        return review.rows.map { row in
            let trigger = AppleIntelligenceDraftReview.triggerKey(row.id)
            let before = action(for: trigger, device: row.model)
            let map = updated.bindings(for: row.model, profileID: profileID)
            let after: BindingAction?
            if let input = scope.physicalControl(trigger, on: row.model) {
                after = map[input]
            } else {
                after = updated.combinationActions(for: row.model, profileID: profileID).first {
                    $0.key.codingKey.stringValue == trigger
                }?.value
            }
            let key = "\(targetName)/\(row.model.rawValue)/\(trigger) (\(row.title))"
            return "\(key): \(row.before) -> \(row.after); before \(Self.metadata(before)); after \(Self.metadata(after)); source: \(row.shortcutSource?.command ?? "-")"
        }.joined(separator: "\n")
    }

    private func references(of plan: AppleIntelligenceDraftPlan) -> [String] {
        plan.edits.map(\.trigger) + (plan.physicalTransfers ?? []).flatMap { [$0.source.key, $0.destination.key] }
    }

    private static func metadata(_ action: BindingAction?) -> String {
        guard let action else { return "unassigned" }
        return "action=\(action.kind.rawValue) label=\(json(action.note ?? "")) repeat=\(action.repeatsWhileHeld) interval=\(action.repeatIntervalMilliseconds.map(String.init) ?? "-")"
    }

    private func contextText(menu: [AppShortcutMatch], previous: [AppShortcutMatch]) -> String {
        var records: [String] = ["Preset: \(targetName)", "Reference hardware: \(scope.reference.name)"]
        let aliases = WheelButtonPosition.allCases.map { "\($0.controlKey)=button-\($0.number(on: scope.reference))" }.joined(separator: ", ")
        records.append("Hardware position IDs: \(aliases)")
        let literalControls = grounding.literalControlReferences
        if !literalControls.isEmpty { records.append("Exact hardware references in the request: " + literalControls.joined(separator: ", ")) }
        let literalKeys = grounding.literalShortcutReferences
        if !literalKeys.isEmpty { records.append("Exact key references in the request: " + literalKeys.joined(separator: ", ")) }
        let quotes = AssistantRequestSyntax.quotedRanges(in: latest).prefix(4).map { String(latest[$0].dropFirst().dropLast()) }
        if !quotes.isEmpty { records.append("Complete quoted operands: " + Self.json(quotes.map { String($0.prefix(160)) })) }
        for device in scope.devices {
            records.append("Hardware \(device.model.rawValue) / \(device.model.name) / buttons 1–\(device.model.buttonCount)")
            if let focus = device.focusedTrigger { records.append("Preview selection: \(focus)") }
            if !device.changedTriggers.isEmpty {
                let staged = device.changedTriggers.prefix(10).map { key in
                    let binding = action(for: key, device: device.model)
                    return "\(key): \(binding?.summary ?? "unassigned"); \(Self.metadata(binding))"
                }
                records.append("Currently staged typed bindings: " + staged.joined(separator: " | "))
                if let modifierContext, device.model == scope.reference {
                    records.append("A staged binding refers to \(modifierContext.trigger). Keep the native key and the original label and repeat when changing modifiers.")
                }
            }
            records += DraftMappingContext.mappingDescriptions(
                for: device.model, bindings: device.bindings, combinations: device.combinations,
                current: current, latestRequest: latest, changedTriggers: device.changedTriggers, focusedTrigger: device.focusedTrigger,
                characterBudget: 1350 / max(1, scope.devices.count), menu: menu
            )
        }
        let titles = menuCatalog(menu).enumerated().map { "\($0.offset + 1)=\(String($0.element.command.prefix(65)))" }
        if !titles.isEmpty {
            let heading = bundleID == nil ? "Available standard macOS commands: " : "Available menu commands: "
            records.append(heading + titles.joined(separator: " | "))
        }
        if !previous.isEmpty {
            records.append("Previous reply options: " + previous.enumerated().map {
                "\($0.offset + 1)=\($0.element.command) (\($0.element.shortcut.label), \( ($0.element.menuPath ?? []).joined(separator: " › ")))"
            }.joined(separator: " | "))
        }
        let history = DraftMappingContext.conversationHistory(messages.dropLast(), characterLimit: 560)
        if !history.isEmpty { records.append("Recent dialogue: \(history)") }
        return records.joined(separator: "\n")
    }

    private func verifiedQuery(_ evidence: String?) -> String? {
        guard let evidence = evidence?.trimmingCharacters(in: .whitespacesAndNewlines),
              !evidence.isEmpty, evidence.utf8.count <= 220,
              latest.range(of: evidence, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                || AssistantRequestSyntax.quotedRanges(in: latest).contains(where: {
                    AssistantRequestSyntax.operand(latest[$0]) == evidence
                }) else { return nil }
        return evidence
    }

    private func verbatimQuote(_ value: String) -> Bool {
        AssistantRequestSyntax.quotedRanges(in: latest).contains { range in
            let text = latest[range]
            return text.count >= 2 && String(text.dropFirst().dropLast()) == value
        }
    }

    private func isTextPayload(_ value: String?) -> Bool {
        guard let value, verbatimQuote(value), value != AssistantRequestSyntax.instructionAndNote(latest).note else { return false }
        return !ShuttleRequestGrounding(request: AssistantRequestSyntax.unquotedText(latest),
                                        focus: scope.focus, model: scope.reference).hasLiteralKey
    }

    static func canonical(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    static func contains(_ phrase: String, in text: String) -> Bool {
        let phrase = canonical(phrase)
        guard !phrase.isEmpty else { return false }
        return (" " + canonical(text) + " ").contains(" " + phrase + " ")
    }

    private static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    static func keyboardLayout() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return withExtendedLifetime(source) { Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String }
    }

    private func actionIssue(_ detail: String) -> Validation { .init(reason: .missingAction, detail: detail) }
    private func controlIssue(_ detail: String) -> Validation { .init(reason: .missingControl, detail: detail) }

    private func emit(_ stage: String, _ outcome: String, _ references: [String] = []) {
        stages?(.init(stage: stage, outcome: outcome, references: references))
    }

    private func reply(_ reason: Reason, language: String? = nil) -> AppleIntelligenceDraftPlan {
        trace?(.route(.reply))
        trace?(.clarification(reason))
        emit("preview", "clarified", [reason.rawValue])
        return .init(edits: [], clarification: question(reason, language: language))
    }

    private func question(_ reason: Reason, language: String? = nil) -> String {
        Self.question(reason, language: language)
    }

    static func question(_ reason: Reason, language: String?) -> String {
        let index: Int
        switch reason {
        case .missingControl, .incompatibleControl: index = 0
        case .missingAction: index = 1
        case .missingProfile: index = 2
        case .ambiguousShortcut: index = 3
        case .unverifiedShortcut: index = 4
        case .missingApp: index = 5
        }
        switch language?.lowercased().prefix(2) {
        case "fr":
            return ["Quelle commande dois-je modifier ?", "Que doit faire cette commande ?", "Quel profil enregistré dois-je utiliser ?",
                    "Quel raccourci voulez-vous utiliser ?", "Je n’ai pas pu vérifier ce raccourci.", "À quelle application appartient ce raccourci ?"][index]
        case "es":
            return ["¿Qué control debo cambiar?", "¿Qué debe hacer el control?", "¿Qué perfil guardado debo usar?",
                    "¿Qué atajo quieres usar?", "No he podido verificar este atajo.", "¿A qué aplicación pertenece este atajo?"][index]
        case "de":
            return ["Welches Bedienelement soll ich ändern?", "Was soll das Bedienelement tun?", "Welches gespeicherte Profil soll ich verwenden?",
                    "Welches Tastenkürzel möchtest du verwenden?", "Ich konnte dieses Tastenkürzel nicht verifizieren.",
                    "Zu welcher App gehört dieses Tastenkürzel?"][index]
        default:
            return [String(localized: "Which control should I change?"), String(localized: "What should the control do?"),
                    String(localized: "Which saved preset should I use?"), String(localized: "Which shortcut option should I use?"),
                    String(localized: "I couldn’t verify that shortcut."), String(localized: "Which application is the shortcut for?")][index]
        }
    }

    private func ask(_ input: ModelInput) async throws -> ModelOutput {
        try await Self.requestModel(input, provider: model, trace: trace, stages: stages)
    }
}
