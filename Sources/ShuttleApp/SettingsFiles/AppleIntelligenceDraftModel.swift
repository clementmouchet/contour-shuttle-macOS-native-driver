import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

struct AppleIntelligenceDraftActivity: Equatable, Sendable {
    typealias Reporter = @Sendable (Self) async -> Void

    enum Stage: Equatable, Sendable {
        case readingPreset, readingMenus, interpreting, lookingUpShortcuts, readingHelp
        case planning, checkingBindings, reviewing, revising, preparingPreview

        var title: String {
            switch self {
            case .readingPreset: String(localized: "Reading preset")
            case .readingMenus: String(localized: "Reading app menus")
            case .interpreting: String(localized: "Interpreting request")
            case .lookingUpShortcuts: String(localized: "Checking shortcuts")
            case .readingHelp: String(localized: "Searching bundled Help")
            case .planning: String(localized: "Planning changes")
            case .checkingBindings: String(localized: "Checking bindings")
            case .reviewing: String(localized: "Reviewing changes")
            case .revising: String(localized: "Revising draft")
            case .preparingPreview: String(localized: "Preparing Preview")
            }
        }
    }

    let stage: Stage
    let detail: String?

    init(_ stage: Stage, detail: String? = nil) {
        self.stage = stage
        self.detail = detail
    }
}

enum AppleIntelligenceDraftModel {
    enum Strategy: String, Sendable {
        case current, specialists

        static var configured: Self {
            UserDefaults.standard.string(forKey: "ShuttleOSSAssistantPlanner").flatMap(Self.init(rawValue:)) ?? .current
        }
    }

    struct DeviceContext {
        let model: ShuttleModel
        let bindings: DeviceBindings
        let combinations: [ShuttleCombination: BindingAction]
        let changedTriggers: [String]
        let focusedTrigger: String?
    }

    static var unavailableReason: String? {
        #if arch(x86_64)
        return unsupportedIntelMessage
        #else
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            return availabilityMessage(for: SystemLanguageModel.default.availability)
        }
        #endif
        return unsupportedMessage
        #endif
    }

    struct ShortcutSources {
        let menu: @Sendable (String) async -> DriverResponse
        let catalog: @Sendable (String) async -> [AppShortcutMatch]
        let documentation: @Sendable (String, String) async -> [AppShortcutMatch]

        static let live = Self(
            menu: { await AppShortcutLookup.menuShortcuts($0) },
            catalog: { await AppShortcutDocumentation.catalog(bundleID: $0) },
            documentation: { await AppShortcutDocumentation.lookUp(bundleID: $0, query: $1) }
        )
    }

    enum Route: String, Equatable, Sendable { case literalEdit, draft, transfer, lookup, reply, wheelLayout }
    enum ClarificationReason: String, Equatable, Decodable, Sendable {
        case missingControl, missingAction, missingProfile, incompatibleControl, ambiguousShortcut, missingApp, unverifiedShortcut
    }
    enum Trace: Equatable, Sendable {
        case modelCall
        case route(Route)
        case clarification(ClarificationReason)
    }

    typealias ModelRequest = AppleIntelligenceDraftPlanner.Input
    typealias Model = @Sendable (ModelRequest) async throws -> AppleIntelligenceDraftPlanner.GeneratedDraft
    typealias Tracer = @Sendable (Trace) -> Void

    static func generate(
        messages: [AppleIntelligenceDraftMessage], model: ShuttleModel, targetName: String, targetBundleID: String? = nil,
        current: MappingSettings,
        bindings: DeviceBindings, combinations: [ShuttleCombination: BindingAction], changedTriggers: [String] = [],
        focusedTrigger: String? = nil, shortcutSources: ShortcutSources = .live, interpretation: Model? = nil,
        trace: Tracer? = nil, target: AppleIntelligenceDraftTarget? = nil, restoringFrom: MappingSettings? = nil,
        allowsModel: Bool = true, strategy: Strategy = .configured, stages: AssistantSpecialistStage.Reporter? = nil,
        specialistModel: ShuttleAssistantSpecialists.Model? = nil
    ) async throws -> AppleIntelligenceDraftPlan {
        try await generate(
            messages: messages,
            devices: [.init(model: model, bindings: bindings, combinations: combinations,
                            changedTriggers: changedTriggers, focusedTrigger: focusedTrigger)],
            targetName: targetName, targetBundleID: targetBundleID, current: current, shortcutSources: shortcutSources,
            model: interpretation, trace: trace, target: target, restoringFrom: restoringFrom, allowsModel: allowsModel,
            strategy: strategy, stages: stages, specialistModel: specialistModel
        )
    }

    static func generate(
        messages: [AppleIntelligenceDraftMessage], devices: [DeviceContext], targetName: String,
        targetBundleID: String? = nil, current: MappingSettings, referenceModel: ShuttleModel? = nil,
        activity: AppleIntelligenceDraftActivity.Reporter? = nil,
        progress: (@Sendable (PresetEditStage) async -> Void)? = nil, shortcutSources: ShortcutSources = .live,
        model: Model? = nil, trace: Tracer? = nil, target: AppleIntelligenceDraftTarget? = nil,
        restoringFrom: MappingSettings? = nil, allowsModel: Bool = true, strategy: Strategy = .configured,
        stages: AssistantSpecialistStage.Reporter? = nil, specialistModel: ShuttleAssistantSpecialists.Model? = nil
    ) async throws -> AppleIntelligenceDraftPlan {
        let models = devices.map(\.model)
        guard let first = models.first, Set(models).count == models.count else { throw DraftModelError.invalidResponse }
        try Task.checkCancellation()
        let requested = messages.last(where: { $0.role == .user })?.text ?? ""
        let editTarget = target ?? .existing(profileID: nil)
        let localRequest = if case .existing(profileID: nil) = editTarget, targetBundleID == nil {
            await PresetEditPlanner.removingAllApplicationsQualifier(from: requested)
        } else {
            requested
        }
        let scope = ShuttleDraftControlScope(devices: devices, reference: referenceModel ?? first, request: localRequest)
        if strategy == .specialists, allowsModel {
            return try await ShuttleAssistantSpecialists(
                messages: messages, scope: scope, target: editTarget, targetName: targetName,
                bundleID: targetBundleID, current: current, original: restoringFrom, sources: shortcutSources,
                activity: activity, progress: progress, trace: trace, stages: stages, model: specialistModel
            ).run()
        }
        let request = scope.request
        let grounding = ShuttleRequestGrounding(request: request, focus: scope.focus, model: scope.reference)
        let lookup = ShuttleDraftShortcutLookup.forTarget(
            editTarget, bundleID: targetBundleID, sources: shortcutSources, activity: activity, progress: progress
        )
        let priorReply = messages.dropLast().last
        let previous = lookup != nil && priorReply?.role == .assistant ? priorReply?.shortcuts ?? [] : []
        guard !scope.devices.isEmpty, !scope.hasUnavailableDevices else {
            trace?(.route(.reply))
            trace?(.clarification(.missingControl))
            return .init(edits: [], clarification: String(localized: "Select the requested Shuttle models to draft their mappings."))
        }
        await activity?(.init(.interpreting))
        if grounding.negatesRequestedEdit, !grounding.allowsLookup {
            trace?(.route(.reply))
            return clarification(.missingAction, trace: trace)
        }

        do {
            let plan: AppleIntelligenceDraftPlan
            if grounding.explicitShortcutChoice == nil, let edits = grounding.explicitEdits(), !edits.isEmpty {
                trace?(.route(.literalEdit))
                plan = .init(edits: try scope.models.flatMap { model in try edits.map { try scope.remap($0, to: model) } })
            } else if let transfers = grounding.explicitTransfers(), !transfers.isEmpty {
                trace?(.route(.transfer))
                let edits = try scope.models.flatMap { model in try transfers.map { try scope.remap($0, to: model) } }
                plan = try transferPlan(edits, scope: scope, target: editTarget)
            } else if let described = try grounding.describedTransfer(scope: scope, target: editTarget) {
                switch described {
                case .transfer(let transfers):
                    trace?(.route(.transfer))
                    plan = .init(edits: [], physicalTransfers: transfers)
                case .clarification(let question):
                    trace?(.route(.reply))
                    trace?(.clarification(.missingControl))
                    return .init(edits: [], clarification: question)
                }
            } else if let contextual = contextualTransfer(grounding, scope: scope, target: editTarget, restoringFrom: restoringFrom) {
                trace?(.route(.transfer))
                plan = contextual
            } else if ShuttleDraftShortcutSyntax.overview(request) {
                trace?(.route(.lookup))
                plan = try await shortcutAnswer(command: nil, alternate: nil, topic: nil, lookup: lookup, trace: trace)
            } else if let command = ShuttleDraftShortcutSyntax.question(request), grounding.mentionedControls.isEmpty {
                trace?(.route(.lookup))
                plan = try await shortcutAnswer(command: command, alternate: nil, topic: nil, lookup: lookup, trace: trace)
            } else if let mapping = ShuttleDraftShortcutSyntax.mapping(
                request, grounding: grounding, reference: scope.reference, focus: scope.focus,
                hasLinkedApp: targetBundleID != nil && lookup != nil, standardShortcuts: lookup?.standardShortcuts ?? []
            ) {
                trace?(.route(.draft))
                guard let lookup else { return clarification(.missingApp, trace: trace) }
                let binding: ShuttleDraftShortcutSyntax.Binding
                switch mapping.binding {
                case .choice(let number):
                    guard number > 0, number <= previous.count else {
                        return lookup.unverified(trace: trace)
                    }
                    binding = .previous(previous[number - 1])
                case .command(let command):
                    binding = .named(command, alternate: nil)
                }
                switch try await lookup.resolve(binding, trace: trace) {
                case .reply(let reply): return reply
                case .match(let match):
                    let edit = ShuttleDraftEdit(trigger: mapping.trigger, action: "shortcut", matchedShortcut: match,
                                                note: mapping.note)
                    plan = .init(edits: try scope.models.map { try scope.remap(edit, to: $0) })
                }
            } else if ShuttleDraftShortcutSyntax.wheelLayout(request) {
                trace?(.route(.wheelLayout))
                plan = try await wheelLayout(scope: scope, topic: nil, lookup: lookup, trace: trace)
            } else if readsCurrentDraft(request) {
                trace?(.route(.reply))
                return .init(edits: [], clarification: DraftMappingContext.describeDraft(scope.devices))
            } else if grounding.hasEditEvidence, grounding.hasLiteralKey, grounding.mentionedControls.isEmpty,
                      !request.contains(#/(?i)\b(?:shuttle|ring|zone|transition|detent|jog|wheel)\b/#) {
                trace?(.route(.reply))
                return clarification(.missingControl, trace: trace)
            } else if grounding.hasEditEvidence, !grounding.hasLiteralKey, !grounding.mentionedControls.isEmpty,
                      request.contains(#/(?i)\b(?:different|new|another) (?:keyboard )?shortcut[.!?]?\s*$/#) {
                trace?(.route(.reply))
                trace?(.clarification(.missingAction))
                return .init(edits: [], clarification: String(localized: "Which shortcut should the control send?"))
            } else {
                guard allowsModel else {
                    trace?(.route(.reply))
                    return clarification(grounding.mentionedControls.isEmpty ? .missingControl : .missingAction, trace: trace)
                }
                await progress?(.planning)
                let detail = ListFormatter.localizedString(byJoining: scope.models.map(\.name))
                await activity?(.init(scope.devices.contains { !$0.changedTriggers.isEmpty } ? .revising : .planning, detail: detail))
                let input = AppleIntelligenceDraftPlanner.input(messages: messages, devices: scope.devices, target: targetName,
                                                                current: current, reference: scope.reference, previousChoices: previous,
                                                                grounding: grounding, standardShortcuts: lookup?.standardShortcuts ?? [])
                let draft: AppleIntelligenceDraftPlanner.GeneratedDraft
                if let model {
                    trace?(.modelCall)
                    draft = try await model(input)
                } else {
                    #if canImport(FoundationModels)
                    if #available(macOS 26.0, *) {
                        let systemModel = SystemLanguageModel.default
                        if let message = availabilityMessage(for: systemModel.availability) {
                            throw DraftModelError.unavailable(message)
                        }
                        trace?(.modelCall)
                        draft = try await AppleIntelligenceDraftPlanner.infer(
                            input, models: scope.models, kinds: modelIntents(grounding),
                            previousChoiceCount: previous.count, model: systemModel
                        )
                    } else {
                        throw DraftModelError.unavailable(unsupportedMessage)
                    }
                    #else
                    throw DraftModelError.unavailable(unsupportedMessage)
                    #endif
                }
                try Task.checkCancellation()
                plan = try await interpret(draft, scope: scope, grounding: grounding, current: current, target: editTarget,
                                           lookup: lookup, previous: previous, trace: trace)
            }
            return try await checked(plan, scope: scope, current: current, target: editTarget, restoringFrom: restoringFrom,
                                     activity: activity, progress: progress, trace: trace)
        } catch let error as DraftModelError where error.isButtonPlacementError {
            trace?(.clarification(.incompatibleControl))
            return .init(edits: [], clarification: error.localizedDescription)
        }
    }

    private static func checked(
        _ plan: AppleIntelligenceDraftPlan, scope: ShuttleDraftControlScope, current: MappingSettings,
        target: AppleIntelligenceDraftTarget, restoringFrom: MappingSettings?,
        activity: AppleIntelligenceDraftActivity.Reporter?, progress: (@Sendable (PresetEditStage) async -> Void)?, trace: Tracer?
    ) async throws -> AppleIntelligenceDraftPlan {
        let count = plan.edits.count + (plan.physicalTransfers?.count ?? 0)
        guard count > 0 else { return plan }
        await progress?(.reviewing)
        await activity?(.init(.checkingBindings, detail: count == 1 ? String(localized: "Checking one proposed change.")
            : String(localized: "Checking \(count) proposed changes.")))
        do {
            try Task.checkCancellation()
            if let transfers = plan.physicalTransfers, !transfers.isEmpty {
                try AppleIntelligenceDraft.validatePhysicalTransfers(transfers, target: target, current: current,
                                                                     restoringFrom: restoringFrom)
            }
            for device in scope.devices {
                let edits = plan.edits.filter { $0.model == device.model || ($0.model == nil && scope.devices.count == 1) }
                if !edits.isEmpty {
                    try AppleIntelligenceDraft.validateCandidate(edits, model: device.model, bindings: device.bindings,
                                                                combinations: device.combinations, current: current)
                }
            }
            await activity?(.init(.reviewing))
            var grounded = plan
            grounded.usesRequestedNotesOnly = true
            return grounded
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            trace?(.clarification(.incompatibleControl))
            return .init(edits: [], clarification: error.localizedDescription)
        }
    }

    private static func interpret(
        _ draft: AppleIntelligenceDraftPlanner.GeneratedDraft, scope: ShuttleDraftControlScope,
        grounding: ShuttleRequestGrounding, current: MappingSettings, target: AppleIntelligenceDraftTarget,
        lookup: ShuttleDraftShortcutLookup?, previous: [AppShortcutMatch], trace: Tracer?
    ) async throws -> AppleIntelligenceDraftPlan {
        let request = scope.request
        switch draft.kind {
        case .reply:
            trace?(.route(.reply))
            if let text = draft.message?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
               text.localizedCaseInsensitiveCompare(request) != .orderedSame {
                if let missing = draft.missing { trace?(.clarification(missing)) }
                return .init(edits: [], clarification: text)
            }
            return clarification(draft.missing ?? .missingAction, trace: trace)
        case .lookup:
            guard grounding.allowsLookup else {
                trace?(.route(.reply))
                return clarification(grounding.mentionedControls.isEmpty ? .missingControl : .missingAction, trace: trace)
            }
            trace?(.route(.lookup))
            let command = draft.lookup?.command
            if let command, !groundedCommand(command, evidence: draft.lookup?.evidence, grounding: grounding) {
                return clarification(.unverifiedShortcut, trace: trace)
            }
            return try await shortcutAnswer(command: command, alternate: draft.lookup?.alternateMenuTitle,
                                            topic: draft.lookup?.topic, lookup: lookup, trace: trace)
        case .wheelLayout:
            guard ShuttleDraftShortcutSyntax.wheelLayout(request) else {
                trace?(.route(.reply))
                return clarification(.missingAction, trace: trace)
            }
            trace?(.route(.wheelLayout))
            return try await wheelLayout(scope: scope, topic: draft.lookup?.topic, lookup: lookup, trace: trace)
        case .transfer:
            trace?(.route(.transfer))
            let transfers = draft.transfers ?? []
            guard transfers.count <= 12, !transfers.isEmpty, !grounding.hasLiteralKey,
                  let kind = grounding.transferIntent else { return clarification(.missingAction, trace: trace) }
            var edits: [ShuttleDraftEdit] = []
            for transfer in transfers {
                guard transfer.kind == kind else { return clarification(.missingAction, trace: trace) }
                let models = scope.targets(for: transfer.model)
                guard !models.isEmpty else { return clarification(.missingControl, trace: trace) }
                let numbering = numberingModel(transfer.referenceDevice, models: models, scope: scope)
                let evidence = ShuttleRequestGrounding(request: request, focus: scope.focus, model: numbering)
                guard let source = evidence.control(transfer.source, evidence: transfer.sourceEvidence),
                      let destination = evidence.control(transfer.destination, evidence: transfer.destinationEvidence),
                      source != destination else { return clarification(.missingControl, trace: trace) }
                if kind != .swap, evidence.mentionedControls.count == 2,
                   evidence.mentionedControls.first != source,
                   !request.contains(#/(?i)\b(?:from|depuis|desde|von)\b/#) {
                    return clarification(.missingControl, trace: trace)
                }
                let edit = ShuttleDraftEdit(trigger: destination, action: kind.rawValue, value: source)
                edits += try models.map { try scope.remap(edit, to: $0, numbering: numbering, exactNumber: scope.literalNumbers) }
            }
            return try transferPlan(edits, scope: scope, target: target)
        case .edit:
            trace?(.route(.draft))
            let edits = draft.edits ?? []
            let option = ShuttleDraftShortcutSyntax.selectedOption(in: request)
            guard grounding.hasEditEvidence || option != nil,
                  edits.count <= 36, !edits.isEmpty else {
                return clarification(grounding.mentionedControls.isEmpty ? .missingControl : .missingAction, trace: trace)
            }
            var operations: [ShuttleDraftEdit] = []
            for edit in edits {
                let models = scope.targets(for: edit.model)
                guard !models.isEmpty else { return clarification(.missingControl, trace: trace) }
                let numbering = numberingModel(edit.referenceDevice, models: models, scope: scope)
                let evidence = ShuttleRequestGrounding(request: request, focus: scope.focus, model: numbering)
                let rawTarget = edit.control == "focusedControl" ? scope.focus : edit.control
                guard let rawTarget, let control = groundedControl(rawTarget, evidence: edit.targetEvidence,
                                                                  in: request, focus: scope.focus, model: numbering,
                                                                  grounding: evidence) else {
                    return clarification(.missingControl, trace: trace)
                }
                let repeatRequest = request.contains(#/(?i)\b(?:repeat\w*|r[ée]p[ée]t\w*|wiederhol\w*|repet\w*)\b/#)
                var operation = ShuttleDraftEdit(trigger: control, action: edit.action.kind,
                                                 repeats: repeatRequest ? edit.repeats : nil, note: evidence.note(edit.note))
                switch edit.action.kind {
                case "shortcut":
                    guard let key = evidence.shortcut(edit.action.value, evidence: edit.action.evidence) else {
                        return clarification(.missingAction, trace: trace)
                    }
                    operation.value = key
                case "appShortcut", "appCommand":
                    let binding: ShuttleDraftShortcutSyntax.Binding
                    if edit.action.kind == "appShortcut" {
                        guard let option, option == edit.action.shortcut, option > 0, option <= previous.count else {
                            return clarification(.unverifiedShortcut, trace: trace)
                        }
                        binding = .previous(previous[option - 1])
                    } else {
                        guard let command = edit.action.value, groundedCommand(command, evidence: edit.action.evidence, grounding: evidence),
                              evidence.shortcut(command) == nil else { return clarification(.unverifiedShortcut, trace: trace) }
                        let isQuotedStandardLookup: Bool
                        if case .existing(profileID: nil) = target {
                            isQuotedStandardLookup = AssistantRequestSyntax.quotedRanges(in: request).contains { range in
                                AssistantRequestSyntax.operand(request[range])
                                    .compare(command, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
                            }
                        } else {
                            isQuotedStandardLookup = false
                        }
                        binding = .named(command, alternate: isQuotedStandardLookup ? nil : edit.action.alternateMenuTitle)
                    }
                    guard let lookup else { return clarification(.missingApp, trace: trace) }
                    switch try await lookup.resolve(binding, trace: trace) {
                    case .reply(let reply): return reply
                    case .match(let match):
                        operation.action = "shortcut"
                        operation.matchedShortcut = match
                    }
                case "none":
                    guard request.contains(#/(?i)\b(?:clear|unassign|remove|erase|efface|supprime|entferne|borra|quita)\b/#) else {
                        return clarification(.missingAction, trace: trace)
                    }
                default:
                    guard let value = nativeActionValue(edit.action, in: request, grounding: evidence, current: current) else {
                        return clarification(.missingAction, trace: trace)
                    }
                    operation.value = value
                }
                for target in models {
                    let mapped = try scope.remap(operation, to: target, numbering: numbering, exactNumber: scope.literalNumbers)
                    // A repeated model output needs one edit. Keep conflicting edits for draft validation.
                    if !operations.contains(mapped) { operations.append(mapped) }
                }
            }
            return .init(edits: operations)
        }
    }

    private static func nativeActionValue(
        _ action: AppleIntelligenceDraftPlanner.Edit.Action, in request: String, grounding: ShuttleRequestGrounding,
        current: MappingSettings
    ) -> String? {
        guard let value = action.value, ActionKind(rawValue: action.kind) != nil,
              action.evidence.map(grounding.containsEvidence) ?? true else { return nil }
        switch ActionKind(rawValue: action.kind) {
        case .scroll:
            guard !grounding.hasLiteralKey, request.contains(#/(?i)\b(?:scroll\w*|defil\w*|défil\w*|desplaz\w*)\b/#) else { return nil }
            let directions = request.matches(of: #/(?i)\bscroll(?:ing)?\s+(up|down|left|right)\b/#).map { $0.1.lowercased() }
            return directions.isEmpty || directions.contains(value) ? value : nil
        case .typeText:
            let quoted = request.matches(of: #/(?i)\b(?:type|insert text|saisis|tape|tippe|escribe)\s+(?:"([^"]*)"|“([^”]*)”|'([^']*)'|‘([^’]*)’|«([^»]*)»)/#)
                .compactMap { [$0.1, $0.2, $0.3, $0.4, $0.5].compactMap { $0 }.first.map(String.init) }
            if !quoted.isEmpty { return quoted.contains(value) ? value : nil }
            return request.contains(#/(?i)\b(?:type|insert text|saisis|tape|tippe|escribe)\b/#) && grounding.containsEvidence(value)
                ? value : nil
        case .modifier:
            return request.contains(#/(?i)\b(?:hold|held|maintenir|maintiens|halten|mantener)\b/#) && !grounding.hasLiteralKey ? value : nil
        case .system:
            guard let system = SystemAction(rawValue: value),
                  grounding.containsEvidence(system.title) || grounding.containsEvidence(value) || action.evidence != nil else { return nil }
        case .mouse:
            guard let mouse = MouseAction(rawValue: value),
                  grounding.containsEvidence(mouse.title) || grounding.containsEvidence(value) || action.evidence != nil else { return nil }
        case .macro:
            guard current.macros?.contains(where: {
                ($0.id == value || $0.name == value) && (grounding.containsEvidence($0.name) || grounding.containsEvidence($0.id))
            }) == true else { return nil }
        case .switchProfile:
            guard request.contains(#/(?i)\b(?:switch|cycle|profile|profil|perfil)\b/#),
                  grounding.containsEvidence(value) || current.profile(withID: value).map({ grounding.containsEvidence($0.name) }) == true
            else { return nil }
        case .openApplication, .openWebsite:
            guard grounding.containsEvidence(value) else { return nil }
        default:
            return nil
        }
        return value
    }

    private static func numberingModel(
        _ proposed: ShuttleModel?, models: [ShuttleModel], scope: ShuttleDraftControlScope
    ) -> ShuttleModel {
        if let proposed, scope.explicitlyMentions(proposed) { return proposed }
        if scope.models.count == 1 { return scope.reference }
        return models.count == 1 ? models.first ?? scope.reference : scope.reference
    }

    private static func transferPlan(
        _ edits: [ShuttleDraftEdit], scope: ShuttleDraftControlScope, target: AppleIntelligenceDraftTarget
    ) throws -> AppleIntelligenceDraftPlan {
        let profileID: String?
        if case .existing(let id) = target { profileID = id } else { profileID = nil }
        var remaining: [ShuttleDraftEdit] = []
        var transfers: [ShuttlePhysicalBindingTransfer] = []
        for edit in edits {
            guard let model = edit.model, let sourceKey = edit.value,
                  let kind = ShuttlePhysicalBindingTransfer.Kind(rawValue: edit.action) else { throw DraftModelError.invalidResponse }
            if let source = scope.physicalControl(sourceKey, on: model),
               let destination = scope.physicalControl(edit.trigger, on: model) {
                transfers.append(.init(kind: kind, model: model, profileID: profileID, source: source, destination: destination))
            } else {
                remaining.append(edit)
            }
        }
        return .init(edits: remaining, physicalTransfers: transfers.isEmpty ? nil : transfers)
    }

    private static func contextualTransfer(
        _ grounding: ShuttleRequestGrounding, scope: ShuttleDraftControlScope, target: AppleIntelligenceDraftTarget,
        restoringFrom: MappingSettings?
    ) -> AppleIntelligenceDraftPlan? {
        guard !grounding.hasLiteralKey, grounding.referencesSameAssignment || grounding.asksToRestoreSource else { return nil }
        guard case .existing(let profileID) = target else { return nil }
        let staged = scope.devices.filter { !$0.changedTriggers.isEmpty }
        guard !staged.isEmpty, staged.allSatisfy({ Set($0.changedTriggers).count == 1 }) else { return nil }
        let explicitDestination = grounding.referencesSameShortcutOnly ? grounding.sameShortcutDestination
            : (grounding.mentionedControls.count == 1 ? grounding.mentionedControls.first : nil)
        var transfers: [ShuttlePhysicalBindingTransfer] = []
        for device in staged {
            guard let key = device.changedTriggers.first,
                  let source = scope.physicalControl(key, on: device.model) else { return nil }
            let destination: ShuttleControl
            let kind: ShuttlePhysicalBindingTransfer.Kind
            if restoringFrom != nil, grounding.referencesOppositeDirection, grounding.asksToRestoreSource,
               grounding.mentionedControls.isEmpty, case .jog(let direction) = source {
                destination = .jog(-direction)
                kind = .move
            } else if grounding.referencesSameAssignment, let raw = explicitDestination,
                      let mapped = try? DraftControlPlacement.remappedTrigger(raw, from: scope.reference, on: device.model),
                      let control = scope.physicalControl(mapped, on: device.model), control != source {
                destination = control
                kind = .copy
            } else {
                return nil
            }
            transfers.append(.init(kind: kind, model: device.model, profileID: profileID, source: source,
                                   destination: destination, restoresSource: kind == .move,
                                   copiesShortcutOnly: kind == .copy && grounding.referencesSameShortcutOnly))
        }
        return .init(edits: [], physicalTransfers: transfers)
    }

    private static func shortcutAnswer(
        command: String?, alternate: String?, topic: String?, lookup: ShuttleDraftShortcutLookup?, trace: Tracer?
    ) async throws -> AppleIntelligenceDraftPlan {
        guard let lookup, lookup.hasLinkedApp else { return clarification(.missingApp, trace: trace) }
        let matches = if let command {
            try await lookup.lookUp(command, alternate: alternate)
        } else {
            try await lookup.overview(topic: topic)
        }
        guard !matches.isEmpty else { return lookup.unverified(command: command, trace: trace) }
        if command != nil, ShuttleDraftShortcutLookup.distinctKeys(matches) { trace?(.clarification(.ambiguousShortcut)) }
        return .init(edits: [], shortcutAnswer: Array(matches.prefix(6)))
    }

    private static func wheelLayout(
        scope: ShuttleDraftControlScope, topic: String?, lookup: ShuttleDraftShortcutLookup?, trace: Tracer?
    ) async throws -> AppleIntelligenceDraftPlan {
        guard let lookup, lookup.hasLinkedApp else { return clarification(.missingApp, trace: trace) }
        let matches = try await lookup.overview(topic: topic)
        guard !matches.isEmpty else { return lookup.unverified(trace: trace) }
        let confirmed = matches.filter { match in
            let equivalents = matches.filter { $0.command == match.command }
            return !ShuttleDraftShortcutLookup.distinctKeys(equivalents)
        }
        guard !confirmed.isEmpty else { return clarification(.ambiguousShortcut, trace: trace) }
        return DraftShortcuts.suggestedWheelLayout(devices: scope.devices, shortcuts: confirmed)
    }

    private static func groundedControl(
        _ control: String, evidence: String?, in request: String, focus: String?, model: ShuttleModel,
        grounding: ShuttleRequestGrounding
    ) -> String? {
        if let target = grounding.control(control, evidence: evidence) { return target }
        let clauses = request.split(whereSeparator: { $0 == "." || $0 == ";" || $0.isNewline })
        guard clauses.count > 1 else { return nil }
        let grounded = clauses.compactMap {
            ShuttleRequestGrounding(request: String($0), focus: focus, model: model).control(control, evidence: evidence)
        }
        return grounded.count == 1 ? grounded.first : nil
    }

    private static func groundedCommand(_ command: String, evidence: String?, grounding: ShuttleRequestGrounding) -> Bool {
        AppShortcutLookup.isValidQuery(command) && grounding.containsEvidence(command)
            && (evidence.map(grounding.containsEvidence) ?? true)
    }

    private static func modelIntents(_ grounding: ShuttleRequestGrounding) -> [AppleIntelligenceDraftPlanner.GeneratedDraft.Kind] {
        if grounding.transferIntent != nil, !grounding.hasLiteralKey { return [.transfer, .reply] }
        if grounding.allowsLookup { return [.lookup, .reply] }
        if grounding.hasEditEvidence { return [.edit, .reply] }
        return [.edit, .transfer, .lookup, .reply]
    }

    private static func readsCurrentDraft(_ request: String) -> Bool {
        request.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: #/(?i)(?:what (?:are you proposing|did you change|changes are staged)|(?:explain|show) (?:me )?(?:the )?(?:current |staged )?draft)[?.]?/#) != nil
    }

    private static func clarification(_ reason: ClarificationReason, trace: Tracer?) -> AppleIntelligenceDraftPlan {
        trace?(.clarification(reason))
        let message = switch reason {
        case .missingControl: String(localized: "Which control should I change?")
        case .missingAction: String(localized: "What should the control do?")
        case .missingProfile: String(localized: "Which saved preset should I use?")
        case .incompatibleControl: String(localized: "Which control should I use for that mapping?")
        case .ambiguousShortcut: String(localized: "I found several shortcuts for that command. Which option should I use?")
        case .missingApp: String(localized: "Link this profile to an application to look up its shortcuts.")
        case .unverifiedShortcut: String(localized: "I couldn’t verify that shortcut. Which keys should the control send?")
        }
        return .init(edits: [], clarification: message)
    }

    private static var unsupportedIntelMessage: String {
        String(localized: "Apple Intelligence is unavailable on Intel Macs.")
    }

    private static var unsupportedMessage: String {
        #if canImport(FoundationModels)
        String(localized: "Drafting with Apple Intelligence requires macOS 26 or later.")
        #else
        String(localized: "Apple Intelligence drafting requires a Shuttle OSS build made with the macOS 26 SDK or later.")
        #endif
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private static func availabilityMessage(for availability: SystemLanguageModel.Availability) -> String? {
        switch availability {
        case .available: return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return String(localized: "Drafting requires a Mac that supports Apple Intelligence.")
            case .appleIntelligenceNotEnabled:
                return String(localized: "Turn on Apple Intelligence in System Settings to draft a preset.")
            case .modelNotReady:
                return String(localized: "The on-device model is getting ready. Try drafting again in a few minutes.")
            @unknown default:
                return String(localized: "The on-device Apple Intelligence model is unavailable.")
            }
        }
    }
    #endif
}

enum DraftModelError: LocalizedError {
    case unavailable(String)
    case generationFailed(String?)
    case reviewFailed
    case invalidResponse
    case unavailableButton(Int, ShuttleModel)
    case unsharedButton(Int, ShuttleModel, ShuttleModel)

    var isButtonPlacementError: Bool {
        switch self {
        case .unavailableButton, .unsharedButton: true
        default: false
        }
    }

    var errorDescription: String? {
        switch self {
        case .unavailable(let message): message
        case .generationFailed(let suggestion):
            suggestion ?? String(localized: "Apple Intelligence couldn’t finish the draft. Try a shorter request with specific controls and actions.")
        case .reviewFailed:
            String(localized: "Apple Intelligence couldn’t review this draft. Try sending the request again.")
        case .invalidResponse:
            String(localized: "Apple Intelligence returned an unreadable draft. Try describing the controls and actions again.")
        case .unavailableButton(let button, let model):
            String(localized: "Which control should I use on \(model.name) for Button \(button)?")
        case .unsharedButton(let button, let reference, let target):
            String(localized: "Which button should I use on \(target.name) to match Button \(button) on \(reference.name)?")
        }
    }
}
