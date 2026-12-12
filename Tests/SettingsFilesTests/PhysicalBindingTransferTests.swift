import Foundation

func testTypedPhysicalBindingTransfers() throws {
    let model = ShuttleModel.express
    let profileID = "com.example.editor"
    var settings = MappingSettings(profiles: [AppProfile(id: profileID, name: "Editor", devices: [:])])
    let left = BindingAction(kind: .shortcut, shortcut: .arrow(-1), note: "Mark In", repeatIntervalMilliseconds: 245)
    let right = BindingAction(kind: .shortcut, shortcut: .arrow(1), note: "Mark Out", legacyRepeatCount: -1)
    settings.set(left, for: .button(1), model: model, profileID: nil)
    settings.set(right, for: .button(5), model: model, profileID: nil)
    let swap = ShuttlePhysicalBindingTransfer(kind: .swap, model: model, profileID: profileID,
                                             source: .button(1), destination: .button(5))
    let review = try PreparedPresetEdit(.init(operations: []), current: settings, physicalTransfers: [swap])

    let swapped = review.settings.bindings(for: model, profileID: profileID)
    try expect(swapped[.button(1)] == right && swapped[.button(5)] == left, "Preserve exact actions, notes and repetition")
    try expect(review.settings.defaults == settings.defaults, "Apply an inherited transfer to the selected profile")
    try expect(review.review.rows.filter { $0.model == model }.count == 3,
               "Review the creation of a local device map and both bindings")
    let undone = try review.changes.applying(to: review.settings, undo: true)
    try expect(undone == settings, "Undo restores the inherited device map")

    var concurrent = settings
    concurrent.set(.init(kind: .typeText, text: "Changed while reviewing"), for: .button(1), model: model, profileID: nil)
    do {
        _ = try review.revalidated(in: concurrent)
        try fail("Changing a source invalidates its reviewed transfer")
    } catch PresetEditTransactionError.changedMappings { }

    let match = AppShortcutMatch(command: "Add Marker", menuPath: nil, shortcut: .arrow(1),
                                 source: .init(kind: .liveMenu, title: "App menu", url: nil))
    let useVerifiedShortcut = ["button-1", "button-2", "button-3"].map { trigger in
        PresetEditOperation(kind: .binding, model: model, trigger: trigger, action: "shortcut",
                            note: trigger == "button-3" ? "Requested note" : nil, matchedShortcut: match)
    }
    let grounded = try PreparedPresetEdit(.init(operations: useVerifiedShortcut), current: settings,
                                          verifiedShortcuts: true, usesRequestedNotesOnly: true)
    let verifiedBindings = grounded.settings.bindings(for: model, profileID: nil)
    try expect(verifiedBindings[.button(1)].note == left.note && verifiedBindings[.button(2)].note == nil
               && verifiedBindings[.button(3)].note == "Requested note",
               "Grounded proposals preserve existing notes and add only requested notes")
    try expect(grounded.review.rows.contains { $0.shortcutSource == match }, "Keep verified shortcut provenance in the review")

    let incompatible = ShuttlePhysicalBindingTransfer(kind: .copy, model: model, profileID: profileID,
                                                     source: .button(1), destination: .jog(1))
    do {
        _ = try PreparedPresetEdit(.init(operations: []), current: settings, physicalTransfers: [incompatible])
        try fail("Moving a repeating shortcut to a jog direction loses repetition")
    } catch AppleIntelligenceDraft.DraftError.incompatibleTransfer { }

    let conflicting = PresetEditOperation(kind: .binding, profileID: profileID, model: model, trigger: "button-5", action: "none")
    do {
        _ = try PreparedPresetEdit(.init(operations: [conflicting]), current: settings, physicalTransfers: [swap])
        try fail("An assignment and a transfer cannot both write the same control")
    } catch AppleIntelligenceDraft.DraftError.duplicateTrigger { }

    var original = settings
    original.set(.init(kind: .typeText, text: "Pre-turn"), for: .button(2), model: model, profileID: nil)
    let firstCopy = ShuttlePhysicalBindingTransfer(kind: .copy, model: model, profileID: nil,
                                                  source: .button(1), destination: .button(2))
    let secondCopy = ShuttlePhysicalBindingTransfer(kind: .copy, model: model, profileID: nil,
                                                   source: .button(2), destination: .button(3))
    let copied = try PreparedPresetEdit(.init(operations: []), current: original, physicalTransfers: [firstCopy, secondCopy])
    let copiedBindings = copied.settings.bindings(for: model, profileID: nil)
    try expect(copiedBindings[.button(2)] == left && copiedBindings[.button(3)].text == "Pre-turn",
               "Read each transfer from the same pre-turn snapshot")

    var copySource = settings
    copySource.set(left, for: .button(1), model: model, profileID: profileID)
    let newID = UUID()
    let creation = PresetEditOperation(kind: .duplicateProfile, profileID: profileID, name: "Editor Copy", newProfileID: newID)
    let copyInNewProfile = ShuttlePhysicalBindingTransfer(kind: .copy, model: model, profileID: newID.uuidString,
                                                         source: .button(1), destination: .button(4))
    let duplication = try PreparedPresetEdit(.init(operations: [creation]), current: copySource,
                                             physicalTransfers: [copyInNewProfile])
    try expect(duplication.settings.bindings(for: model, profileID: newID.uuidString)[.button(4)] == left,
               "Read transfer operands from the freshly duplicated profile")
    try expect(duplication.settings.profile(withID: profileID) == copySource.profile(withID: profileID),
               "The new profile's transfer leaves its source profile unchanged")
    copySource.set(right, for: .button(1), model: model, profileID: profileID)
    do {
        _ = try duplication.revalidated(in: copySource)
        try fail("Changing a copied source makes the tailored transfer stale")
    } catch PresetEditTransactionError.changedMappings { }

    var saved = settings
    saved.defaults[model.rawValue]?.setStoredAction(nil, forKey: ShuttleControl.jog(1).key)
    let target = AppleIntelligenceDraftTarget.existing(profileID: profileID)
    let initial = try AppleIntelligenceDraft.makeAttributedImport(
        plan: .init(edits: [.init(trigger: "jog-right", action: "shortcut", value: "F6", note: "Insert marker")]),
        models: [model], target: target, current: saved, sources: [:]
    )
    let previous = AppleIntelligenceDraftRevision(models: [model], current: saved, imported: initial.imported,
                                                  previous: nil, shortcutSources: initial.sources)
    let working = SettingsMerge(current: saved, incoming: initial.imported.settings).settings
    let redirect = ShuttlePhysicalBindingTransfer(kind: .move, model: model, profileID: profileID,
                                                  source: .jog(1), destination: .jog(-1), restoresSource: true)
    try AppleIntelligenceDraft.validatePhysicalTransfers([redirect], target: target, current: working, restoringFrom: saved)
    let revision = try AppleIntelligenceDraft.makeAttributedImport(
        plan: .init(edits: [], physicalTransfers: [redirect]), models: [model], target: target,
        current: working, sources: initial.sources, restoringFrom: saved
    )
    let revised = AppleIntelligenceDraftRevision(models: [model], current: saved, imported: revision.imported,
                                                 previous: previous, shortcutSources: revision.sources)
    let effective = SettingsMerge(current: saved, incoming: revised.imported.settings).settings
    let bindings = effective.bindings(for: model, profileID: profileID)
    try expect(bindings.storedActions[ShuttleControl.jog(1).key] == nil, "Restore an absent original raw slot")
    try expect(bindings[.jog(-1)] == working.bindings(for: model, profileID: profileID)[.jog(1)],
               "Transfer the staged F6 action and note without reconstructing them")
    try expect(revised.review.rows.map(\.id) == [.control(.jog(-1))], "Review only the net destination change")
}
