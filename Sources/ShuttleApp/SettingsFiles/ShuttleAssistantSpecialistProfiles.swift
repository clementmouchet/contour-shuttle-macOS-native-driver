import Foundation

extension ShuttleAssistantSpecialists {
    static func planWithoutSelection(
        messages: [PresetEditMessage], settings: MappingSettings, connectedModels: [ShuttleModel],
        progress: @escaping @Sendable (PresetEditStage) async -> Void, sources: AppleIntelligenceDraftModel.ShortcutSources,
        trace: AppleIntelligenceDraftModel.Tracer?, stages: AssistantSpecialistStage.Reporter?, provider: Model?
    ) async throws -> PresetEditPlanner.Outcome {
        let history = messages.map {
            AppleIntelligenceDraftMessage(role: $0.role == .user ? .user : .assistant, text: $0.text,
                                          shortcuts: $0.role == .assistant ? $0.shortcuts : nil)
        }
        let latest = messages.last(where: { $0.role == .user })?.text ?? ""
        let named = exactProfiles(namedIn: latest, settings: settings)
        let recent = messages.filter { $0.role == .user }.dropLast().suffix(3).reversed()
        let previous = recent.lazy.map { exactProfiles(namedIn: $0.text, settings: settings) }.first { !$0.isEmpty } ?? []
        let fallback = contains(MappingSettings.defaultProfileDisplayName, in: latest)
            || contains(MappingSettings.fallbackProfileName, in: latest)
        let available = named.isEmpty && !fallback ? previous : named
        var context = [
            "Saved presets, numbered (0 means All Applications):",
            "0 = All Applications"
        ]
        let choices = available.isEmpty ? Array(settings.profiles.enumerated().prefix(16)).map(\.offset) : Array(available.prefix(16))
        for index in choices {
            let profile = settings.profiles[index]
            context.append("\(index + 1) = \(String(profile.name.prefix(80))) [\(String(profile.bundleID.prefix(90)))]")
        }
        let namedHardware = DraftIntentClassifier.mentionedDevices(in: [ShuttleDraftControlScope.deviceDirective(latest)])
        let exactBundle = available.count == 1 && !fallback ? settings.profiles[available[0]].bundleID : nil
        let reference = namedHardware.first ?? connectedModels.first ?? ShuttleModel.allCases[0]
        let literal = ShuttleRequestGrounding(request: latest, focus: nil, model: reference)
        let cachedMenu: DriverResponse?
        if let exactBundle, AppShortcutLookup.isValidBundleID(exactBundle),
           !literal.hasLiteralKey, !literal.negatesRequestedEdit {
            await progress(.lookingUpShortcuts)
            cachedMenu = await sources.menu(exactBundle)
            try Task.checkCancellation()
            let titles = AppShortcutLookup.suggestions(from: cachedMenu?.appMenuShortcuts ?? [], terms: [latest])
            context.append("App menu: " + titles.prefix(14).map(\.command).joined(separator: " | "))
        } else {
            cachedMenu = nil
        }
        stages?(.init(stage: "context", outcome: "completed"))
        await progress(.planning)
        let input = ModelInput(role: .intent, request: latest, context: context.joined(separator: "\n"))
        let intent = try await requestModel(input, provider: provider, trace: trace, stages: stages)
        if intent.intent == .profile {
            guard !literal.hasLiteralKey || literal.mentionedControls.isEmpty else {
                stages?(.init(stage: "validation", outcome: "rejected"))
                trace?(.clarification(.missingAction))
                return .reply(question(.missingAction, language: intent.language), [])
            }
            return try await manageProfiles(intent: intent, input: input, settings: settings, sources: sources,
                                            trace: trace, stages: stages, provider: provider)
        }
        if intent.intent == .clarify || intent.intent == .unchanged {
            let reason = intent.missing ?? .missingProfile
            return .reply(intent.intent == .unchanged ? String(localized: "I’ll leave the mappings as they are.")
                          : question(reason, language: intent.language), [])
        }

        let profileID: String?
        if fallback && available.isEmpty || settings.profiles.isEmpty {
            profileID = nil
        } else if available.count == 1, !fallback,
                  intent.profile == nil || intent.profile == available[0] + 1 {
            profileID = settings.profiles[available[0]].id
        } else {
            // Two saved names can describe alternatives or a preset to preserve. Resolve only an
            // explicitly targeted existing name, with the other named profiles retained in review.
            guard !fallback, let requested = intent.profile, requested > 0, available.contains(requested - 1),
                  PresetEditPlanner.explicitlyScopedProfileID(in: settings, request: latest) == settings.profiles[requested - 1].id else {
                trace?(.route(.reply))
                trace?(.clarification(.missingProfile))
                return .reply(question(.missingProfile, language: intent.language), [])
            }
            profileID = settings.profiles[requested - 1].id
        }
        let profile = settings.profile(withID: profileID)
        let existing = ShuttleModel.allCases.filter { model in
            profile?.devices[model.rawValue] != nil || profile == nil && settings.defaults[model.rawValue] != nil
        }
        let connected = Array(Set(connectedModels)).sorted { $0.rawValue < $1.rawValue }
        let selected = !namedHardware.isEmpty ? namedHardware : !connected.isEmpty ? connected : existing
        let models = !selected.isEmpty ? selected : [reference]
        let lookupOnly = intent.intent == .lookup || intent.intent == .overview || intent.intent == .inspect
        if !lookupOnly, selected.isEmpty || models.count > 1 && namedHardware.isEmpty && literal.mentionedControls.contains(where: { $0.hasPrefix("button-") }) {
            trace?(.clarification(.incompatibleControl))
            return .reply(question(.incompatibleControl, language: intent.language), [])
        }
        let devices = models.map { model in
            AppleIntelligenceDraftModel.DeviceContext(
                model: model, bindings: settings.bindings(for: model, profileID: profileID),
                combinations: settings.combinationActions(for: model, profileID: profileID), changedTriggers: [], focusedTrigger: nil
            )
        }
        let scope = ShuttleDraftControlScope(devices: devices, reference: models[0], request: latest)
        let plan = try await Self(
            messages: history, scope: scope, target: .existing(profileID: profileID),
            targetName: profile?.name ?? MappingSettings.defaultProfileDisplayName,
            bundleID: profile?.bundleID, current: settings, original: nil, sources: sources,
            activity: nil, progress: progress, trace: trace, stages: stages, model: provider,
            initialMenu: profile?.bundleID == exactBundle ? cachedMenu : nil
        ).run(intent: intent)
        guard plan.hasChanges else { return .reply(plan.clarificationQuestion, plan.shortcutAnswer) }
        let proposal = PresetEditProposal(operations: plan.edits.map { edit in
            PresetEditOperation(kind: .binding, profileID: profileID, model: edit.model, trigger: edit.trigger,
                                action: edit.action, value: edit.value, repeats: edit.repeats, note: edit.note,
                                matchedShortcut: edit.matchedShortcut, preservesRepeat: edit.preservesRepeat)
        })
        if let transfers = plan.physicalTransfers, !transfers.isEmpty { return .transfer(proposal, transfers) }
        return .proposal(proposal)
    }

    static func exactProfiles(namedIn text: String, settings: MappingSettings) -> [Int] {
        let text = AssistantRequestSyntax.maskingTypedPayloads(in: AssistantRequestSyntax.instructionAndNote(text).instruction)
        let names = settings.profiles.map(\.name)
        let matching = names.indices.filter { index in
            contains(names[index], in: text) || contains(settings.profiles[index].id, in: text)
        }
        return matching.filter { index in
            !matching.contains { other in
                other != index && canonical(names[other]) != canonical(names[index]) && contains(names[index], in: names[other])
                    && !contains(settings.profiles[index].id, in: text)
            }
        }
    }

    private static func manageProfiles(
        intent: ModelOutput, input: ModelInput, settings: MappingSettings,
        sources: AppleIntelligenceDraftModel.ShortcutSources, trace: AppleIntelligenceDraftModel.Tracer?,
        stages: AssistantSpecialistStage.Reporter?, provider: Model?
    ) async throws -> PresetEditPlanner.Outcome {
        let response = try await requestModel(.init(role: .profile, intent: .profile, request: input.request, context: input.context),
                                              provider: provider, trace: trace, stages: stages)
        guard let operations = response.operations, !operations.isEmpty, operations.count <= 24 else {
            trace?(.clarification(.missingProfile))
            return .reply(question(.missingProfile, language: intent.language), [])
        }
        do {
            var edits: [PresetEditOperation] = []
            for operation in operations {
                let newName = operation.value?.trimmingCharacters(in: .whitespacesAndNewlines)
                if operation.action == "removePrefix", let newName, !newName.isEmpty,
                   input.request.localizedCaseInsensitiveContains(newName) {
                    edits += settings.profiles.compactMap { profile in
                        guard let matched = profile.name.range(of: newName, options: [.anchored, .caseInsensitive]) else { return nil }
                        let remainder = profile.name[matched.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !remainder.isEmpty else { return nil }
                        return .init(kind: .renameProfile, profileID: profile.id, name: remainder)
                    }
                    continue
                }
                guard let number = Int(operation.control), number > 0,
                      settings.profiles.indices.contains(number - 1),
                      let evidence = operation.evidence, input.request.localizedCaseInsensitiveContains(evidence) else {
                    throw Validation(reason: .missingProfile, detail: "Name the saved preset.")
                }
                let profile = settings.profiles[number - 1]
                guard canonical(evidence) == canonical(profile.name) || canonical(evidence) == canonical(profile.id) else {
                    throw Validation(reason: .missingProfile, detail: "Identify the exact saved preset.")
                }
                switch operation.action {
                case "rename":
                    guard let newName, !newName.isEmpty, input.request.contains(newName) else {
                        throw Validation(reason: .missingAction, detail: "Name the destination preset.")
                    }
                    edits.append(.init(kind: .renameProfile, profileID: profile.id, name: newName))
                case "duplicate", "duplicateWorkflow":
                    let newName = newName ?? String(localized: "\(profile.name) Copy")
                    guard !newName.isEmpty,
                          operation.value == nil || input.request.contains(newName) else {
                        throw Validation(reason: .missingAction, detail: "Use the requested new name.")
                    }
                    let id = UUID()
                    edits.append(.init(kind: .duplicateProfile, profileID: profile.id, name: settings.uniqueProfileName(newName), newProfileID: id))
                    if operation.action == "duplicateWorkflow" {
                        guard let goal = operation.actionEvidence, input.request.localizedCaseInsensitiveContains(goal),
                              AppShortcutLookup.isValidBundleID(profile.bundleID) else {
                            throw Validation(reason: .unverifiedShortcut, detail: "A linked app and requested workflow are required.")
                        }
                        let models = ShuttleModel.allCases.filter { settings.automaticProfile(for: profile.bundleID, model: $0) != nil }
                        guard !models.isEmpty else { throw Validation(reason: .incompatibleControl, detail: "This preset has no configured models.") }
                        let lookup = ShuttleDraftShortcutLookup(bundleID: profile.bundleID, sources: sources, activity: nil, progress: nil)
                        let matches = try await lookup.overview(topic: goal)
                        let verified = matches.filter { match in
                            !ShuttleDraftShortcutLookup.distinctKeys(matches.filter { $0.command == match.command })
                        }
                        let devices = models.map { model in
                            AppleIntelligenceDraftModel.DeviceContext(
                                model: model, bindings: settings.bindings(for: model, profileID: profile.id),
                                combinations: settings.combinationActions(for: model, profileID: profile.id),
                                changedTriggers: [], focusedTrigger: nil
                            )
                        }
                        let layout = DraftShortcuts.suggestedWheelLayout(devices: devices, shortcuts: verified)
                        guard !layout.edits.isEmpty else { throw Validation(reason: .unverifiedShortcut, detail: "No verified workflow mappings were found.") }
                        edits += layout.edits.map {
                            .init(kind: .binding, profileID: id.uuidString, model: $0.model, trigger: $0.trigger,
                                  action: $0.action, matchedShortcut: $0.matchedShortcut)
                        }
                    }
                default:
                    throw Validation(reason: .missingAction, detail: "The requested profile operation is unsupported.")
                }
            }
            let proposal = PresetEditProposal(operations: edits)
            let prepared = try PreparedPresetEdit(proposal, current: settings, verifiedShortcuts: true, usesRequestedNotesOnly: true)
            stages?(.init(stage: "validation", outcome: "completed"))
            let diff = prepared.review.rows.map { "\($0.profileName) · \($0.title): \($0.before) -> \($0.after)" }.joined(separator: "\n")
            let audit = try await requestModel(
                .init(role: .review, intent: .profile, request: input.request, context: input.context, candidate: diff),
                provider: provider, trace: trace, stages: stages
            )
            guard audit.decision == .accept else { return .reply(question(audit.missing ?? .missingProfile, language: intent.language), []) }
            try Task.checkCancellation()
            stages?(.init(stage: "preview", outcome: "completed", references: edits.compactMap(\.profileID)))
            trace?(.route(.draft))
            return .proposal(proposal)
        } catch let invalid as Validation {
            stages?(.init(stage: "validation", outcome: "rejected"))
            trace?(.clarification(invalid.reason))
            return .reply(question(invalid.reason, language: intent.language), [])
        } catch is PresetEditTransactionError {
            stages?(.init(stage: "validation", outcome: "rejected"))
            trace?(.clarification(.missingAction))
            return .reply(question(.missingAction, language: intent.language), [])
        }
    }
}
