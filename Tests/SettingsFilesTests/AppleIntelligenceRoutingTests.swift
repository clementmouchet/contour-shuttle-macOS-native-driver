import Carbon.HIToolbox
import CoreGraphics
import Foundation
import os

private enum StubAssistantError: Error { case unavailable }

private struct AssistantFixture {
    private typealias Planner = AppleIntelligenceDraftModel
    private static let profileID = "editor"
    private static let bundleID = "org.example.PreviewEditor"
    private static let device = ShuttleModel.express

    let settings: MappingSettings
    let menu: [AppShortcutMatch]
    let help: AppShortcutMatch

    private let calls = OSAllocatedUnfairLock(initialState: CallLog())

    private struct CallLog: Sendable {
        var requests: [String] = []
        var menus: [String] = []
        var catalogs: [String] = []
        var help: [String] = []
        var trace: [Planner.Trace] = []
    }

    var requests: [String] { calls.withLock { $0.requests } }
    var menus: [String] { calls.withLock { $0.menus } }
    var helpQueries: [String] { calls.withLock { $0.help } }
    var trace: [AppleIntelligenceDraftModel.Trace] { calls.withLock { $0.trace } }

    init() {
        var bindings = DeviceBindings()
        bindings[.button(2)] = Self.shortcut(Shortcut(keyCode: UInt16(kVK_F5)))
        bindings[.button(4)] = Self.shortcut(Shortcut(keyCode: UInt16(kVK_F6)))
        settings = MappingSettings(profiles: [
            AppProfile(id: Self.profileID, name: "Editing", devices: [Self.device.rawValue: bindings], targetBundleID: Self.bundleID),
        ])
        let liveMenu = AppShortcutSource(kind: .liveMenu, title: "Preview Editor", url: nil)
        menu = [
            AppShortcutMatch(command: "Ripple Delete", menuPath: ["Clip"],
                             shortcut: Shortcut(keyCode: UInt16(kVK_F7)), source: liveMenu),
            AppShortcutMatch(command: "Trim Clip", menuPath: ["Clip"],
                             shortcut: Shortcut(keyCode: UInt16(kVK_F9)), source: liveMenu),
            AppShortcutMatch(command: "Trim Clip", menuPath: ["Edit"],
                             shortcut: Shortcut(keyCode: UInt16(kVK_F10)), source: liveMenu),
        ]
        help = AppShortcutMatch(command: "Reveal Frame", menuPath: ["Timeline"], shortcut: Shortcut(keyCode: UInt16(kVK_F8)),
                                source: AppShortcutSource(kind: .bundledHelp, title: "Preview Editor Help",
                                                          url: URL(string: "https://example.invalid/editor#reveal-frame")))
    }

    func generate(
        _ prompt: String, generated: String? = nil, history: [AppleIntelligenceDraftMessage] = [],
        mappings: MappingSettings? = nil, models: [ShuttleModel] = [.express],
        profileID: String? = AssistantFixture.profileID, restoringFrom: MappingSettings? = nil, focusedTrigger: String? = nil
    ) async throws -> AppleIntelligenceDraftPlan {
        let (calls, menu, help) = (self.calls, self.menu, self.help)
        let sources = Planner.ShortcutSources(menu: { bundleID in
            calls.withLock { $0.menus.append(bundleID) }
            return bundleID == Self.bundleID ? DriverResponse(appMenuShortcuts: menu) : DriverResponse()
        }, catalog: { bundleID in
            calls.withLock { $0.catalogs.append(bundleID) }
            return bundleID == Self.bundleID ? [help] : []
        }, documentation: { bundleID, command in
            calls.withLock { $0.help.append(command) }
            guard bundleID == Self.bundleID else { return [] }
            return AppShortcutLookup.rankedMatches([help], query: command)
        })
        let settings = mappings ?? self.settings
        let profile = settings.profile(withID: profileID)
        let devices = models.map { model in
            Planner.DeviceContext(model: model, bindings: settings.bindings(for: model, profileID: profileID),
                                  combinations: settings.combinationActions(for: model, profileID: profileID),
                                  changedTriggers: [], focusedTrigger: focusedTrigger)
        }
        return try await Planner.generate(
            messages: history + [.init(role: .user, text: prompt)], devices: devices,
            targetName: profile?.name ?? MappingSettings.defaultProfileDisplayName,
            targetBundleID: profile?.bundleID, current: settings, referenceModel: models.first, shortcutSources: sources,
            model: { input in
                calls.withLock { $0.requests.append(input.request) }
                guard let generated else { throw StubAssistantError.unavailable }
                return try JSONDecoder().decode(AppleIntelligenceDraftPlanner.GeneratedDraft.self, from: Data(generated.utf8))
            }, trace: { event in calls.withLock { $0.trace.append(event) } },
            target: .existing(profileID: profileID), restoringFrom: restoringFrom
        )
    }

    func preparedBindings(_ plan: AppleIntelligenceDraftPlan) throws -> DeviceBindings {
        let imported = try AppleIntelligenceDraft.makeImport(plan: plan, model: Self.device,
                                                             target: .existing(profileID: Self.profileID), current: settings)
        return SettingsMerge(current: settings, incoming: imported.settings).settings.bindings(for: Self.device, profileID: Self.profileID)
    }

    func expectNoQueries() throws {
        try expect(calls.withLock { $0.menus.isEmpty && $0.catalogs.isEmpty && $0.help.isEmpty },
                   "Ordinary edits on a linked profile should not read its shortcuts")
    }

    private static func shortcut(_ key: Shortcut) -> BindingAction {
        BindingAction(kind: .shortcut, shortcut: key, repeatsWhileHeld: false)
    }
}

func testAssistantLiteralAndTransferRoutes() async throws {
    let fixture = AssistantFixture()
    let literal = try await fixture.generate("Map Button 2 to Space.")
    let assigned = try fixture.preparedBindings(literal)
    try expect(assigned[.button(2)].shortcut?.keyCode == UInt16(kVK_Space), "Bind Space to the requested button")

    let transfer = try await fixture.generate("Swap Button 2 and Button 4.")
    let swapped = try fixture.preparedBindings(transfer)
    try expect(swapped[.button(2)].shortcut?.keyCode == UInt16(kVK_F6), "Swap the original right binding to the left")
    try expect(swapped[.button(4)].shortcut?.keyCode == UInt16(kVK_F5), "Swap the original left binding to the right")
    try expect(transfer.physicalTransfers?.count == 1, "Stage a typed transfer")
    try expect(fixture.requests.isEmpty && fixture.trace == [.route(.literalEdit), .route(.transfer)],
               "Use zero model calls for complete literal edits and transfers")
    try fixture.expectNoQueries()
}

func testAssistantDraftsIndependentJogScrollActions() async throws {
    let cases: [(String, ScrollDirection, ScrollDirection)] = [
        ("Counterclockwise jog should scroll down, and Clockwise jog should scroll up.", .down, .up),
        ("Counterclockwise jog should scroll left, and Clockwise jog should scroll right.", .left, .right),
        ("Set the Jog Clockwise to scroll left; Jog Counterclockwise should scroll right.", .right, .left),
    ]
    for (request, counterclockwise, clockwise) in cases {
        let fixture = AssistantFixture()
        let plan = try await fixture.generate(request)
        let bindings = try fixture.preparedBindings(plan)
        try expectEqual(plan.edits.count, 2, "Draft one action per direction")
        try expectEqual(bindings[.jog(-1)].kind, .scroll, request)
        try expectEqual(bindings[.jog(-1)].scrollDirection, counterclockwise, request)
        try expectEqual(bindings[.jog(1)].kind, .scroll, request)
        try expectEqual(bindings[.jog(1)].scrollDirection, clockwise, request)
        try expectEqual(bindings[.jog(-1)].scrollLines, 1, "Use a one-line jog step")
        try expectEqual(bindings[.jog(1)].scrollLines, 1, "Use a one-line jog step")
        try expectEqual(bindings[.button(2)], fixture.settings.bindings(for: .express, profileID: "editor")[.button(2)],
                        "Leave unrelated bindings as they are")
        try expect(fixture.requests.isEmpty && fixture.trace == [.route(.literalEdit)], "Use the exact actions without a model call")
        try fixture.expectNoQueries()
    }
}

func testAssistantAssignsPrintableShortcutToShuttleDetent() async throws {
    let fixture = AssistantFixture()
    let model = ShuttleModel.proV2
    let profile = AppProfile(id: "after-effects", name: "After Effects", devices: [model.rawValue: DeviceBindings()],
                             targetBundleID: "com.adobe.AfterEffects")
    let saved = MappingSettings(profiles: [profile])
    let prompt = "Assigned Shuttle L7 to cmd + 7"
    let plan = try await fixture.generate(prompt, generated: #"""
        {"kind":"edit","edits":[
          {"control":"shuttle--7","targetEvidence":"Shuttle L7",
           "action":{"kind":"shortcut","value":"Command+7","evidence":"cmd + 7"}},
          {"control":"Shuttle L7","action":{"kind":"shortcut","value":"cmd+7"}},
          {"control":"shuttle--7","targetEvidence":"shuttle--7","action":{"kind":"shortcut","value":"cmd+7"}}
        ]}
        """#, mappings: saved, models: [model], profileID: profile.id)
    try expectEqual(plan.edits.count, 1, "Draft one edit when the model repeats the same verified assignment")
    let imported = try AppleIntelligenceDraft.makeImport(
        plan: plan, model: model, target: .existing(profileID: profile.id), current: saved
    )
    let bindings = imported.settings.bindings(for: model, profileID: profile.id)
    guard let shortcut = bindings[.shuttle(-7)].shortcut else {
        try fail("Expected a shortcut on the leftmost shuttle detent")
    }
    try expectEqual(shortcut.keyLabel, "7", "Resolve the printable key using the active keyboard layout")
    try expect(shortcut.modifiers & CGEventFlags.maskCommand.rawValue != 0, "Include Command in the drafted shortcut")
    try expectEqual(bindings[.shuttle(7)], saved.bindings(for: model, profileID: profile.id)[.shuttle(7)],
                    "Keep the rightmost detent unchanged")
    try fixture.expectNoQueries()
}


private func describedClipboardBindings(copy: Int = 2, paste: Int = 4) -> DeviceBindings {
    var bindings = DeviceBindings()
    let command = CGEventFlags.maskCommand.rawValue
    bindings[.button(copy)] = BindingAction(kind: .shortcut,
                                          shortcut: .init(keyCode: UInt16(kVK_ANSI_C), modifiers: command, keyLabel: "C"),
                                          repeatsWhileHeld: true, note: "Copy", repeatIntervalMilliseconds: 230)
    bindings[.button(paste)] = BindingAction(kind: .shortcut,
                                           shortcut: .init(keyCode: UInt16(kVK_ANSI_V), modifiers: command, keyLabel: "V"),
                                           repeatsWhileHeld: false, note: "Paste")
    bindings[.button(3)] = BindingAction(kind: .typeText, note: "Copy Style", text: "Formatting")
    return bindings
}

private func mergedAllApplicationsDraft(
    _ plan: AppleIntelligenceDraftPlan, current: MappingSettings, models: [ShuttleModel] = [.express],
    restoringFrom: MappingSettings? = nil
) throws -> MappingSettings {
    let result = try AppleIntelligenceDraft.makeAttributedImport(
        plan: plan, models: models, target: .existing(profileID: nil), current: current, sources: [:], restoringFrom: restoringFrom
    )
    return SettingsMerge(current: current, incoming: result.imported.settings).settings
}

func testAssistantSwapsExactMappingDescriptions() async throws {
    let fixture = AssistantFixture()
    let model = ShuttleModel.express
    let bindings = describedClipboardBindings()
    let saved = MappingSettings(defaults: [model.rawValue: bindings])
    let plan = try await fixture.generate("swap copy and paste", mappings: saved, profileID: nil)
    let expectedTransfer = ShuttlePhysicalBindingTransfer(
        kind: .swap, model: model, profileID: nil, source: .button(2), destination: .button(4)
    )
    try expectEqual(plan.physicalTransfers, [expectedTransfer], "Resolve both All Applications descriptions")
    try expect(plan.edits.isEmpty, "Represent the complete swap as one typed operation")

    let updated = try mergedAllApplicationsDraft(plan, current: saved)
    var expected = bindings
    expected[.button(2)] = bindings[.button(4)]
    expected[.button(4)] = bindings[.button(2)]
    try expectEqual(updated.bindings(for: model, profileID: nil), expected,
                    "Swap the actions, notes, and repeat settings and keep Copy Style intact")
    try expect(fixture.requests.isEmpty && fixture.trace == [.route(.transfer)], "Resolve the complete swap locally")
    try fixture.expectNoQueries()
}

func testAssistantClarifiesDuplicateMappingDescriptions() async throws {
    let fixture = AssistantFixture()
    var bindings = describedClipboardBindings()
    bindings[.button(3)] = BindingAction(kind: .typeText, note: "COPY", text: "Other copy action")
    let saved = MappingSettings(defaults: [ShuttleModel.express.rawValue: bindings])
    let plan = try await fixture.generate("swap copy and paste", mappings: saved, profileID: nil)
    let question = plan.clarificationQuestion ?? ""
    try expect(!plan.hasChanges && plan.shortcutAnswer.isEmpty, "Do not draft a swap of an ambiguous binding")
    try expect(question.localizedCaseInsensitiveContains("Copy") && question.contains(ShuttleControl.button(2).title)
               && question.contains(ShuttleControl.button(3).title), "Name the ambiguous description and its candidate controls")
    try expect(fixture.requests.isEmpty && fixture.trace.last == .clarification(.missingControl),
               "Ask about ambiguity without consulting the model")
    try fixture.expectNoQueries()
}

func testAssistantUsesStagedMappingDescriptions() async throws {
    let fixture = AssistantFixture()
    let model = ShuttleModel.express
    let bindings = describedClipboardBindings()
    var unrelated = DeviceBindings()
    unrelated[.button(1)] = BindingAction(kind: .typeText, note: "Cut", text: "Another profile")
    let profile = AppProfile(id: "editing", name: "Editing", devices: [model.rawValue: unrelated])
    let saved = MappingSettings(defaults: [model.rawValue: bindings], profiles: [profile])
    let initial = AppleIntelligenceDraftPlan(edits: [
        .init(trigger: ShuttleControl.button(2).key, action: "shortcut", value: "F6", note: "Cut")
    ])
    let staged = try mergedAllApplicationsDraft(initial, current: saved)
    let plan = try await fixture.generate("Swap Cut with Paste", mappings: staged, profileID: nil, restoringFrom: saved)
    let updated = try mergedAllApplicationsDraft(plan, current: staged, restoringFrom: saved)
    let effective = updated.bindings(for: model, profileID: nil)
    try expectEqual(effective[.button(4)], staged.bindings(for: model, profileID: nil)[.button(2)],
                    "Swap the action named in the draft with its staged key and note")
    try expectEqual(effective[.button(2)], bindings[.button(4)], "Exchange the matching destination binding")
    try expectEqual(updated.profile(withID: profile.id), profile, "Keep a same-named mapping in another preset intact")
    try expect(fixture.requests.isEmpty && fixture.trace == [.route(.transfer)], "Resolve the staged names locally")
    try fixture.expectNoQueries()
}

func testAssistantScopesNamedTransfersToEachSelectedModel() async throws {
    let fixture = AssistantFixture()
    let models: [ShuttleModel] = [.express, .proV2]
    let xpress = describedClipboardBindings()
    let pro = describedClipboardBindings(copy: 9, paste: 10)
    let saved = MappingSettings(defaults: [ShuttleModel.express.rawValue: xpress, ShuttleModel.proV2.rawValue: pro])

    let plan = try await fixture.generate("swap copy and paste", mappings: saved, models: models, profileID: nil)
    let expected: [ShuttlePhysicalBindingTransfer] = [
        .init(kind: .swap, model: .express, profileID: nil, source: .button(2), destination: .button(4)),
        .init(kind: .swap, model: .proV2, profileID: nil, source: .button(9), destination: .button(10)),
    ]
    try expectEqual(plan.physicalTransfers, expected, "Resolve each model's names independently of button placement")
    let swapped = try mergedAllApplicationsDraft(plan, current: saved, models: models)
    try expectEqual(swapped.bindings(for: .proV2, profileID: nil)[.button(9)], pro[.button(10)],
                    "Swap the matching Pro v2 bindings even when their locations differ")
    try expectEqual(swapped.bindings(for: .express, profileID: nil)[.button(2)], xpress[.button(4)], "Swap the matching Xpress bindings")

    let mixed = try await fixture.generate("Copy “Copy” to Button 4.", mappings: saved, models: models, profileID: nil)
    let copied = try mergedAllApplicationsDraft(mixed, current: saved, models: models)
    try expectEqual(copied.bindings(for: .proV2, profileID: nil)[.button(8)], pro[.button(9)],
                    "Resolve Copy on the target model and remap the explicit reference button by location")
    try expectEqual(copied.bindings(for: .proV2, profileID: nil)[.button(10)], pro[.button(10)],
                    "Keep the Pro v2 Paste mapping on its separate button")

    var incomplete = saved
    incomplete.defaults[ShuttleModel.proV2.rawValue]?[.button(10)].note = "Insert"
    let reply = try await fixture.generate("swap copy and paste", mappings: incomplete, models: models, profileID: nil)
    let question = reply.clarificationQuestion ?? ""
    try expect(!reply.hasChanges && question.contains(ShuttleModel.proV2.name) && question.localizedCaseInsensitiveContains("Paste"),
               "Identify the model with a missing description before staging any changes")
    try expect(fixture.requests.isEmpty && fixture.trace.last == .clarification(.missingControl),
               "Ask about the missing model binding without calling the model")
    try fixture.expectNoQueries()
}

@MainActor
func testAssistantSwapsDescriptionsInACPAllApplications() async throws {
    let model = ShuttleModel.express
    let bindings = describedClipboardBindings()
    let unrelated = AppProfile(id: "editing", name: "Editing", devices: [model.rawValue: bindings])
    let saved = MappingSettings(defaults: [model.rawValue: bindings], profiles: [unrelated])
    let message = PresetEditMessage(role: .user, text: "Swap Copy and Paste on ShuttleXpress in All Applications preset.")
    let outcome = try await PresetEditPlanner.plan(messages: [message], settings: saved, progress: { _ in })
    guard case .transfer(let proposal, let transfers) = outcome else {
        try fail("Route the scoped request to the mapping review")
    }
    let reviewed = try PreparedPresetEdit(proposal, current: saved, physicalTransfers: transfers, usesRequestedNotesOnly: true)
    let updated = reviewed.settings.bindings(for: model, profileID: nil)
    try expectEqual(updated[.button(2)], bindings[.button(4)], "Swap the existing Paste binding into Button 2")
    try expectEqual(updated[.button(4)], bindings[.button(2)], "Preserve the Copy binding's full options at Button 4")
    try expectEqual(reviewed.review.rows.count, 2, "Review both changes in a single batch")
    try expectEqual(reviewed.settings.profile(withID: unrelated.id), unrelated, "Keep same-named bindings in other presets intact")
}

func testAssistantGroundedModelEdit() async throws {
    let fixture = AssistantFixture()
    let prompt = "In my editing setup, I'd like Button 2 to send F8 while I work."
    let plan = try await fixture.generate(prompt, generated: #"""
        {"kind":"edit","edits":[{"control":"button-2","targetEvidence":"Button 2",
          "action":{"kind":"shortcut","value":"F8","evidence":"F8"}}]}
        """#)
    let bindings = try fixture.preparedBindings(plan)
    try expect(bindings[.button(2)].shortcut?.keyCode == UInt16(kVK_F8), "Keep the explicitly requested key")
    try expect(fixture.requests == [prompt] && fixture.trace == [.modelCall, .route(.draft)],
               "Interpret the user turn only once")
    try fixture.expectNoQueries()
}

func testAssistantDraftsStandardMacOSShortcutsForAllApplications() async throws {
    let fixture = AssistantFixture()
    let saved = fixture.settings
    let plan = try await fixture.generate("In All Applications, map Button 2 to Copy.", profileID: nil)
    let copy = plan.edits.first?.matchedShortcut
    try expectEqual(copy?.source.kind, .standardMacOS, "Track provenance from the standard macOS catalog")
    try expectEqual(copy?.shortcut.label, "⌘C", "Verify keys on the current keyboard layout")
    let applied = try mergedAllApplicationsDraft(plan, current: saved)
    try expectEqual(applied.bindings(for: .express, profileID: nil)[.button(2)].shortcut, copy?.shortcut,
                    "Apply the verified shortcut to All Applications")
    try expectEqual(applied.profiles, saved.profiles, "Preserve app-specific profiles")

    let translated = try await fixture.generate("Assigne Button 4 à Coller.", generated: #"""
        {"kind":"edit","edits":[{"control":"button-4","targetEvidence":"Button 4",
          "action":{"kind":"appCommand","value":"Coller","evidence":"Coller","alternateMenuTitle":"Paste"}}]}
        """#, profileID: nil)
    try expectEqual(translated.edits.first?.matchedShortcut?.shortcut.label, "⌘V",
                    "Verify the model’s translated command against the catalog")

    let unknown = try await fixture.generate("Assign Button 2 to the Ripple Delete command.", profileID: nil)
    try expect(!unknown.hasChanges && unknown.clarificationQuestion != nil,
               "Ask for keys for a command outside the standard catalog")

    let wrongTitle = try await fixture.generate("Make Button 2 execute ‘Copy Link’.", generated: #"""
        {"kind":"edit","edits":[{"control":"button-2","targetEvidence":"Button 2",
          "action":{"kind":"appCommand","value":"Copy Link","alternateMenuTitle":"Copy"}}]}
        """#, profileID: nil)
    try expect(!wrongTitle.hasChanges, "Keep a quoted title distinct from a different standard command")

    let overview = try await fixture.generate("What keyboard shortcuts does Safari have?", generated: #"{"kind":"lookup"}"#,
                                              profileID: nil)
    try expect(overview.shortcutAnswer.isEmpty && overview.clarificationQuestion != nil,
               "Ask for an app-linked profile when browsing a specific app")
    try fixture.expectNoQueries()
}

func testAssistantVerifiesNamedAndHelpShortcuts() async throws {
    let fixture = AssistantFixture()
    let named = try await fixture.generate("For this editing profile, map Button 2 to Ripple Delete.", generated: #"""
        {"kind":"edit","edits":[{"control":"button-2","targetEvidence":"Button 2",
          "action":{"kind":"appCommand","value":"Ripple Delete","evidence":"Ripple Delete"}}]}
        """#)
    try expect(named.edits.first?.matchedShortcut == fixture.menu.first, "Keep the verified menu source")
    let bindings = try fixture.preparedBindings(named)
    try expect(bindings[.button(2)].shortcut == fixture.menu[0].shortcut, "Assign the verified live shortcut")
    try expect(fixture.requests.count == 1 && fixture.helpQueries.isEmpty, "Resolve the named action in one model call")

    let question = try await fixture.generate("Where would I find the shortcut for Reveal Frame?", generated: #"""
        {"kind":"lookup","lookup":{"command":"Reveal Frame","evidence":"Reveal Frame"}}
        """#)
    try expect(!question.hasChanges && question.shortcutAnswer == [fixture.help], "Return the verified Help shortcut and attribution")
    try expect(fixture.menus == ["org.example.PreviewEditor", "org.example.PreviewEditor"], "Read the correct menu once per lookup turn")
    try expect(fixture.helpQueries == ["Reveal Frame"], "Consult Help only for the missing command")
    try expect(fixture.requests.count == 2, "Keep both turns inside the single-call budget")
}

func testAssistantRejectsInventedKeysAndControls() async throws {
    let cases: [(String, String, AppleIntelligenceDraftModel.ClarificationReason)] = [
        ("For my editing setup, make Button 2 send F8 on this profile.",
         #"{"kind":"edit","edits":[{"control":"button-2","action":{"kind":"shortcut","value":"F9"}}]}"#, .missingAction),
        ("For my editing setup, make Button 2 send F8 on this profile.",
         #"{"kind":"edit","edits":[{"control":"button-4","action":{"kind":"shortcut","value":"F8"}}]}"#, .missingControl),
        ("For my editing setup, make the jog counterclockwise send F8 on this profile.",
         #"{"kind":"edit","edits":[{"control":"jog-right","action":{"kind":"shortcut","value":"F8"}}]}"#, .missingControl),
    ]
    for (prompt, output, reason) in cases {
        let fixture = AssistantFixture()
        let plan = try await fixture.generate(prompt, generated: output)
        try expect(!plan.hasChanges && plan.clarificationQuestion != nil && plan.shortcutAnswer.isEmpty,
                   "Ask a question rather than stage an invented key or control")
        try expect(fixture.trace.last == .clarification(reason) && fixture.requests.count == 1,
                   "Explain the missing evidence without retrying the model")
        try fixture.expectNoQueries()
    }
}

func testAssistantClarifiesMissingArguments() async throws {
    let cases: [(String, String, AppleIntelligenceDraftModel.ClarificationReason)] = [
        ("Make the button hit Escape.", #"{"kind":"reply","missing":"missingControl","message":"Which button?"}"#, .missingControl),
        ("Give Button 2 a different shortcut.", #"{"kind":"reply","missing":"missingAction","message":"Which shortcut?"}"#, .missingAction),
    ]
    for (prompt, output, reason) in cases {
        let fixture = AssistantFixture()
        let plan = try await fixture.generate(prompt, generated: output)
        try expect(!plan.hasChanges && plan.clarificationQuestion != nil, "Ask for the missing detail")
        try expect(fixture.trace.last == .clarification(reason) && fixture.requests.count <= 1, "Record the distinct clarification reason")
        try fixture.expectNoQueries()
    }
}

func testAssistantResolvesNumberedVerifiedChoice() async throws {
    let fixture = AssistantFixture()
    let prompt = "For my editing profile, map Button 4 to Trim Clip."
    let question = try await fixture.generate(prompt, generated: #"""
        {"kind":"edit","edits":[{"control":"button-4","targetEvidence":"Button 4",
          "action":{"kind":"appCommand","value":"Trim Clip","evidence":"Trim Clip"}}]}
        """#)
    try expect(!question.hasChanges && question.shortcutAnswer == Array(fixture.menu.suffix(2)),
               "Offer both verified shortcuts in menu order")
    try expect(fixture.trace.last == .clarification(.ambiguousShortcut), "Explain the reason for the numbered choices")

    let history: [AppleIntelligenceDraftMessage] = [
        .init(role: .user, text: prompt),
        .init(role: .assistant, text: question.clarificationQuestion ?? "", shortcuts: question.shortcutAnswer),
    ]
    let selected = try await fixture.generate("Map option 2 to Button 4.", generated: #"""
        {"kind":"edit","edits":[{"control":"button-4","targetEvidence":"Button 4",
          "action":{"kind":"appShortcut","shortcut":2}}]}
        """#, history: history)
    let bindings = try fixture.preparedBindings(selected)
    try expect(selected.edits.first?.matchedShortcut == fixture.menu[2] && bindings[.button(4)].shortcut == fixture.menu[2].shortcut,
               "Bind and attribute the previous numbered choice")
    try expect(fixture.menus.count == 2 && fixture.helpQueries.isEmpty, "Re-verify the selected menu option before editing")
    try expect(fixture.requests.count <= 2, "Keep both turns inside the single-call budget")
}

func testAssistantGroundsFollowUpsInCurrentChoicesAndFocus() async throws {
    let fixture = AssistantFixture()
    let history: [AppleIntelligenceDraftMessage] = [
        .init(role: .assistant, text: "1. Trim Clip (Clip). 2. Trim Clip (Edit).", shortcuts: Array(fixture.menu.suffix(2)))
    ]
    for prompt in ["Option 2 on Button 3", "Le 2 sur « Bouton 3 » stp"] {
        let selected = try await fixture.generate(prompt, history: history)
        try expectEqual(selected.edits.first?.matchedShortcut, fixture.menu.last, "Pick and verify the second menu item")
        try expectEqual(selected.edits.first?.trigger, ShuttleControl.button(3).key, "Keep the user's physical control")
    }
    let missing = try await fixture.generate("Option 3 on Button 4", history: history)
    try expect(!missing.hasChanges && missing.clarificationQuestion != nil, "Ask again for an unavailable choice")

    let old = fixture.menu[2]
    let stale = AppShortcutMatch(command: old.command, menuPath: old.menuPath,
                                 shortcut: Shortcut(keyCode: UInt16(kVK_F12)), source: old.source)
    let staleHistory: [AppleIntelligenceDraftMessage] = [.init(role: .assistant, text: "1. Trim Clip", shortcuts: [stale])]
    let invalid = try await fixture.generate("Option 1 on Button 4", history: staleHistory)
    try expect(!invalid.hasChanges && invalid.clarificationQuestion != nil, "Reject a shortcut that changed since it was offered")

    let negated = try await fixture.generate("Don't use option 2 on Button 3", history: history)
    try expect(!negated.hasChanges, "A negated selection must never stage a shortcut")
    var saved = fixture.settings
    saved.profiles[0].devices[ShuttleModel.express.rawValue]?[.button(3)] = BindingAction(kind: .shortcut,
        shortcut: Shortcut(keyCode: UInt16(kVK_F6)), repeatsWhileHeld: false, note: "Original")
    let focus = ShuttleControl.button(3).key
    let revision = try await fixture.generate("F7 on that selected button instead. Keep the label.", mappings: saved,
                                              focusedTrigger: focus)
    let imported = try AppleIntelligenceDraft.makeImport(plan: revision, model: .express,
                                                          target: .existing(profileID: "editor"), current: saved)
    let result = SettingsMerge(current: saved, incoming: imported.settings).settings.bindings(for: .express, profileID: "editor")
    try expectEqual(result[.button(3)].shortcut?.keyCode, UInt16(kVK_F7), "Change the key on the selected control")
    try expectEqual(result[.button(3)].note, "Original", "Retain the user's label")
    let multi = try await fixture.generate("Mets F7 à la place sur le bouton sélectionné. Garde la description.",
                                           mappings: saved, models: [.express, .proV2], focusedTrigger: focus)
    try expectEqual(multi.edits.compactMap(\.model), [.express], "A focused control belongs to one physical device")
    try expect(fixture.requests.isEmpty, "Resolve explicit context without a model call")
}

func testAssistantDoesNotRetryFailedModel() async throws {
    let fixture = AssistantFixture()
    do {
        _ = try await fixture.generate("How would you interpret my request to map Button 2 to a different command?")
    } catch {
        try expect(fixture.requests.count == 1 && fixture.trace == [.modelCall], "Report failure after one model call")
        try fixture.expectNoQueries()
        return
    }
    try fail("A failed model call should produce an error")
}
