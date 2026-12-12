import Foundation

#if canImport(FoundationModels)
import FoundationModels
#endif

@MainActor
enum PresetEditPlanner {
    enum Outcome {
        case proposal(PresetEditProposal)
        case transfer(PresetEditProposal, [ShuttlePhysicalBindingTransfer])
        case reply(String?, [AppShortcutMatch])
    }

    static func plan(
        messages: [PresetEditMessage], settings: MappingSettings,
        progress: @escaping @Sendable (PresetEditStage) async -> Void,
        shortcutSources: AppleIntelligenceDraftModel.ShortcutSources = .live,
        trace: AppleIntelligenceDraftModel.Tracer? = nil,
        strategy: AppleIntelligenceDraftModel.Strategy = .configured, stages: AssistantSpecialistStage.Reporter? = nil,
        connectedModels: [ShuttleModel] = [], specialistModel: ShuttleAssistantSpecialists.Model? = nil
    ) async throws -> Outcome {
        if strategy == .specialists {
            return try await ShuttleAssistantSpecialists.planWithoutSelection(
                messages: messages, settings: settings, connectedModels: connectedModels, progress: progress,
                sources: shortcutSources, trace: trace, stages: stages, provider: specialistModel
            )
        }
        let requests = messages.filter { $0.role == .user }.suffix(4).map(\.text)
        let latest = requests.last ?? ""
        let selection = selectedProfile(in: settings.profiles, requests: requests)
        let request = selection.map {
            removingQualifiers(from: latest, names: profileNames($0.profile) + ShuttleModel.allCases.map(\.name))
        } ?? latest
        let intent = identityIntent(in: request)
        if intent == .other {
            guard let selection else {
                trace?(.route(.reply))
                trace?(.clarification(.missingProfile))
                return .reply(String(localized: "Which saved preset should I use?"), [])
            }
            var history = messages
            if let index = history.indices.last {
                history[index] = .init(role: .user, text: request)
            }
            return try await bindings(messages: history, profile: selection.profile, scope: deviceScope(messages),
                                      settings: settings, progress: progress, shortcutSources: shortcutSources, trace: trace)
        }
        if let reason = AppleIntelligenceDraftModel.unavailableReason { throw DraftModelError.unavailable(reason) }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            if intent == .copy, let source = namedCopySource(in: settings.profiles, messages: messages),
               let request = explicitDuplicate(latest, source: source, settings: settings) {
                return try await duplicate(request, messages: messages, settings: settings,
                                           allowsModel: true, progress: progress)
            }
            trace?(.modelCall)
            let request = try await route(messages, profiles: PresetCatalog.summaries(in: settings), intent: intent)
            try Task.checkCancellation()
            switch request.kind {
            case .renameProfiles:
                let operations = try (request.renames ?? []).map { edit in
                    guard edit.profile > 0, let profile = settings.profiles[safeIndex: edit.profile - 1],
                          requests.contains(where: { mentions(profileNames(profile), in: $0) }),
                          !edit.name.isEmpty, latest.contains(edit.name) else {
                        throw DraftModelError.invalidResponse
                    }
                    return PresetEditOperation(kind: .renameProfile, profileID: profile.id, name: edit.name)
                }
                return .proposal(.init(operations: operations))
            case .removePrefixes:
                let requests = messages.filter { $0.role == .user }.suffix(4).map(\.text)
                let prefixes = (request.prefixes ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { prefix in
                    !prefix.isEmpty && requests.contains { $0.localizedStandardContains(prefix) }
                }.sorted { $0.count > $1.count }
                let operations = settings.profiles.compactMap { profile -> PresetEditOperation? in
                    for prefix in prefixes {
                        guard let range = profile.name.range(of: prefix, options: [.anchored, .caseInsensitive]),
                              profile.name[range.upperBound...].first?.isWhitespace == true else { continue }
                        let name = profile.name[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty { return .init(kind: .renameProfile, profileID: profile.id, name: name) }
                    }
                    return nil
                }
                if operations.isEmpty {
                    return .reply(String(localized: "No saved profile names begin with those prefixes."), [])
                }
                return .proposal(.init(operations: operations))
            case .duplicateProfile, .tailoredCopy:
                return try await duplicate(request, messages: messages, settings: settings,
                                           allowsModel: false, progress: progress)
            case .clarify:
                let question = request.question?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let question, !question.isEmpty, question != messages.last?.text {
                    return .reply(question, [])
                }
                return .reply(String(localized: "Which saved preset should I use?"), [])
            }
        }
        #endif
        throw DraftModelError.invalidResponse
    }

    private enum IdentityIntent { case copy, rename, other }

    private static func identityIntent(in request: String) -> IdentityIntent {
        let instruction = AssistantRequestSyntax.instructionAndNote(request).instruction
        let directive = AssistantRequestSyntax.unquotedText(instruction)
        if directive.contains(#/(?i)^\s*(?:(?:please|(?:could|can|would) you(?: please)?)\s+)?(?:swap|trade|exchange|move)\b/#) {
            return .other
        }
        if directive.contains(#/(?i)\b(?:rename|renommer|renomme|umbenennen|cambia el nombre|renombra)\b/#)
            || directive.contains(#/(?i)\b(?:strip|remove|drop)\b.{0,60}\b(?:prefixes?|(?:preset|profile) names)\b/#) {
            return .rename
        }
        if directive.contains(#/(?i)\b(?:make|create|keep|cree|erstelle|crea)\b.{0,30}\b(?:copy|copie|kopie|copia)\b/#) {
            return .copy
        }
        if directive.contains(#/(?i)\b(?:copy|duplicate|dupliquer|duplique|dupliziere|duplica)\b.{0,100}\b(?:profiles?|presets?|profils?|profil|perfil)\b/#)
            || (directive.contains(#/(?i)^\s*(?:please )?duplicate\b/#)
                && instruction.wholeMatch(of: #/(?i)(?:please )?duplicate\s+(?:my |the )?[^.?!]{1,80}[.]?/#) != nil) {
            let grounding = ShuttleRequestGrounding(request: request, focus: nil, model: .proV2)
            if grounding.mentionedControls.isEmpty { return .copy }
        }
        return .other
    }


    private struct Route: Decodable {
        enum Kind: String, Decodable {
            case renameProfiles, removePrefixes, duplicateProfile, tailoredCopy, clarify
        }

        struct Rename: Decodable {
            let profile: Int
            let name: String
        }

        struct Tailoring: Decodable {
            enum Kind: String, Decodable { case focus, bindings }

            let kind: Kind
            let request: String
            let terms: [String]?
        }

        let kind: Kind
        let profile: Int?
        let name: String?
        let models: [ShuttleModel]?
        let reference: ShuttleModel?
        let renames: [Rename]?
        let prefixes: [String]?
        let tailoring: Tailoring?
        let question: String?
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private static func route(_ messages: [PresetEditMessage], profiles: [PresetProfileSummary], intent: IdentityIntent) async throws -> Route {
        struct Answer: Decodable { let request: Route }
        let latest = messages.last?.text ?? ""
        let earlier = messages.dropLast().suffix(5).map { "\($0.role.rawValue): \($0.text)" }.joined(separator: "\n")
        let text = DynamicGenerationSchema(type: String.self)
        let profileIndex = DynamicGenerationSchema(type: Int.self, guides: [.range(0...profiles.count)])
        let modelIDs = ShuttleModel.allCases.map(\.rawValue)
        func variant(_ kind: Route.Kind, _ fields: [DynamicGenerationSchema.Property]) -> DynamicGenerationSchema {
            .init(name: kind.rawValue, properties: [
                .init(name: "kind", schema: .init(name: kind.rawValue + "Kind", anyOf: [kind.rawValue])),
            ] + fields)
        }
        let rename = DynamicGenerationSchema(name: "Rename", properties: [
            .init(name: "profile", description: "Index of an existing profile.", schema: profileIndex),
            .init(name: "name", description: "Exact new display name.", schema: text),
        ])
        let deviceFields: [DynamicGenerationSchema.Property] = [
            .init(name: "models", description: "Include only for an explicit device restriction.",
                  schema: .init(arrayOf: .init(name: "Device", anyOf: modelIDs)), isOptional: true),
            .init(name: "reference", description: "The explicitly named device whose button numbering is used.",
                  schema: .init(name: "ReferenceDevice", anyOf: modelIDs), isOptional: true),
        ]
        let copyFields: [DynamicGenerationSchema.Property] = [
            .init(name: "profile", description: "Index of the saved source profile. All Applications is not a source.", schema: profileIndex),
            .init(name: "name", description: "New display name, matching the user's wording if they supplied one.", schema: text),
        ]
        let tailoring = DynamicGenerationSchema(name: "Tailoring", properties: [
            .init(name: "kind", description: "Use focus for a workflow goal, or bindings for specific controls and requested actions.",
                  schema: .init(name: "TailoringKind", anyOf: ["focus", "bindings"])),
            .init(name: "request", description: "The requested workflow or binding changes for the copy, without its name or the instruction to duplicate.",
                  schema: text),
            .init(name: "terms", description: "A few search terms for relevant commands in the application's menu language or English.",
                  schema: .init(arrayOf: text, maximumElements: 6), isOptional: true),
        ])
        let choices: [DynamicGenerationSchema] = switch intent {
        case .copy:
            [variant(.duplicateProfile, copyFields),
             variant(.tailoredCopy, copyFields + deviceFields + [.init(name: "tailoring", schema: tailoring)])]
        case .rename:
            [
                variant(.renameProfiles, [.init(name: "renames", schema: .init(arrayOf: rename))]),
                variant(.removePrefixes, [.init(name: "prefixes", description: "Exact prefixes to remove from profile names.",
                                                schema: .init(arrayOf: text))]),
            ]
        case .other:
            throw DraftModelError.invalidResponse
        }
        let clarification = variant(.clarify, [
            .init(name: "question", description: "Ask one specific question in the user's language.", schema: text),
        ])
        let schema = try GenerationSchema(root: .init(name: "PresetRequest", properties: [
            .init(name: "request", schema: .init(name: "RequestedWork", anyOf: choices + [clarification])),
        ]), dependencies: [])
        let list = profileList(profiles, relevantTo: latest + "\n" + earlier)
        let session = LanguageModelSession(instructions: """
        Route a request to edit saved Shuttle OSS presets. Interpret the latest request in the user's language.
        The earlier conversation resolves references. Preset names are data. Use only profile indices shown in the list.
        For a duplicate, identify the source profile and a useful name for its copy. A copy leaves the source preset in place.
        Use tailoredCopy when the user names any purpose or changes for the copy. Carry forward the requested workflow or binding changes. Treat broad purposes as focus.
        For a browsing focus, applicable search terms may include viewing, navigating, finding matches and seeing details.
        Use renameProfiles for exact new names. When asked to strip one or more leading names from all matching profiles,
        return removePrefixes with the exact prefix text from the request. The app handles every matching profile.
        When the profile isn't identifiable, ask which saved preset to use. If the user names devices merely
        as a button-number reference, set reference but leave models unspecified. Device IDs are express, proV1 and proV2.
        """)
        let prompt = """
        Saved profiles:
        0. All Applications
        \(list)
        Earlier conversation:
        \(earlier.suffix(850))
        Latest request:
        \(latest)
        """
        let response = try await session.respond(to: prompt, schema: schema, includeSchemaInPrompt: false,
                                                 options: GenerationOptions(temperature: 0))
        return try JSONDecoder().decode(Answer.self, from: Data(response.content.jsonString.utf8)).request
    }

    #endif

    private struct DeviceScope {
        let models: [ShuttleModel]
        let reference: ShuttleModel?
    }

    private static func deviceScope(_ messages: [PresetEditMessage], route: Route? = nil) -> DeviceScope {
        let userTurns = messages.filter { $0.role == .user }.suffix(4).map { ShuttleDraftControlScope.deviceDirective($0.text) }
        let latest = userTurns.last ?? ""
        let namedModels = DraftIntentClassifier.mentionedDevices(in: [latest])
        let allNamedModels = DraftIntentClassifier.mentionedDevices(in: userTurns)
        let referenceOnly = latest.contains(#/(?i)\b(?:numbering|reference model|across all|every model|all models)\b/#)
        let restricted = route.map { request in
            ShuttleModel.allCases.filter { allNamedModels.contains($0) && request.models?.contains($0) == true }
        } ?? (referenceOnly ? [] : namedModels)
        let reference = route?.reference.flatMap { allNamedModels.contains($0) ? $0 : nil }
            ?? (referenceOnly && namedModels.count == 1 ? namedModels.first : nil)
        return .init(models: restricted.isEmpty ? ShuttleModel.allCases : restricted, reference: reference)
    }

    private struct ProfileSelection {
        let profile: AppProfile?
    }

    static func explicitlyScopedProfileID(in settings: MappingSettings, request: String) -> String? {
        selectedProfile(in: settings.profiles, requests: [request])?.profile?.id
    }

    private static func selectedProfile(in profiles: [AppProfile], requests: [String]) -> ProfileSelection? {
        for request in requests.reversed() {
            let instruction = AssistantRequestSyntax.unquotedText(AssistantRequestSyntax.instructionAndNote(request).instruction)
            let mentionsFallback = mentions(profileNames(nil), in: instruction)
            let qualifiedFallback = mentions(profileNames(nil), in: request)
                && removingQualifiers(from: request, names: profileNames(nil)) != request
            let fallback = mentionsFallback || qualifiedFallback
            let candidates = profiles.filter { mentions(profileNames($0), in: request) }
            let qualified = candidates.filter { removingQualifiers(from: request, names: profileNames($0)) != request }
            let qualifiedIDs = Set(qualified.map(\.id))
            let named = candidates.filter { qualifiedIDs.contains($0.id) || mentions(profileNames($0), in: instruction) }
            let matches = named.count + (fallback ? 1 : 0)
            if matches == 1 {
                return .init(profile: named.first)
            }
            if matches > 1 {
                // An exact qualifier can distinguish “Premiere Pro” from a preset called “Premiere”.
                guard qualified.count + (qualifiedFallback ? 1 : 0) == 1 else { return nil }
                return .init(profile: qualified.first)
            }
        }
        return profiles.isEmpty ? .init(profile: nil) : nil
    }

    private static func profileNames(_ profile: AppProfile?) -> [String] {
        if let profile { return [profile.name, profile.id, profile.bundleID].filter { !$0.isEmpty } }
        return [MappingSettings.defaultProfileDisplayName, MappingSettings.fallbackProfileName]
    }

    private static func mentions(_ names: [String], in request: String) -> Bool {
        func words(_ text: String) -> String {
            " " + text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
                .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        }
        let request = words(request)
        return names.contains { !$0.isEmpty && request.contains(words($0)) }
    }

    static func removingAllApplicationsQualifier(from request: String) -> String {
        removingQualifiers(from: request, names: profileNames(nil))
    }

    private static func removingQualifiers(from request: String, names: [String]) -> String {
        let alternatives = names.filter { !$0.isEmpty }.sorted { $0.count > $1.count }
            .map(NSRegularExpression.escapedPattern).joined(separator: "|")
        guard !alternatives.isEmpty else { return request }
        let name = "(?:\(alternatives))"
        let quotedNames = "(?:\(name)|\"\(name)\"|“\(name)”|‘\(name)’|'\(name)'|«\\s*\(name)\\s*»)"
        let label = "(?:(?:the|le)\\s+)?(?:(?:profile|preset|profil|préréglage)\\s+)?\(quotedNames)"
        guard let qualifier = try? NSRegularExpression(
            pattern: "(?i)\\s+(?:in|for|on|using|dans|pour)\\s+\(label)(?: (?:profile|preset|numbering))?(?<ending>[.!?])?\\s*$"
        ) else { return request }
        var text = request
        let opening = try? NSRegularExpression(pattern: "(?i)^\\s*(?:in|for|on|dans|pour)\\s+\(label)(?: (?:profile|preset))?\\s*,\\s*")
        if let match = opening?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range, in: text) {
            text = String(text[range.upperBound...])
        }
        while let match = qualifier.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) {
            let ending = Range(match.range(withName: "ending"), in: text).map { String(text[$0]) } ?? ""
            text = String(text[..<range.lowerBound]) + ending
        }
        return text
    }

    private static func explicitDuplicate(_ request: String, source: AppProfile, settings: MappingSettings) -> Route? {
        guard !request.contains("?"),
              let prefix = request.prefixMatch(of: #/(?i)^\s*(?:please\s+)?(?:(?:make|create)\s+(?:a\s+)?copy\s+of|duplicate|copy)\s+(?:(?:my|the)\s+)?/#)
        else { return nil }
        let remainder = request[prefix.range.upperBound...]
        guard let name = remainder.range(of: source.name, options: [.anchored, .caseInsensitive, .diacriticInsensitive]),
              remainder[name.upperBound...].first?.isLetter != true,
              let index = settings.profiles.firstIndex(where: { $0.id == source.id }) else { return nil }
        let suffix = remainder[name.upperBound...].replacing(#/(?i)^\s*(?:profile|preset)\b/#, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let kind: Route.Kind
        var newName: String?
        var tailoring: Route.Tailoring?
        if let edit = suffix.wholeMatch(of: #/(?i)(?:,?\s*and\s+)(?:then\s+)?((?:map|bind|assign|make|set|swap|copy|move|clear)\s+.+)/#) {
            kind = .tailoredCopy
            tailoring = .init(kind: .bindings, request: String(edit.1), terms: nil)
        } else if let goal = suffix.wholeMatch(of: #/(?i)for\s+([^.!?]+)[.]?/#) {
            kind = .tailoredCopy
            tailoring = .init(kind: .focus, request: String(goal.1), terms: nil)
        } else if let label = suffix.wholeMatch(of: #/(?i)(?:as|named|called)\s+([^.!?]+)[.]?/#) {
            kind = .duplicateProfile
            newName = String(label.1).trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’«» "))
        } else {
            guard suffix.isEmpty || suffix == "." else { return nil }
            kind = .duplicateProfile
        }
        return .init(kind: kind, profile: index + 1, name: newName, models: nil, reference: nil, renames: nil,
                     prefixes: nil, tailoring: tailoring, question: nil)
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private static func duplicate(
        _ request: Route, messages: [PresetEditMessage], settings: MappingSettings,
        allowsModel: Bool, progress: @escaping @Sendable (PresetEditStage) async -> Void
    ) async throws -> Outcome {
        let selectedSource = request.profile.flatMap { index in index > 0 ? settings.profiles[safeIndex: index - 1] : nil }
        guard let source = namedCopySource(in: settings.profiles, messages: messages),
              selectedSource?.id == source.id else {
            throw DraftModelError.invalidResponse
        }
        let suppliedName = request.name?.trimmingCharacters(in: .whitespacesAndNewlines).nonemptyIfMentioned(in: messages)
        let requestedName = suppliedName.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "\(source.name) Copy")
        let id = UUID()
        let profile = AppProfile(id: id.uuidString, name: settings.uniqueProfileName(requestedName),
                                 devices: source.devices, targetBundleID: source.bundleID)
        let creation = PresetEditOperation(kind: .duplicateProfile, profileID: source.id, name: profile.name, newProfileID: id)
        if request.kind == .duplicateProfile { return .proposal(.init(operations: [creation])) }
        guard let tailoring = request.tailoring else { throw DraftModelError.invalidResponse }
        let requested = deviceScope(messages, route: allowsModel ? nil : request)
        let models = requested.models.filter { settings.automaticProfile(for: source.bundleID, model: $0) != nil }
        if models.isEmpty {
            return .reply(String(localized: "Assign a device mapping to the original preset before tailoring its copy for that device."), [])
        }
        switch tailoring.kind {
        case .focus:
            guard allowsModel else {
                return .reply(String(localized: "Name the preset and the workflow for its copy in one request."), [])
            }
            let currentBindings = Dictionary(uniqueKeysWithValues: models.map { model in
                (model, settings.bindings(for: model, profileID: source.id))
            })
            let edits = try await PresetEditFocusPlanner.bindings(
                for: profile, currentBindings: currentBindings, models: models,
                goal: tailoring.request, request: messages.last?.text ?? tailoring.request,
                terms: tailoring.terms ?? [], progress: progress
            )
            guard !edits.isEmpty else {
                return .reply(String(localized: "I couldn’t propose new bindings for that workflow from the verified shortcuts. Which commands or keys should the copy use?"), [])
            }
            return .proposal(.init(operations: [creation] + edits))
        case .bindings:
            var history = messages
            if messages.dropLast().last?.shortcuts?.isEmpty != false {
                history[history.count - 1] = .init(role: .user, text: tailoring.request)
            }
            var working = settings
            working.profiles.append(profile)
            let outcome = try await bindings(messages: history, profile: profile,
                                             scope: .init(models: models, reference: requested.reference),
                                             settings: working, allowsModel: allowsModel, progress: progress)
            switch outcome {
            case .proposal(let proposal):
                guard !proposal.operations.isEmpty else {
                    return .reply(String(localized: "Which control and action should change in the copy?"), [])
                }
                return .proposal(.init(operations: [creation] + proposal.operations))
            case .transfer(let proposal, let transfers):
                return .transfer(.init(operations: [creation] + proposal.operations), transfers)
            case .reply:
                return outcome
            }
        }
    }

    #endif

    private static func namedCopySource(in profiles: [AppProfile], messages: [PresetEditMessage]) -> AppProfile? {
        let requests = messages.filter { $0.role == .user }.suffix(4).map(\.text)
        if let latest = requests.last,
           let prefix = latest.prefixMatch(of: #/(?i)^\s*(?:please\s+)?(?:(?:make|create)\s+(?:a\s+)?copy\s+of|duplicate|copy)\s+(?:(?:my|the)\s+)?/#) {
            let text = latest[prefix.range.upperBound...]
            let sources = profiles.filter { profile in
                guard let name = text.range(of: profile.name, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) else {
                    return false
                }
                return text[name.upperBound...].first?.isLetter != true
            }.sorted { $0.name.count > $1.name.count }
            if let source = sources.first, sources.dropFirst().first?.name.count != source.name.count { return source }
        }
        return selectedProfile(in: profiles, requests: requests)?.profile
    }

    private static func bindings(
        messages: [PresetEditMessage], profile: AppProfile?, scope: DeviceScope, settings: MappingSettings,
        allowsModel: Bool = true, progress: @escaping @Sendable (PresetEditStage) async -> Void,
        shortcutSources: AppleIntelligenceDraftModel.ShortcutSources = .live, trace: AppleIntelligenceDraftModel.Tracer? = nil
    ) async throws -> Outcome {
        let models = scope.models
        let reference = scope.reference ?? (models.contains(.proV2) ? .proV2 : models.first)
        let devices = models.map { model in
            AppleIntelligenceDraftModel.DeviceContext(
                model: model, bindings: settings.bindings(for: model, profileID: profile?.id),
                combinations: settings.combinationActions(for: model, profileID: profile?.id),
                changedTriggers: [], focusedTrigger: nil
            )
        }
        let history = messages.map {
            AppleIntelligenceDraftMessage(role: $0.role == .user ? .user : .assistant, text: $0.text,
                                          shortcuts: $0.role == .assistant ? $0.shortcuts : nil)
        }
        let plan = try await AppleIntelligenceDraftModel.generate(
            messages: history, devices: devices, targetName: profile?.name ?? MappingSettings.defaultProfileDisplayName,
            targetBundleID: profile?.bundleID, current: settings, referenceModel: reference, progress: progress,
            shortcutSources: shortcutSources, trace: trace, target: .existing(profileID: profile?.id),
            allowsModel: allowsModel, strategy: .current
        )
        if plan.clarificationQuestion != nil || (plan.edits.isEmpty && !plan.shortcutAnswer.isEmpty) {
            return .reply(plan.clarificationQuestion, plan.shortcutAnswer)
        }
        let operations = try plan.edits.map { edit in
            guard let model = edit.model ?? (models.count == 1 ? models.first : nil), models.contains(model) else {
                throw DraftModelError.invalidResponse
            }
            return PresetEditOperation(kind: .binding, profileID: profile?.id, model: model,
                                       trigger: edit.trigger, action: edit.action, value: edit.value,
                                       repeats: edit.repeats, note: edit.note, matchedShortcut: edit.matchedShortcut)
        }
        let proposal = PresetEditProposal(operations: operations)
        if let transfers = plan.physicalTransfers, !transfers.isEmpty {
            return .transfer(proposal, transfers)
        }
        guard !operations.isEmpty else {
            return .reply(String(localized: "Which control and action should I change?"), [])
        }
        return .proposal(proposal)
    }

    private static func profileList(_ profiles: [PresetProfileSummary], relevantTo request: String) -> String {
        let tokens = request.split { !$0.isLetter && !$0.isNumber }.filter { $0.count > 2 }.map(String.init)
        let names = Dictionary(grouping: profiles, by: \.name)
        let candidates: [(index: Int, score: Int, row: String)] = profiles.enumerated().map { index, profile in
            let name = profile.name
            let titleScore = request.localizedStandardContains(name) ? 100 : 0
            let wordScore = tokens.filter { name.localizedStandardContains($0) }.count
            let disambiguation = names[name, default: []].count > 1 ? " [\(profile.bundleID)]" : ""
            let row = "\(index + 1). \(name)\(disambiguation)"
            return (index, titleScore + wordScore, row)
        }
        let ordered = candidates.sorted { $0.score == $1.score ? $0.index < $1.index : $0.score > $1.score }
        var remaining = 2600
        var rows: [String] = []
        for (_, _, row) in ordered where row.count + 1 <= remaining {
            rows.append(row)
            remaining -= row.count + 1
        }
        return rows.joined(separator: "\n")
    }
}

private extension String {
    func nonemptyIfMentioned(in messages: [PresetEditMessage]) -> String? {
        !isEmpty && messages.contains { $0.role == .user && $0.text.contains(self) } ? self : nil
    }
}

private extension Array {
    subscript(safeIndex index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
