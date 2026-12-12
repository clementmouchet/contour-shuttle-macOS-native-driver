import Carbon.HIToolbox
import CoreGraphics
import Foundation

func testAppleIntelligenceShortcutIntent() throws {
    let assignment = #"{"requestedResult":"bindNumberedButton","appCommand":"Copier le XPath","alternateMenuTitle":"Copy XPath","buttonNumber":4,"targetDevice":"express"}"#
    let intent = try JSONDecoder().decode(AppleIntelligenceShortcutIntent.self, from: Data(assignment.utf8))
    try expect(intent.commands == ["Copier le XPath", "Copy XPath"] && intent.buttonNumber == 4,
               "Keep the model's command and the alternate menu title in order")
    try expect(intent.targets(in: [.express, .proV2]) == [.express] && intent.targets(in: [.proV2]) == nil,
               "Keep a model-specific assignment in scope")
    let overview = #"{"requestedResult":"findShortcut","appCommand":"findShortcut"}"#
    let empty = try JSONDecoder().decode(AppleIntelligenceShortcutIntent.self, from: Data(overview.utf8))
    try expect(empty.commands.isEmpty, "A schema identifier cannot become a command to look up")
}

func testAppleIntelligenceDraftShortcutSource() throws {
    let model = ShuttleModel.express
    let command = AppShortcutMatch(command: "Split Layer", menuPath: ["Edit", "Split Layer"],
                                   shortcut: Shortcut(keyCode: 113, keyLabel: "F15"),
                                   source: .init(kind: .liveMenu, title: "Editor Menu", url: nil))
    let saved = MappingSettings()
    let draft = try AppleIntelligenceDraft.makeAttributedImport(
        plan: .init(edits: [.init(trigger: "button-2", action: "shortcut", value: "shortcut-1", matchedShortcut: command)]),
        model: model, target: .existing(profileID: nil), current: saved, sources: [:]
    )
    let working = SettingsMerge(current: saved, incoming: draft.imported.settings).settings
    let review = AppleIntelligenceDraftReview(model: model, current: saved, incoming: draft.imported.settings,
                                              shortcutSources: draft.sources)
    let assigned = working.bindings(for: model, profileID: nil)[.button(2)]
    try expect(assigned.shortcut == command.shortcut && assigned.note == command.command,
               "Use the exact native shortcut and its command name from the lookup")
    let row = review.rows.first { $0.id == .control(.button(2)) }
    try expect(row?.shortcutSource == command && row?.note == command.command,
               "The proposed shortcut carries its verified source and note")
    let moved = try AppleIntelligenceDraft.makeAttributedImport(
        plan: .init(edits: [.init(trigger: "button-3", action: "move", value: "button-2")]),
        model: model, target: .existing(profileID: nil), current: working, sources: draft.sources
    )
    try expect(moved.sources == ["button-3": command], "Move the source with its verified shortcut")
    let revised = SettingsMerge(current: saved, incoming: moved.imported.settings).settings
    try expect(revised.bindings(for: model, profileID: nil)[.button(3)] == assigned,
               "Moving a shortcut preserves its complete binding and note")
    let replaced = try AppleIntelligenceDraft.makeAttributedImport(
        plan: .init(edits: [.init(trigger: "button-3", action: "shortcut", value: "Space")]),
        model: model, target: .existing(profileID: nil), current: revised, sources: moved.sources
    )
    try expect(replaced.sources.isEmpty, "An explicit replacement should clear the old shortcut source")
}

func testAppleIntelligenceDraftScope() throws {
    let model = ShuttleModel.proV2
    let otherDevice = DeviceBindings.editingDefaults
    let existingShortcut = BindingAction(kind: .shortcut, shortcut: .arrow(1), note: "Step forward")
    let inherited = ShuttleCombination(buttons: [14], wheel: .jog(-1))
    let local = ShuttleCombination(buttons: [15], wheel: .jog(1))
    var globals = DeviceBindings.editingDefaults
    globals.combinations = [inherited: existingShortcut]
    var bindings = DeviceBindings.editingDefaults
    bindings[.button(14)] = existingShortcut
    bindings[.shuttle(0)] = existingShortcut
    bindings[.shuttle(-3)] = BindingAction(kind: .shortcut, shortcut: .arrow(-1), note: "Ring label")
    bindings.combinations = [local: existingShortcut]
    let profile = AppProfile(id: "com.example.editor", name: "Example", devices: [
        model.rawValue: bindings, ShuttleModel.express.rawValue: otherDevice,
    ], isAutomaticDefault: true)
    let current = MappingSettings(defaults: [model.rawValue: globals], profiles: [profile])
    let plan = AppleIntelligenceDraftPlan(edits: [
        .init(trigger: "shuttle-all", action: "scroll", value: "vertical"),
        .init(trigger: "14|shuttle-all", action: "scroll", value: "horizontal"),
    ])
    let imported = try AppleIntelligenceDraft.makeImport(
        plan: plan, model: model, target: .existing(profileID: profile.id), current: current
    )
    let merged = SettingsMerge(current: current, incoming: imported.settings).settings
    let result = merged.bindings(for: model, profileID: profile.id)
    for position in -7...7 where position != 0 {
        let control = ShuttleControl.shuttle(position)
        let combination = ShuttleCombination(buttons: [14], wheel: control)
        try expect(result[control].usesSmoothShuttleScroll && result[control].scrollDirection == (position < 0 ? .up : .down),
                   "Draft vertical scrolling on every noncenter detent")
        try expect(result.combinations?[combination]?.usesSmoothShuttleScroll == true
                   && result.combinations?[combination]?.scrollDirection == (position < 0 ? .left : .right),
                   "Draft horizontal scrolling while holding Button 14")
    }
    try expect(result[.button(14)] == existingShortcut && result[.shuttle(0)] == existingShortcut
               && result[.shuttle(-3)].note == "Ring label",
               "Keep the standalone button, Center action, and edited control note")
    try expect(merged.defaults == current.defaults && merged.profiles[0].devices[ShuttleModel.express.rawValue] == otherDevice
               && merged.profiles[0].isAutomaticDefault == true && result.combinations?[local] == existingShortcut
               && merged.combinationActions(for: model, profileID: profile.id)[inherited] == existingShortcut,
               "Keep other models, defaults, preferences, and inherited and local combinations")

    let review = AppleIntelligenceDraftReview(model: model, current: current, incoming: imported.settings)
    try expect(review.rows.count == 15 && review.matches(current), "Review the changed ring position and fourteen new combinations")
    var concurrent = current
    concurrent.set(BindingAction(kind: .none), for: .jog(1), model: .express, profileID: profile.id)
    try expect(review.matches(concurrent), "Changes to another model can be merged without losing them")
    concurrent.set(BindingAction(kind: .none), for: .button(14), model: model, profileID: profile.id)
    try expect(!review.matches(concurrent), "A changed destination invalidates a previously reviewed draft")
}

func testAppleIntelligenceDraftNewProfile() throws {
    let model = ShuttleModel.express
    let bundleID = "com.example.editor"
    let original = AppProfile(id: bundleID, name: "Example", devices: [model.rawValue: .editingDefaults], isAutomaticDefault: true)
    let inherited = ShuttleCombination(buttons: [1], wheel: .jog(-1))
    let fallback = BindingAction(kind: .shortcut, shortcut: .arrow(-1), note: "Inherited Action")
    var defaults = DeviceBindings.editingDefaults
    defaults[.button(1)] = fallback
    defaults.combinations = [inherited: fallback]
    let current = MappingSettings(defaults: [model.rawValue: defaults, ShuttleModel.proV2.rawValue: .editingDefaults], profiles: [original])
    let plan = AppleIntelligenceDraftPlan(edits: [
        .init(trigger: "button-3", action: "shortcut", value: "Command+Left", note: "  Previous location "),
        .init(trigger: "1+5|jog-right", action: "typeText", value: "  Example  ", note: "Insert example"),
    ])
    let imported = try AppleIntelligenceDraft.makeImport(
        plan: plan, model: model, target: .newProfile(name: original.name, bundleID: bundleID, startingPoint: .blank), current: current
    )
    guard let added = imported.settings.profiles.first, let bindings = added.devices[model.rawValue] else {
        try fail("Expected a new profile for the selected model")
    }
    let merged = SettingsMerge(current: current, incoming: imported.settings).settings
    let review = AppleIntelligenceDraftReview(model: model, current: current, incoming: imported.settings, startingPoint: .blank)
    try expect(added.id != original.id && added.bundleID == bundleID && added.name != original.name
               && merged.profiles[0] == original, "Draft a separate profile without altering the existing profile")
    try expect(imported.settings.defaults.isEmpty && added.devices.count == ShuttleModel.allCases.count
               && review.createsProfile && review.models == [model] && review.rows.count == 2,
               "Keep every model blank while reviewing only the selected model's proposed assignments")
    try expect(!bindings[.button(1)].isAssigned && !bindings[.jog(1)].isAssigned && !bindings[.shuttle(1)].isAssigned
               && bindings.inheritsCombinations == false && merged.combinationActions(for: model, profileID: added.id)[inherited] == nil
               && added.devices[ShuttleModel.proV2.rawValue] == ProfileStartingPoint.blank.bindings(for: .proV2, in: current),
               "Start a profile without default buttons, wheel actions, or inherited combinations on any model")
    try expect(bindings[.button(3)].shortcut?.keyCode == UInt16(kVK_LeftArrow)
               && bindings[.button(3)].shortcut?.modifiers == CGEventFlags.maskCommand.rawValue,
               "Use the native macOS shortcut representation")
    try expect(bindings.combinations?[ShuttleCombination(buttons: [1, 5], wheel: .jog(1))]?.text == "  Example  ",
               "Preserve the requested literal text")
    try expect(bindings[.button(3)].note == "Previous location" && Set(review.rows.compactMap(\.note)) == ["Previous location", "Insert example"],
               "Save and review action notes for individual controls and combinations")
    var updatedDefaults = current
    updatedDefaults.set(.init(kind: .shortcut, shortcut: .arrow(1)), for: .button(2), model: model, profileID: nil)
    updatedDefaults.set(.init(kind: .shortcut, shortcut: .arrow(1)), for: .button(6), model: .proV1, profileID: nil)
    try expect(review.matches(updatedDefaults), "Unrelated fallback mappings do not alter the new profile's blank baseline")
}

func testAppleIntelligenceDraftInheritsAllApplications() throws {
    let model = ShuttleModel.express
    let inherited = ShuttleCombination(buttons: [1], wheel: .jog(1))
    let sharedAction = BindingAction(kind: .shortcut, shortcut: .arrow(1), note: "Step forward")
    var fallback = DeviceBindings.editingDefaults
    fallback[.button(1)] = sharedAction
    fallback.combinations = [inherited: sharedAction]
    var other = DeviceBindings.editingDefaults
    other[.button(14)] = sharedAction
    let saved = MappingSettings(defaults: [model.rawValue: fallback, ShuttleModel.proV2.rawValue: other])
    let seed = ProfileStartingPoint.allApplications
    let first = try AppleIntelligenceDraft.makeImport(
        plan: .init(edits: [.init(trigger: "button-3", action: "typeText", value: "Draft")]),
        model: model, target: .newProfile(name: "Editor", bundleID: "com.example.editor", startingPoint: seed), current: saved
    )
    let pending = AppleIntelligenceDraftRevision(models: [model], current: saved, imported: first,
                                                 previous: nil, shortcutSources: [:], startingPoint: seed)
    guard let profileID = first.settings.profiles.first?.id else { try fail("Expected an app profile") }
    let working = SettingsMerge(current: saved, incoming: pending.imported.settings).settings
    let bindings = working.bindings(for: model, profileID: profileID)
    try expect(bindings[.button(1)] == sharedAction && bindings.combinations == nil &&
               working.combinationActions(for: model, profileID: profileID)[inherited] == sharedAction,
               "Copy standalone actions and inherit shared combinations")
    try expect(working.bindings(for: .proV2, profileID: profileID)[.button(14)] == sharedAction &&
               working.profile(withID: profileID)?.devices.count == ShuttleModel.allCases.count,
               "Seed all models even when only one is edited")
    try expect(pending.review.rows.map(\.id) == [.control(.button(3))],
               "Review edits against the selected starting point")

    let next = try AppleIntelligenceDraft.makeImport(
        plan: .init(edits: [.init(trigger: inherited.codingKey.stringValue, action: "none", note: "")]),
        model: model, target: .existing(profileID: profileID), current: working
    )
    let followUp = AppleIntelligenceDraftRevision(models: [model], current: saved, imported: next,
                                                  previous: pending, shortcutSources: [:])
    let merged = SettingsMerge(current: saved, incoming: followUp.imported.settings).settings
    try expect(followUp.review.startingPoint == seed && followUp.review.rows.count == 2 &&
               merged.bindings(for: model, profileID: profileID)[.button(3)].text == "Draft" &&
               merged.combinationActions(for: model, profileID: profileID)[inherited]?.isAssigned == false &&
               merged.combinationActions(for: model, profileID: nil)[inherited] == sharedAction,
               "Keep the starting point and earlier edits while a follow-up overrides an inherited combination")
    var concurrent = saved
    concurrent.set(.init(kind: .typeText, text: "New default"), for: .button(14), model: .proV2, profileID: nil)
    try expect(!followUp.review.matches(concurrent), "Changing a seed on an unedited model invalidates the review")
    concurrent = saved
    concurrent.setCombinationAction(nil, for: inherited, model: model, profileID: nil)
    try expect(!followUp.review.matches(concurrent), "Changing inherited combinations invalidates the review")
}

func testAppleIntelligenceDraftValidation() throws {
    let invalidPlans: [AppleIntelligenceDraftPlan] = [
        .init(edits: [.init(trigger: "button-14", action: "shortcut", value: "Space")]),
        .init(edits: [.init(trigger: "6|shuttle-all", action: "scroll", value: "horizontal")]),
        .init(edits: [.init(trigger: "shuttle-all", action: "scroll", value: "vertical"),
                      .init(trigger: "shuttle-2", action: "none")]),
        .init(edits: [.init(trigger: "button-2", action: "macro", value: "missing")]),
        .init(edits: [.init(trigger: "button-2", action: "shortcut", value: "Command+Unknown")]),
        .init(edits: [.init(trigger: "button-2", action: "openWebsite", value: "file:///tmp/test")]),
        .init(edits: [.init(trigger: "button-2", action: "none")]),
        .init(edits: [], clarification: "Which button should send Space?"),
    ]
    for plan in invalidPlans {
        let result = Result {
            try AppleIntelligenceDraft.makeImport(
                plan: plan, model: .express, target: .existing(profileID: nil), current: MappingSettings()
            )
        }
        if case .success = result { try fail("An invalid, incomplete, overlapping, or empty draft must be rejected") }
    }

    let question = "Which shortcut should Button 2 send?"
    let unfinished = AppleIntelligenceDraftPlan(
        edits: [.init(trigger: "button-2", action: "shortcut", value: "Space")],
        clarification: " \n\(question)\n "
    )
    try expect(unfinished.clarificationQuestion == question, "Use the trimmed clarification as an assistant turn")
    do {
        _ = try AppleIntelligenceDraft.makeImport(
            plan: unfinished, model: .express, target: .existing(profileID: nil), current: MappingSettings()
        )
        try fail("A clarification must prevent provisional edits from entering the review")
    } catch AppleIntelligenceDraft.DraftError.clarification(let message) {
        try expect(message == question, "Keep the same question if the incomplete plan is validated directly")
    }
}

func testAppleIntelligenceDraftRevision() throws {
    let model = ShuttleModel.proV2
    let original = AppProfile(id: "com.example.editor", name: "Editor", devices: [model.rawValue: .editingDefaults])
    let saved = MappingSettings(profiles: [original])
    let placed = try AppleIntelligenceDraft.makeImport(
        plan: .init(edits: [.init(trigger: "button-3", action: "shortcut", value: "Space", repeats: true)]),
        model: model, target: .newProfile(name: "Editor Draft", bundleID: original.bundleID, startingPoint: .blank), current: saved
    )
    guard let first = placed.settings.profiles.first else { try fail("Expected a staged profile") }
    let preview = SettingsMerge(current: saved, incoming: placed.settings).settings
    let initial = preview.bindings(for: model, profileID: first.id)
    let revision = try AppleIntelligenceDraft.makeImport(
        plan: .init(edits: [.init(trigger: "button-4", action: "move", value: "button-3")]),
        model: model, target: .existing(profileID: first.id), current: preview
    )
    let revised = SettingsMerge(current: saved, incoming: revision.settings).settings
    let bindings = revised.bindings(for: model, profileID: first.id)
    let pending = AppleIntelligenceDraftRevision(models: [model], current: saved, imported: placed, previous: nil,
                                                 shortcutSources: [:], startingPoint: .blank)
    let followUp = AppleIntelligenceDraftRevision(models: [model], current: saved, imported: revision, previous: pending, shortcutSources: [:])
    let review = followUp.review
    try expect(revised.profiles.count == 2 && revised.profiles.first == original
               && revised.profiles.last?.id == first.id && revised.profiles.last?.bundleID == original.bundleID,
               "Revise the same draft without duplicating or replacing the saved profile")
    try expect(bindings[.button(3)].kind == .none && bindings[.button(4)] == initial[.button(3)]
               && bindings[.button(4)].repeatsWhileHeld,
               "Move the staged shortcut and its timing into the new control")
    try expect(review.rows.map(\.id) == [.control(.button(4))],
               "Review the final draft against the saved mappings")
    try expect(followUp.imported.settings.profiles.first?.devices[ShuttleModel.express.rawValue] == ProfileStartingPoint.blank.bindings(for: .express, in: saved),
               "Keep other models blank when a draft is revised")
}

func testAppleIntelligenceDraftTransfer() throws {
    let model = ShuttleModel.express
    let inherited = ShuttleCombination(buttons: [1], wheel: .jog(1))
    let first = BindingAction(kind: .shortcut, shortcut: .arrow(1), note: "Inherited label")
    let second = BindingAction(kind: .shortcut, shortcut: .arrow(-1), note: "Local label")
    var fallback = DeviceBindings.editingDefaults
    fallback.combinations = [inherited: first]
    var local = DeviceBindings.editingDefaults
    local[.button(2)] = second
    let profile = AppProfile(id: "com.example.editor", name: "Editor", devices: [model.rawValue: local])
    let saved = MappingSettings(defaults: [model.rawValue: fallback], profiles: [profile])
    let draft = try AppleIntelligenceDraft.makeImport(
        plan: .init(edits: [.init(trigger: "button-2", action: "swap", value: inherited.codingKey.stringValue)]),
        model: model, target: .existing(profileID: profile.id), current: saved
    )
    let merged = SettingsMerge(current: saved, incoming: draft.settings).settings
    try expect(merged.bindings(for: model, profileID: profile.id)[.button(2)] == first
               && merged.combinationActions(for: model, profileID: profile.id)[inherited] == second
               && merged.combinationActions(for: model, profileID: nil)[inherited] == first,
               "Swapping an inherited combination preserves full bindings and leaves the shared default in place")
}

func testAppleIntelligenceDraftCompoundTransfer() throws {
    let model = ShuttleModel.proV2
    let button = ShuttleControl.button(14)
    let jog = ShuttleControl.jog(-1)
    let selection = BindingAction(kind: .shortcut, shortcut: AppleIntelligenceDraft.shortcut(for: "Shift+Tab"),
                                  note: "Previous Value")
    let error = BindingAction(kind: .shortcut, shortcut: AppleIntelligenceDraft.shortcut(for: "Command+-"),
                              note: "Previous Validation Error")
    var bindings = DeviceBindings()
    bindings[button] = selection
    bindings[jog] = error
    let saved = MappingSettings(defaults: [model.rawValue: bindings])
    let move = AppleIntelligenceDraftPlan.Edit(trigger: jog.key, action: "move", value: button.key)
    let swap = AppleIntelligenceDraftPlan.Edit(trigger: jog.key, action: "swap", value: button.key)
    let sameKey = AppleIntelligenceDraftPlan.Edit(trigger: button.key, action: "shortcut", value: "Command+-")
    let exchanged = AppleIntelligenceDraft.normalizeTransfers([sameKey, move], model: model, bindings: bindings, combinations: [:])
    try expect(exchanged == [swap], "Use one swap for a transfer that assigns the other side's original shortcut")
    let redundant = AppleIntelligenceDraft.normalizeTransfers([swap, move], model: model, bindings: bindings, combinations: [:])
    try expect(redundant == [swap], "Drop a redundant move between the same controls")
    let draft = try AppleIntelligenceDraft.makeImport(plan: .init(edits: exchanged), model: model,
                                                     target: .existing(profileID: nil), current: saved)
    let merged = SettingsMerge(current: saved, incoming: draft.settings).settings.bindings(for: model, profileID: nil)
    try expect(merged[button] == error && merged[jog] == selection, "Keep both shortcut notes with the exchanged actions")

    let newKey = AppleIntelligenceDraftPlan.Edit(trigger: button.key, action: "shortcut", value: "Command+=")
    let replaced = AppleIntelligenceDraft.normalizeTransfers([newKey, move], model: model, bindings: bindings, combinations: [:])
    let copy = AppleIntelligenceDraftPlan.Edit(trigger: jog.key, action: "copy", value: button.key)
    try expect(replaced == [newKey, copy], "Copy from the original snapshot when an edit replaces the source with a new shortcut")
}

func testAppleIntelligenceDraftReviewCorrections() throws {
    let jog = ShuttleControl.jog(-1)
    let expressButton = ShuttleControl.button(1)
    let proButton = ShuttleControl.button(14)
    let previousValue = BindingAction(kind: .shortcut, shortcut: AppleIntelligenceDraft.shortcut(for: "Shift+Tab"),
                                      note: "Previous Value")
    let previousError = BindingAction(kind: .shortcut, shortcut: AppleIntelligenceDraft.shortcut(for: "Command+-"),
                                      note: "Previous Validation Error")
    var expressBindings = DeviceBindings()
    expressBindings[jog] = previousError
    expressBindings[expressButton] = previousValue
    let saved = MappingSettings(defaults: [ShuttleModel.express.rawValue: expressBindings])
    let redundant = AppleIntelligenceDraftPlan.Edit(trigger: jog.key, action: "move", value: expressButton.key, model: .express)
    let swap = AppleIntelligenceDraftPlan.Edit(trigger: expressButton.key, action: "swap", value: jog.key, model: .express)
    let proMove = AppleIntelligenceDraftPlan.Edit(trigger: proButton.key, action: "move", value: jog.key, model: .proV2)
    let repair = AppleIntelligenceDraft.repairExchanges([swap, redundant, proMove])
    var proSwap = proMove
    proSwap.action = "swap"
    try expect(repair == [swap, proSwap], "Keep independent exchanges and drop a conflicting move on the same device")
    try AppleIntelligenceDraft.validateCandidate([swap], model: .express, bindings: expressBindings,
                                                 combinations: [:], current: saved)
    do {
        try AppleIntelligenceDraft.validateCandidate([swap, redundant], model: .express, bindings: expressBindings,
                                                     combinations: [:], current: saved)
        try fail("Reject a candidate that assigns the same trigger twice")
    } catch AppleIntelligenceDraft.DraftError.duplicateTrigger { }
    let plan = AppleIntelligenceDraftPlan(edits: [
        .init(trigger: expressButton.key, action: "shortcut", value: "Escape", model: .express),
        .init(trigger: proButton.key, action: "shortcut", value: "Escape", model: .proV2),
    ])
    let labeled = AppleIntelligenceDraft.restoreLabel("Dismiss", in: plan)
    try expect(labeled.edits.map(\.note) == ["Dismiss", "Dismiss"], "Restore the explicit label on its equivalent placements")
    var differentActions = plan
    differentActions.edits[1].value = "Return"
    try expect(AppleIntelligenceDraft.restoreLabel("Dismiss", in: differentActions) == differentActions,
               "Keep a label correction scoped to one logical binding")
}

func testAppleIntelligenceDraftMultipleModels() throws {
    let bundleID = "com.example.editor"
    let source = AppShortcutSource(kind: .liveMenu, title: "Editor Menu", url: nil)
    let advance = AppShortcutMatch(command: "Advance", menuPath: ["Timeline"], shortcut: .arrow(1), source: source)
    let retreat = AppShortcutMatch(command: "Retreat", menuPath: ["Timeline"], shortcut: .arrow(-1), source: source)
    let saved = MappingSettings()
    let models: [ShuttleModel] = [.express, .proV2]
    let draft = try AppleIntelligenceDraft.makeAttributedImport(
        plan: .init(edits: [
            .init(trigger: "button-1", action: "shortcut", matchedShortcut: advance, model: .express),
            .init(trigger: "button-1", action: "shortcut", matchedShortcut: retreat, model: .proV2),
        ]), models: models, target: .newProfile(name: "Editor", bundleID: bundleID, startingPoint: .blank), current: saved, sources: [:]
    )
    let revision = AppleIntelligenceDraftRevision(models: models, current: saved, imported: draft.imported,
                                                  previous: nil, shortcutSources: draft.sources, startingPoint: .blank)
    guard let profile = revision.imported.settings.profiles.first else { try fail("Expected a new profile") }
    try expect(revision.imported.settings.profiles.count == 1 && profile.bundleID == bundleID &&
               Set(profile.devices.keys) == Set(ShuttleModel.allCases.map(\.rawValue)) &&
               profile.devices[ShuttleModel.proV1.rawValue] == ProfileStartingPoint.blank.bindings(for: .proV1, in: saved),
               "Use one profile identity and keep the model outside the draft blank")
    try expect(profile.devices["express"]?[.button(1)].shortcut == advance.shortcut &&
               profile.devices["proV2"]?[.button(1)].shortcut == retreat.shortcut,
               "Keep mappings for the same control number distinct across devices")
    try expect(revision.review.rows(for: .express).first?.shortcutSource == advance &&
               revision.review.rows(for: .proV2).first?.shortcutSource == retreat,
               "Keep each shortcut's attribution with its device")

    let invalidEdits: [AppleIntelligenceDraftPlan.Edit] = [
        .init(trigger: "button-2", action: "typeText", value: "Missing device"),
        .init(trigger: "button-2", action: "typeText", value: "Unselected device", model: .proV1),
        .init(trigger: "button-14", action: "typeText", value: "Invalid Xpress control", model: .express),
    ]
    for invalid in invalidEdits {
        let result = Result {
            try AppleIntelligenceDraft.makeAttributedImport(
                plan: .init(edits: [.init(trigger: "button-14", action: "typeText", value: "Valid", model: .proV2), invalid]),
                models: models, target: .existing(profileID: nil), current: saved, sources: [:]
            )
        }
        if case .success = result { try fail("An invalid device edit must reject the whole change") }
    }
}

func testAppleIntelligenceDraftRevisesMultipleModels() throws {
    let models: [ShuttleModel] = [.express, .proV2]
    let saved = MappingSettings()
    let target = AppleIntelligenceDraftTarget.existing(profileID: nil)
    func stage(_ edit: AppleIntelligenceDraftPlan.Edit, after previous: AppleIntelligenceDraftRevision?) throws -> AppleIntelligenceDraftRevision {
        let working = previous.map { SettingsMerge(current: saved, incoming: $0.imported.settings).settings } ?? saved
        let result = try AppleIntelligenceDraft.makeAttributedImport(
            plan: .init(edits: [edit]), models: models, target: target, current: working,
            sources: previous?.shortcutSources ?? [:]
        )
        return AppleIntelligenceDraftRevision(models: models, current: saved, imported: result.imported,
                                              previous: previous, shortcutSources: result.sources)
    }

    let first = try stage(.init(trigger: "button-1", action: "typeText", value: "Xpress", model: .express), after: nil)
    let second = try stage(.init(trigger: "button-14", action: "typeText", value: "Pro", model: .proV2), after: first)
    try expect(second.review.models == models && second.review.rows.count == 2,
               "A follow-up edit preserves the pending changes for the other device")

    let restored = try stage(.init(trigger: "button-1", action: "none", model: .express, note: ""), after: second)
    try expect(restored.review.models == [.proV2] && Set(restored.imported.settings.defaults.keys) == ["proV2"],
               "Restoring one device removes that model from the pending patch")
    var concurrent = saved
    concurrent.set(.init(kind: .typeText, text: "Outside the draft"), for: .button(1), model: .express, profileID: nil)
    try expect(restored.review.matches(concurrent), "Changes on the restored device do not invalidate the review")
    let merged = SettingsMerge(current: concurrent, incoming: restored.imported.settings).settings
    try expect(merged.bindings(for: .express, profileID: nil)[.button(1)].text == "Outside the draft" &&
               merged.bindings(for: .proV2, profileID: nil)[.button(14)].text == "Pro",
               "Applying the remaining change preserves concurrent mappings on the restored device")
    concurrent.set(.init(kind: .typeText, text: "Change the target"), for: .button(14), model: .proV2, profileID: nil)
    try expect(!restored.review.matches(concurrent), "A changed device still in the review invalidates its pending map")
}
