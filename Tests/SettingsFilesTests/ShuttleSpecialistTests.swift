import Carbon.HIToolbox
import CoreGraphics
import Foundation
import os

#if canImport(FoundationModels)
import FoundationModels
#endif

private struct SpecialistFixture {
    typealias Stage = AssistantSpecialistStage
    typealias Specialist = ShuttleAssistantSpecialists
    typealias Output = ShuttleAssistantSpecialists.ModelOutput

    let settings: MappingSettings
    let menu: [AppShortcutMatch]
    let help: [AppShortcutMatch]
    private let log = OSAllocatedUnfairLock(initialState: Log())

    private struct Log: Sendable {
        var calls: [Specialist.ModelInput] = []
        var stages: [Stage] = []
        var menuReads = 0
    }

    init(help: [AppShortcutMatch] = [], menuOverride: [AppShortcutMatch]? = nil, stagedModifiers: UInt64 = 0) {
        self.help = help
        var editing = DeviceBindings()
        editing[.button(2)] = BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: UInt16(kVK_F5), modifiers: stagedModifiers),
                                            repeatsWhileHeld: true, note: "Keep my label", repeatIntervalMilliseconds: 370)
        editing[.button(4)] = BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: UInt16(kVK_F7)),
                                            repeatsWhileHeld: false, note: "Old right")
        settings = MappingSettings(profiles: [
            AppProfile(id: "editor", name: "Editing", devices: ["express": editing], targetBundleID: "org.example.Editor"),
            AppProfile(id: "handoff", name: "Handoff", devices: ["express": editing], targetBundleID: "org.example.Editor"),
        ])
        let source = AppShortcutSource(kind: .liveMenu, title: "Editor", url: nil)
        menu = menuOverride ?? [
            .init(command: "Find", menuPath: ["Edit"], shortcut: Shortcut(keyCode: UInt16(kVK_F4)), source: source),
            .init(command: "Find and Replace", menuPath: ["Edit"], shortcut: Shortcut(keyCode: UInt16(kVK_F9)), source: source),
        ]
    }

    var calls: [Specialist.ModelInput] { log.withLock { $0.calls } }
    var stages: [Stage] { log.withLock { $0.stages } }
    var menuReads: Int { log.withLock { $0.menuReads } }

    var sources: AppleIntelligenceDraftModel.ShortcutSources {
        let log = log, menu = menu, help = help
        return .init(menu: { bundleID in
            log.withLock { $0.menuReads += 1 }
            return bundleID == "org.example.Editor" ? .init(appMenuShortcuts: menu) : .init()
        }, catalog: { _ in help }, documentation: { _, query in AppShortcutLookup.rankedMatches(help, query: query) })
    }

    func generate(_ request: String, prior: [AppleIntelligenceDraftMessage] = [],
                  changedTriggers: [String] = [], focusedTrigger: String? = nil,
                  provider: @escaping Specialist.Model) async throws -> AppleIntelligenceDraftPlan {
        let log = log
        return try await AppleIntelligenceDraftModel.generate(
            messages: prior + [.init(role: .user, text: request)], model: .express, targetName: "Editing",
            targetBundleID: "org.example.Editor", current: settings,
            bindings: settings.bindings(for: .express, profileID: "editor"), combinations: [:],
            changedTriggers: changedTriggers, focusedTrigger: focusedTrigger, shortcutSources: sources, target: .existing(profileID: "editor"),
            strategy: .specialists, stages: { stage in log.withLock { $0.stages.append(stage) } },
            specialistModel: { message in
                log.withLock { $0.calls.append(message) }
                return try await provider(message)
            }
        )
    }

    func prepared(_ plan: AppleIntelligenceDraftPlan) throws -> DeviceBindings {
        let result = try AppleIntelligenceDraft.makeImport(plan: plan, model: .express, target: .existing(profileID: "editor"),
                                                           current: settings)
        return result.settings.bindings(for: .express, profileID: "editor")
    }
}

func testShuttleSpecialistsDraftLiteralJogScrollActions() async throws {
    let fixture = SpecialistFixture()
    let plan = try await fixture.generate("Counterclockwise jog should scroll down, and Clockwise jog should scroll up.") { _ in
        try fail("Explicit scroll actions should be prepared without model interpretation")
    }
    let bindings = try fixture.prepared(plan)
    try expectEqual(bindings[.jog(-1)].kind, .scroll, "Use native scroll for a counterclockwise turn")
    try expectEqual(bindings[.jog(-1)].scrollDirection, .down, "Honor the named counterclockwise action")
    try expectEqual(bindings[.jog(1)].kind, .scroll, "Use native scroll for a clockwise turn")
    try expectEqual(bindings[.jog(1)].scrollDirection, .up, "Honor the named clockwise action")
    try expectEqual(bindings[.button(2)].note, "Keep my label", "Preserve unrelated bindings")
    try expect(fixture.calls.isEmpty && fixture.menuReads == 0, "A literal scroll does not need model calls or menu lookup")
}

func testShuttleSpecialistsDistinguishStandardCommandsFromProfiles() async throws {
    let fixture = SpecialistFixture()
    var settings = fixture.settings
    settings.profiles.append(AppProfile(id: "copy-preset", name: "Copy", devices: [:], targetBundleID: "org.example.Copy"))
    let saved = settings
    func generate(_ prompt: String) async throws -> AppleIntelligenceDraftPlan {
        try await AppleIntelligenceDraftModel.generate(
            messages: [.init(role: .user, text: prompt)], model: .express,
            targetName: MappingSettings.defaultProfileDisplayName, current: saved,
            bindings: saved.bindings(for: .express, profileID: nil), combinations: [:],
            shortcutSources: fixture.sources, target: .existing(profileID: nil), strategy: .specialists,
            specialistModel: { _ in try fail("Unambiguous commands and foreign targets can be handled locally") }
        )
    }

    let plan = try await generate("In All Applications, map Button 2 to Copy.")
    try expectEqual(plan.edits.first?.matchedShortcut?.shortcut.label, "⌘C",
                    "Treat Copy as the standard command in an exact assignment")
    let foreign = try await generate("In Copy, map Button 2 to Paste.")
    try expect(!foreign.hasChanges, "Reject an explicit request to edit the saved Copy profile")
    try expectEqual(fixture.menuReads, 0, "Avoid app lookup while editing All Applications")
}

func testShuttleSpecialistsGroundStandardMacOSCommandsInAllApplications() async throws {
    let fixture = SpecialistFixture()
    let target = AppleIntelligenceDraftTarget.existing(profileID: nil)
    let plan = try await AppleIntelligenceDraftModel.generate(
        messages: [.init(role: .user, text: "Assigne Button 2 à Coller.")],
        model: .express, targetName: MappingSettings.defaultProfileDisplayName, current: fixture.settings,
        bindings: fixture.settings.bindings(for: .express, profileID: nil), combinations: [:],
        shortcutSources: fixture.sources, target: target, strategy: .specialists, specialistModel: { input in
            try expect(input.context.contains("Available standard macOS commands"), "Supply verified catalog titles to the model")
            switch input.role {
            case .intent: return .init(intent: .bind, command: "Paste", evidence: "Coller")
            case .binding:
                return .init(operations: [.init(control: "button-2", evidence: "Button 2", action: "appCommand",
                                                value: "Paste", actionEvidence: "Coller")])
            case .review: return .init(decision: .accept)
            default: try fail("Unexpected specialist role: \(input.role)")
            }
        }
    )
    let paste = plan.edits.first?.matchedShortcut
    try expectEqual(paste?.source.kind, .standardMacOS, "Keep standard macOS provenance after review")
    try expectEqual(paste?.shortcut.label, "⌘V", "Verify the recognized action against catalog evidence")
    let result = try AppleIntelligenceDraft.makeImport(plan: plan, model: .express, target: target, current: fixture.settings)
    let applied = SettingsMerge(current: fixture.settings, incoming: result.settings).settings
    try expectEqual(applied.bindings(for: .express, profileID: nil)[.button(2)].shortcut, paste?.shortcut,
                    "Apply the reviewed proposal to All Applications")
    try expectEqual(applied.profiles, fixture.settings.profiles, "Preserve app-specific profiles")
    try expectEqual(fixture.menuReads, 0, "Avoid opening or reading any application")
}

func testShuttleSpecialistsPreferExactMenuTitleWithProvenance() async throws {
    let fixture = SpecialistFixture()
    let draft = try await fixture.generate("Quel raccourci lance « Find and Replace » dans cet éditeur ?") { request in
        switch request.role {
        case .intent:
            try expect(request.context.contains("Find and Replace"), "Give the interpreter real menu command titles")
            return .init(intent: .lookup, language: "fr", command: "Find and Replace", evidence: "Find and Replace")
        case .lookup:
            return .init(command: "Find", evidence: "Find and Replace")
        default:
            try fail("Unexpected role \(request.role)")
        }
    }
    try expect(!draft.hasChanges, "Lookup cannot create mappings")
    try expectEqual(draft.shortcutAnswer.map(\.command), ["Find and Replace"], "Prefer the exact user title over a competing model choice")
    try expectEqual(draft.shortcutAnswer.first?.verifiedBundleID, "org.example.Editor", "Bind the result to the tool's application")
    try expectEqual(fixture.menuReads, 1, "Reuse the scoped menu snapshot during specialist lookup")
}

func testShuttleSpecialistsRepairContradictoryClearAndPreserveMetadata() async throws {
    let fixture = SpecialistFixture()
    let request = "Could you let Button 2 fire F8 in this setup? The existing label can stay."
    let draft = try await fixture.generate(request) { model in
        switch model.role {
        case .intent:
            return .init(intent: .revise)
        case .revision:
            return .init(operations: [.init(control: "button-2", evidence: "Button 2", action: "none", actionEvidence: "fire F8")])
        case .repair:
            return .init(operations: [.init(control: "button-2", evidence: "Button 2", action: "shortcut", value: "F8", actionEvidence: "F8")])
        case .review:
            try expect(model.candidate?.contains("interval=370") == true, "Review the actual prepared repeat setting")
            return .init(decision: .accept)
        default:
            try fail("Unexpected role \(model.role)")
        }
    }
    let result = try fixture.prepared(draft)
    try expectEqual(fixture.calls.map(\.role), [.intent, .revision, .repair, .review], "Reject the incompatible action in Swift before review")
    try expectEqual(result[.button(2)].shortcut?.keyCode, UInt16(kVK_F8), "Set the literal key without clearing")
    try expectEqual(result[.button(2)].note, "Keep my label", "Preserve unspecified metadata")
    try expectEqual(result[.button(2)].repeatIntervalMilliseconds, 370, "Preserve the configured repeat interval")
    try expectEqual(fixture.menuReads, 0, "Exact user keys need no menu reads")
    let firstBinding = try await fixture.generate("Map Button 3 to F8.") { input in
        try fail("A complete literal command should use the direct route, got \(input.role)")
    }
    let newBinding = try fixture.prepared(firstBinding)[.button(3)]
    try expect(newBinding.isAssigned && !newBinding.repeatsWhileHeld,
               "A previously unassigned button must not gain repeat behavior.")
}

func testShuttleSpecialistsReviewRepairedTransfer() async throws {
    let fixture = SpecialistFixture()
    let draft = try await fixture.generate("Verschiebe Button 2 auf Button 4 und lasse den alten Knopf frei.") { input in
        switch input.role {
        case .intent:
            return .init(intent: .transfer, language: "de")
        case .revision, .repair:
            return .init(operations: [.init(control: "button-4", evidence: "Button 4",
                                             action: input.role == .revision ? "swap" : "move",
                                             actionEvidence: "Button 2", source: "button-2")])
        case .review:
            try expect(input.candidate?.contains("button-2") == true && input.candidate?.contains("button-4") == true,
                       "Review the before and after effects on both controls")
            return .init(decision: .accept)
        default:
            try fail("Unexpected role \(input.role)")
        }
    }
    let result = try fixture.prepared(draft)
    try expectEqual(fixture.calls.map(\.role), [.intent, .revision, .repair, .review],
                    "Reject the contradicted transfer kind before reviewing the repaired effects")
    try expect(!result[.button(2)].isAssigned, "Move clears the source")
    try expectEqual(result[.button(4)].note, "Keep my label", "Move the assignment and description together")
}

func testShuttleSpecialistsRejectStaleChoicesAndExpandedLayout() async throws {
    let fixture = SpecialistFixture()
    var stale = fixture.menu[0]
    stale.verifiedBundleID = "org.example.Other"
    let prior: [AppleIntelligenceDraftMessage] = [.init(role: .assistant, text: "", shortcuts: [stale])]
    let selection = try await fixture.generate("Pon el atajo de tu respuesta en Button 2.", prior: prior) { input in
        if input.role == .intent { return .init(intent: .bind, language: "es") }
        return .init(operations: [.init(control: "button-2", evidence: "Button 2", action: "previousChoice",
                                         actionEvidence: "el atajo de tu respuesta", option: 1)])
    }
    try expect(!selection.hasChanges, "Reject a choice from a different app even when the current app also has the key")

    let layout = try await fixture.generate("Can Button 2 send F8 on its own?") { input in
        try expectEqual(input.role, .intent, "Conflicting layout intent cannot reach any layout specialist")
        return .init(intent: .layout)
    }
    try expect(!layout.hasChanges, "Never expand an explicit single binding into a layout")
    try expect(!fixture.stages.contains { $0.stage == "preview" && $0.outcome == "completed" }, "Unsafe candidates cannot reach Preview")
}

func testShuttleSpecialistsAskForAmbiguousPresetAndReportCancellation() async throws {
    let fixture = SpecialistFixture()
    let outcome = try await PresetEditPlanner.plan(
        messages: [.init(role: .user, text: "Editing or Handoff? I haven't decided where Button 2 should send F8.", shortcuts: nil)],
        settings: fixture.settings, progress: { _ in }, shortcutSources: fixture.sources,
        strategy: .specialists, specialistModel: { _ in
            .init(intent: .bind, profile: 1, evidence: "Editing")
        }
    )
    guard case .reply(let question, _) = outcome else { try fail("An undecided profile must not produce a proposal") }
    try expectEqual(question, "Which saved preset should I use?", "Ask for a preset instead of choosing one")
    do {
        _ = try await fixture.generate("Saisis une nouvelle commande pour le centre") { _ in throw CancellationError() }
        try fail("Cancellation should propagate")
    } catch is CancellationError {
        try expect(fixture.stages.contains { $0.stage == "intent" && $0.outcome == "cancelled" }, "Record cancellation without staging a draft")
    }
}

func testShuttleSpecialistsRejectForeignPresetAndPartialChord() async throws {
    let fixture = SpecialistFixture()
    let otherPreset = try await fixture.generate("In Handoff, map Button 2 to F8.") { input in
        try fail("A request explicitly naming a different preset must fail before the model.")
    }
    try expect(!otherPreset.hasChanges, "Never stage a change on the unrelated open preset")
    let partial = try await fixture.generate("Could you let Button 2 send Ctrl + F8 in this setup?") { input in
        if input.role == .intent { return .init(intent: .revise) }
        return .init(operations: [.init(control: "button-2", evidence: "Button 2", action: "shortcut", value: "F8", actionEvidence: "F8")])
    }
    try expect(!partial.hasChanges, "Do not strip the modifier by citing a chord's last component")
    try expect(!fixture.calls.contains(where: { $0.role == .review }), "Plausible incorrect output fails the Swift literal check")
}

func testShuttleSpecialistsFindExactHelpTitleAndAuditParaphrases() async throws {
    let help = AppShortcutMatch(command: "Find and Replace All", menuPath: ["Edit"],
                               shortcut: Shortcut(keyCode: UInt16(kVK_F10)), source: .init(kind: .bundledHelp, title: "Editor Help", url: nil))
    let fixture = SpecialistFixture(help: [help])
    let exact = try await fixture.generate("Which key is listed for « Find and Replace All »?") { input in
        if input.role == .intent { return .init(intent: .lookup, command: "Find", evidence: "Find") }
        return .init(command: "Find", evidence: "Find")
    }
    try expectEqual(exact.shortcutAnswer.first?.command, help.command, "Exact bundled Help title wins over the shorter live title")
    try expectEqual(exact.shortcutAnswer.first?.source, help.source, "Keep the source of the actual match")
    let approximate = try await fixture.generate("How do I print a test page from this editor?") { input in
        switch input.role {
        case .intent: return .init(intent: .lookup, command: "print a test page", evidence: "print a test page")
        case .lookup: return .init(command: "Find", evidence: "print a test page")
        case .review: return .init(decision: .clarify, missing: .unverifiedShortcut)
        default: try fail("Unexpected role")
        }
    }
    try expect(approximate.shortcutAnswer.isEmpty, "Do not attach a verified but unrelated key after independent review")
    try expect(fixture.calls.contains { $0.role == .review && $0.intent == .lookup }, "Audit non-exact lookup matches independently")
}

func testShuttleSpecialistsReviewCanonicalRingAndHeldChords() async throws {
    let fixture = SpecialistFixture()
    let cases = [
        ("Assigned Shuttle L7 to cmd + 7", "shuttle--7"),
        ("Beim Drehen des Jograds gegen den Uhrzeigersinn, während Taste 2 gedrückt bleibt, möchte ich F9 senden.", "2|jog-left")
    ]
    for (text, trigger) in cases {
        let plan = try await fixture.generate(text) { model in
            if model.role == .intent { return .init(intent: .bind, missing: .missingAction) }
            guard model.role == .review else { try fail("Review a verified hardware/key pair without serializing it through another model.") }
            try expect(model.candidate?.contains(trigger) == true, "Review the explicit canonical input: \(trigger)")
            return .init(decision: .accept)
        }
        try expectEqual(plan.edits.map(\.trigger), [trigger], "Carry exact inputs through the binding pipeline")
        let bindings = try fixture.prepared(plan)
        try expectEqual(bindings[.button(2)].note, "Keep my label", "A held gesture does not replace the standalone button")
    }
    let contradictory = try await fixture.generate(cases[0].0) { model in
        if model.role == .intent { return .init(intent: .bind) }
        return .init(decision: .accept, issue: "Missing input.", missing: .missingControl)
    }
    try expect(!contradictory.hasChanges, "A contradictory review cannot stage even an otherwise valid binding.")
}

func testShuttleSpecialistsIgnoreUngroundedOptionalMetadata() async throws {
    let fixture = SpecialistFixture()
    let preserved = try await fixture.generate("Please make Button 2 type the words “Blue lantern” when I press it.") { model in
        switch model.role {
        case .intent: return .init(intent: .bind)
        case .binding:
            return .init(operations: [.init(control: "button-2", action: "typeText", value: "Blue lantern",
                                            note: "Blue lantern", repeats: false, repeatEvidence: "Blue lantern")])
        case .review:
            try expect(model.candidate?.contains("label=\"Keep my label\" repeat=true interval=370") == true,
                       "Review the actual preserved metadata")
            return .init(decision: .accept)
        default: try fail("Unexpected role \(model.role)")
        }
    }
    let unchanged = try fixture.prepared(preserved)[.button(2)]
    try expectEqual(unchanged.text, "Blue lantern", "Apply the requested text action")
    try expectEqual(unchanged.note, "Keep my label", "A quoted text payload cannot replace the label")
    try expect(unchanged.repeatsWhileHeld && unchanged.repeatIntervalMilliseconds == 370,
               "Ungrounded repeat defaults cannot replace an existing repeat setting")

    let requested = try await fixture.generate("Please make Button 4 type “Blue lantern”, repeat while held, and label it “Insert label”.") { model in
        switch model.role {
        case .intent: return .init(intent: .bind)
        case .binding:
            return .init(operations: [.init(control: "button-4", action: "typeText", value: "Blue lantern",
                                            note: "Insert label", repeats: true, repeatEvidence: "repeat while held")])
        case .review: return .init(decision: .accept)
        default: try fail("Unexpected role \(model.role)")
        }
    }
    let updated = try fixture.prepared(requested)[.button(4)]
    try expectEqual(updated.note, "Insert label", "Keep a grounded requested label")
    try expect(updated.repeatsWhileHeld, "Keep a grounded repeat instruction")
}

@MainActor
func testShuttleSpecialistsDecodeOneOperationWithoutArraySchema() async throws {
    let single = ShuttleAssistantSpecialists.ModelInput(role: .binding, intent: .bind, request: "Type Blue lantern using Button 2.",
                                                      deviceIDs: ["express"], operationLimit: 1)
    let operation = #"{"control":"button-2","action":"typeText","value":"Blue lantern"}"#
    let response = try ShuttleAssistantSpecialists.decodeResponse(Data("{\"operation\":\(operation)}".utf8), for: single)
    try expectEqual(response.operations?.count, 1, "Normalize the singleton object into one typed operation")
    try expectEqual(response.operations?.first?.value, "Blue lantern", "Keep the original action value")

    let clarification = try ShuttleAssistantSpecialists.decodeResponse(Data(#"{"decision":"clarify","missing":"missingControl"}"#.utf8), for: single)
    try expect(clarification.operations == nil && clarification.decision == .clarify && clarification.missing == .missingControl,
               "A singleton response can still ask which control to edit")

    let batch = ShuttleAssistantSpecialists.ModelInput(role: .revision, intent: .revise, request: "Update these two buttons.",
                                                      deviceIDs: ["express"], operationLimit: 2)
    let multiple = try ShuttleAssistantSpecialists.decodeResponse(Data("{\"operations\":[\(operation),\(operation)]}".utf8), for: batch)
    try expectEqual(multiple.operations?.count, 2, "Keep the array wire format for actions that may have multiple operations")

    #if canImport(FoundationModels)
    if #available(macOS 26.0, *) {
        let singletonSchema = try String(decoding: JSONEncoder().encode(ShuttleAssistantSpecialists.schema(for: single)), as: UTF8.self)
        let batchSchema = try String(decoding: JSONEncoder().encode(ShuttleAssistantSpecialists.schema(for: batch)), as: UTF8.self)
        try expect(singletonSchema.contains("\"operation\"") && !singletonSchema.contains("\"operations\""),
                   "Use an optional object rather than a dynamic array capped at one")
        try expect(batchSchema.contains("\"operations\""), "Retain the bounded array shape for batch requests")
    }
    #endif
}


func testShuttleSpecialistsChangeOnlyStagedModifiers() async throws {
    let fixture = SpecialistFixture(stagedModifiers: CGEventFlags([.maskShift, .maskCommand]).rawValue)
    let plan = try await fixture.generate("Remplace Maj par Contrôle dans le brouillon. Garde F5 et le libellé.",
                                          changedTriggers: ["button-2"]) { input in
        switch input.role {
        case .intent: return .init(intent: .bind, language: "fr")
        case .revision:
            try expectEqual(input.allowedActions, ["modifyShortcut"], "Scope the specialist to the staged modifier edit")
            try expect(input.context.contains("button-2:") && input.context.contains("Keep my label"),
                       "Supply the actual staged binding and its metadata")
            return .init(operations: [.init(control: "stagedControl", action: "shortcut", value: "Shift+A")])
        case .repair:
            return .init(operations: [.init(control: "stagedControl", action: "modifyShortcut", value: "Contrôle",
                                            actionEvidence: "Remplace Maj par Contrôle")])
        case .review: return .init(decision: .accept)
        default: try fail("Unexpected role \(input.role)")
        }
    }
    let revised = try fixture.prepared(plan)[.button(2)]
    try expectEqual(fixture.calls.map(\.role), [.intent, .revision, .repair, .review],
                    "Reject an unrelated replacement before review")
    try expectEqual(revised.shortcut?.keyCode, UInt16(kVK_F5), "Retain the physical key code")
    try expectEqual(revised.shortcut?.modifiers, CGEventFlags([.maskControl, .maskCommand]).rawValue,
                    "Replace only the requested modifier")
    try expectEqual(revised.note, "Keep my label", "Retain the staged label")
    try expectEqual(revised.repeatIntervalMilliseconds, 370, "Retain the staged interval")
}

func testShuttleSpecialistsPreserveActionsInLabelOnlyEdits() async throws {
    let fixture = SpecialistFixture()
    let plan = try await fixture.generate("Change the display label of the selected control to „Folder action“.",
                                          focusedTrigger: "button-2") { input in
        switch input.role {
        case .intent: return .init(intent: .label)
        case .revision:
            return .init(operations: [.init(control: "focusedControl", action: "typeText", value: "Folder action")])
        case .repair:
            return .init(operations: [.init(control: "focusedControl", action: "changeLabel", note: "Folder action")])
        case .review: return .init(decision: .accept)
        default: try fail("Unexpected role \(input.role)")
        }
    }
    let renamed = try fixture.prepared(plan)[.button(2)]
    try expectEqual(renamed.shortcut?.keyCode, UInt16(kVK_F5), "A display label is metadata")
    try expectEqual(renamed.note, "Folder action", "Keep the exact quoted caption")
    try expectEqual(renamed.repeatIntervalMilliseconds, 370, "A label edit leaves repeat untouched")
}

func testShuttleSpecialistsUseScopedMenuPathAndVerifiedFollowupChoice() async throws {
    let source = AppShortcutSource(kind: .liveMenu, title: "Editor", url: nil)
    let rows = [
        AppShortcutMatch(command: "Inspector", menuPath: ["Tools"], shortcut: Shortcut(keyCode: UInt16(kVK_F2)), source: source),
        AppShortcutMatch(command: "Inspector", menuPath: ["Window"], shortcut: Shortcut(keyCode: UInt16(kVK_F3)), source: source),
    ]
    let fixture = SpecialistFixture(menuOverride: rows)
    let scoped = try await fixture.generate("What goes with “Inspector” under the Window menu?") { input in
        try expectEqual(input.role, .intent, "The visible menu path disambiguates identical titles")
        return .init(intent: .lookup)
    }
    try expectEqual(scoped.shortcutAnswer.map(\.menuPath), [["Window"]], "An exact title does not override the named path")

    let answer = AppleIntelligenceDraftMessage(role: .assistant, text: "", shortcuts: rows)
    let plan = try await fixture.generate("Use the second option from that answer on Button 4.", prior: [answer]) { input in
        switch input.role {
        case .intent: return .init(intent: .bind)
        case .binding:
            return .init(operations: [.init(control: "button-4", action: "previousChoice", actionEvidence: "second option", option: 2)])
        case .review: return .init(decision: .accept)
        default: try fail("Unexpected role \(input.role)")
        }
    }
    try expectEqual(try fixture.prepared(plan)[.button(4)].shortcut?.keyCode, UInt16(kVK_F3),
                    "Revalidate the displayed choice without interpreting the hardware number as an option")
    try expectEqual(plan.edits.first?.matchedShortcut?.menuPath, ["Window"], "Carry exact provenance through the follow-up")
}

func testShuttleSpecialistsRejectSplitTransfersAndTruncatedText() async throws {
    let fixture = SpecialistFixture()
    let transfer = try await fixture.generate("Swap the bindings on Button 2 and Button 4, including their descriptions.") { input in
        switch input.role {
        case .intent: return .init(intent: .transfer)
        case .revision:
            return .init(operations: [.init(control: "button-2", action: "none", actionEvidence: "Swap")])
        case .repair:
            return .init(operations: [.init(control: "button-4", evidence: "Button 4", action: "swap",
                                            actionEvidence: "Button 2", source: "button-2")])
        case .review: return .init(decision: .accept)
        default: try fail("Unexpected role \(input.role)")
        }
    }
    try expectEqual(transfer.physicalTransfers?.map(\.kind), [.swap], "A swap is a single atomic move between two real bindings")
    try expectEqual(try fixture.prepared(transfer)[.button(4)].note, "Keep my label", "Carry metadata with the source")

    let typed = try await fixture.generate("Avec Button 3, insère exactement « garde « point A » » dans mon éditeur.") { input in
        switch input.role {
        case .intent: return .init(intent: .bind, language: "fr")
        case .binding: return .init(operations: [.init(control: "button-3", action: "typeText", value: " garde ")])
        case .repair: return .init(operations: [.init(control: "button-3", action: "typeText", value: " garde « point A » ")])
        case .review: return .init(decision: .accept)
        default: try fail("Unexpected role \(input.role)")
        }
    }
    try expectEqual(try fixture.prepared(typed)[.button(3)].text, " garde « point A » ",
                    "Use the whole outer operand, including nested punctuation")
}


func testShuttleSpecialistsDisambiguateProseFromLiteralChords() async throws {
    let spanish = "En el borrador abierto cambia de Mayús a Control solo en Button 2. La tecla y la etiqueta siguen igual."
    let specialist = ShuttleRequestGrounding(request: spanish, focus: nil, model: .express, usesHardwareAliases: true)
    try expect(!specialist.hasLiteralKey, "A Spanish preposition is not the letter A in a shortcut.")
    for literal in ["Map Button 2 to Shift+A.", "Map Button 2 to ⇧A.", "Map Button 2 to “Shift A”."] {
        let grounded = ShuttleRequestGrounding(request: literal, focus: nil, model: .express, usesHardwareAliases: true)
        try expect(grounded.hasLiteralKey, "Recognize the marked chord in \(literal)")
    }

    let fixture = SpecialistFixture(stagedModifiers: CGEventFlags.maskShift.rawValue)
    let plan = try await fixture.generate(spanish, changedTriggers: ["button-2"]) { input in
        switch input.role {
        case .intent: return .init(intent: .bind, language: "es")
        case .revision:
            try expectEqual(input.allowedActions, ["modifyShortcut"], "Keep the modifier edit tied to the staged key")
            return .init(operations: [.init(control: "stagedControl", action: "modifyShortcut",
                                            value: "Control", actionEvidence: "Mayús a Control")])
        case .review: return .init(decision: .accept)
        default: try fail("Unexpected role \(input.role)")
        }
    }
    try expectEqual(try fixture.prepared(plan)[.button(2)].shortcut,
                    Shortcut(keyCode: UInt16(kVK_F5), modifiers: CGEventFlags.maskControl.rawValue),
                    "Maintain the F-key instead of assigning Shift+A")
}

func testShuttleSpecialistsDoNotFanOutACombinationKey() async throws {
    let fixture = SpecialistFixture()
    for prompt in [
        "Al pulsar Button 1 y Button 5 a la vez quiero F6. Sus funciones individuales se conservan.",
        "Gleichzeitiges Drücken von Button 1 und Button 5 soll F6 senden. Einzeln bleiben die Belegungen gleich."
    ] {
        let plan = try await fixture.generate(prompt) { input in
            switch input.role {
            case .intent: return .init(intent: .bind)
            case .binding:
                return .init(operations: [.init(control: "1+5", evidence: "Button 1", action: "shortcut", value: "F6")])
            case .review:
                try expect(input.candidate?.contains("1+5") == true, "Review the model-selected hardware combination")
                return .init(decision: .accept)
            default: try fail("Unexpected role \(input.role)")
            }
        }
        try expectEqual(plan.edits.map(\.trigger), ["1+5"], "Preserve the standalone button actions")
    }

    let noSplit = try await fixture.generate("Use F6 for the pair Button 1 and Button 5.") { input in
        switch input.role {
        case .intent: return .init(intent: .bind)
        case .binding, .repair:
            return .init(operations: [.init(control: "button-1", evidence: "Button 1", action: "shortcut", value: "F6"),
                                      .init(control: "button-5", evidence: "Button 5", action: "shortcut", value: "F6")])
        default: try fail("A single explicit F6 cannot authorize separate edits for both buttons.")
        }
    }
    try expect(!noSplit.hasChanges, "Reject duplicated standalone edits even when the input needs clarification")
}
