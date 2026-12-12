import Foundation

func testPresetEditRenameBatch() throws {
    let names = ["Mozilla Firefox", "Mozilla Thunderbird", "Microsoft Word", "Microsoft Excel",
                 "Microsoft PowerPoint", "Microsoft Outlook", "Microsoft OneNote", "Microsoft Teams"]
    let ids = ["org.mozilla.firefox", "org.mozilla.thunderbird", "com.microsoft.Word", "com.microsoft.Excel",
               "com.microsoft.Powerpoint", "com.microsoft.Outlook", "com.microsoft.onenote.mac", "com.microsoft.teams2"]
    let profiles = zip(ids, names).map { id, name in
        AppProfile(id: id, name: name, devices: [ShuttleModel.express.rawValue: .editingDefaults],
                   isAutomaticDefault: true)
    }
    let current = MappingSettings(profiles: profiles)
    let operations = zip(ids, names).map { id, name in
        PresetEditOperation(kind: .renameProfile, profileID: id, name: String(name.split(separator: " ", maxSplits: 1)[1]))
    }
    let draft = try PreparedPresetEdit(.init(operations: operations), current: current)
    try expect(draft.review.rows.map(\.profileID) == ids.map(Optional.some), "Review all eight stable preset IDs")
    try expect(draft.review.rows.map(\.before) == names, "Review every existing name in the batch")
    var expected = current
    for (index, operation) in operations.enumerated() {
        expected.profiles[index].name = operation.name!
    }
    try expect(draft.settings == expected, "Only the eight profile names change")

    var journal = PresetEditJournal()
    let receipt = PresetEditReceipt(id: draft.review.id, changedRows: 8, driverRefreshPending: true)
    journal.record(.init(receipt: receipt, changes: draft.changes, applied: true))
    let stored = try JSONEncoder().encode(PresetEditStorage(settings: draft.settings, journal: journal))
    let legacy = try JSONDecoder().decode(MappingSettings.self, from: stored)
    try expect(legacy == expected, "Existing mapping readers can read transaction settings")
    let reopened = try JSONDecoder().decode(PresetEditStorage.self, from: stored)
    try expect(reopened.journal.entries.first?.receipt == receipt, "The transaction receipt survives reopening")

    var intervening = reopened.settings
    intervening.set(.init(kind: .typeText, text: "Keep"), for: .button(1), model: .express, profileID: ids[0])
    let undone = try reopened.journal.entries[0].changes.applying(to: intervening, undo: true)
    try expect(undone.profiles.map(\.name) == names, "The inverse restores all eight names in one operation")
    try expect(undone.bindings(for: .express, profileID: ids[0])[.button(1)].text == "Keep",
               "Undo preserves a later change to an unrelated binding")
    let redone = try reopened.journal.entries[0].changes.applying(to: undone, undo: false)
    try expect(redone == intervening, "The same batch can be redone without changing other values")
}

func testPresetEditThreeDeviceExchange() throws {
    let id = "com.example.editor"
    let pairs: [(ShuttleModel, Int, Int)] = [(.express, 1, 5), (.proV1, 5, 9), (.proV2, 14, 15)]
    let prior = BindingAction(kind: .shortcut, shortcut: .arrow(-1), note: "Previous value")
    let next = BindingAction(kind: .shortcut, shortcut: .arrow(1), note: "Next value")
    var profile = AppProfile(id: id, name: "Editor", devices: [:])
    var operations: [PresetEditOperation] = []
    for (model, left, right) in pairs {
        var bindings = DeviceBindings.editingDefaults
        bindings[.button(left)] = prior
        bindings[.button(right)] = next
        profile.devices[model.rawValue] = bindings
        operations.append(.init(kind: .binding, profileID: id, model: model, trigger: "button-\(left)",
                                action: "swap", value: "button-\(right)"))
    }
    let current = MappingSettings(profiles: [profile])
    let draft = try PreparedPresetEdit(.init(operations: operations), current: current)
    try expect(draft.review.rows.count == 6, "Both exchanged controls appear in the review for each Shuttle model")
    for (model, left, right) in pairs {
        let after = draft.settings.bindings(for: model, profileID: id)
        try expect(after[.button(left)] == next && after[.button(right)] == prior, "Exchange the full bindings and their notes")
    }

    var concurrent = current
    let unrelated = BindingAction(kind: .typeText, text: "Preserved")
    concurrent.set(unrelated, for: .button(2), model: .express, profileID: id)
    let refreshed = try draft.revalidated(in: concurrent)
    try expect(refreshed.settings.bindings(for: .express, profileID: id)[.button(2)] == unrelated,
               "Commit a review without overwriting a later edit to another control on the same model")
    let reverted = try refreshed.changes.applying(to: refreshed.settings, undo: true)
    try expect(reverted == concurrent, "One inverse restores the three original device maps")

    concurrent.set(unrelated, for: .button(5), model: .express, profileID: id)
    do {
        _ = try draft.revalidated(in: concurrent)
        try fail("Changing a selected control invalidates the staged exchange")
    } catch PresetEditTransactionError.changedMappings { }
    var undoConflict = refreshed.settings
    undoConflict.set(unrelated, for: .button(5), model: .express, profileID: id)
    do {
        _ = try refreshed.changes.applying(to: undoConflict, undo: true)
        try fail("Undo must not overwrite a later edit to a selected control")
    } catch PresetEditTransactionError.changedMappings { }
}

func testPresetEditValidationAndInheritance() throws {
    let id = "com.example.editor"
    let combo = ShuttleCombination(buttons: [1], wheel: .jog(1))
    let original = BindingAction(kind: .shortcut, shortcut: .arrow(1), note: "Original")
    var globals = DeviceBindings.editingDefaults
    globals.combinations = [combo: original]
    let current = MappingSettings(defaults: ["express": globals],
                                  profiles: [AppProfile(id: id, name: "Editor", devices: [:])])
    let comboKey = combo.codingKey.stringValue
    let edit = PresetEditOperation(kind: .binding, profileID: id, model: .express, trigger: comboKey, action: "none")
    let draft = try PreparedPresetEdit(.init(operations: [edit]), current: current)
    try expect(draft.settings.combinationActions(for: .express, profileID: id)[combo]?.kind == ActionKind.none,
               "Clearing an inherited combination masks the default")
    let undone = try draft.changes.applying(to: draft.settings, undo: true)
    try expect(undone == current, "Undo restores the absent local map and inherited combination")

    var changedFallback = current
    changedFallback.setCombinationAction(.init(kind: .typeText, text: "New source"), for: combo, model: .express, profileID: nil)
    do {
        _ = try draft.revalidated(in: changedFallback)
        try fail("Changing an inherited action after preview invalidates the proposed edit")
    } catch PresetEditTransactionError.changedMappings { }

    let invalid = PresetEditOperation(kind: .binding, profileID: id, model: .express, trigger: "button-14", action: "none")
    do {
        _ = try PreparedPresetEdit(.init(operations: [edit, invalid]), current: current)
        try fail("A batch with any invalid control cannot be prepared")
    } catch AppleIntelligenceDraft.DraftError.invalidTrigger { }

    let suppliedSource = AppShortcutMatch(command: "Unverified", menuPath: nil, shortcut: .arrow(1),
                                           source: .init(kind: .liveMenu, title: "Fake menu", url: nil))
    let unverified = PresetEditOperation(kind: .binding, profileID: id, model: .express, trigger: "button-1",
                                       action: "shortcut", matchedShortcut: suppliedSource)
    do {
        _ = try PreparedPresetEdit(.init(operations: [unverified]), current: current)
        try fail("An external proposal cannot claim app-verified shortcut provenance")
    } catch PresetEditTransactionError.malformedOperation { }

    let beforeJournal = try JSONEncoder().encode(current)
    let decoded = try JSONDecoder().decode(PresetEditStorage.self, from: beforeJournal)
    try expect(decoded.settings == current && decoded.journal.entries.isEmpty,
               "Mappings saved before the transaction feature open with an empty journal")

    let keepProfileJog = PresetEditOperation(kind: .binding, profileID: id, model: .express, trigger: "jog-left",
                                           action: "scroll", value: "up", repeats: false)
    let changeDefaultJog = PresetEditOperation(kind: .binding, model: .express, trigger: "jog-left",
                                             action: "scroll", value: "down", repeats: false)
    let defaultsAndProfile = try PreparedPresetEdit(.init(operations: [keepProfileJog, changeDefaultJog]), current: current)
    try expect(defaultsAndProfile.settings.bindings(for: .express, profileID: nil)[.jog(-1)].scrollDirection == .down
               && defaultsAndProfile.settings.bindings(for: .express, profileID: id)[.jog(-1)].scrollDirection == .up,
               "A profile can explicitly keep its action when the same batch changes the inherited default")
    try expect(defaultsAndProfile.review.rows.contains { $0.profileID == id },
               "The review discloses creating the profile's local mapping")
    let undoneTogether = try defaultsAndProfile.changes.applying(to: defaultsAndProfile.settings, undo: true)
    try expect(undoneTogether == current,
               "Undo rolls back both the default and the profile override")
}

func testPresetEditCopyAndCustomize() throws {
    let sourceID = "net.kovidgoyal.calibre"
    let copyID = UUID()
    let combo = ShuttleCombination(buttons: [2], wheel: .jog(1))
    let inherited = BindingAction(kind: .shortcut, shortcut: .arrow(1), note: "Browse library")
    let assignedMacro = BindingAction(kind: .macro, note: "Library tools", macroID: "macro.library")
    let macro = VendorMacro(id: "macro.library", name: "Library", groups: [[.init(action: inherited)]])
    var global = DeviceBindings.editingDefaults
    global.combinations = [combo: inherited]
    var express = DeviceBindings.editingDefaults
    express[.button(1)] = assignedMacro
    let source = AppProfile(id: sourceID, name: "calibre", devices: ["express": express, "proV2": .editingDefaults],
                            isAutomaticDefault: true)
    let other = AppProfile(id: "com.example.reader", name: "Reader", devices: [:])
    let current = MappingSettings(defaults: ["express": global], profiles: [source, other], macros: [macro])
    let operation = PresetEditOperation(kind: .duplicateProfile, profileID: sourceID, name: "Calibre Library Browsing",
                                        newProfileID: copyID)
    let binding = PresetEditOperation(kind: .binding, profileID: copyID.uuidString, model: .express,
                                      trigger: "jog-left", action: "shortcut", value: "Left Arrow", note: "Previous book")
    // A binding can refer to the distinct copy identified in the same staged proposal.
    let proposal = PresetEditProposal(operations: [binding, operation])
    let draft = try PreparedPresetEdit(proposal, current: current)
    try expect(draft.review.rows.map(\.profileID) == [copyID.uuidString, copyID.uuidString],
               "The review shows a creation and the binding change on the same new preset")
    try expect(draft.review.rows[0].after == "Calibre Library Browsing" && draft.review.rows[0].before == "calibre",
               "The creation review shows the proposed name and the source preset")
    guard let copy = draft.settings.profile(withID: copyID.uuidString) else { try fail("Missing copy") }
    try expect(draft.settings.profiles == [source, other, copy], "Only the new preset is appended")
    try expect(copy.targetBundleID == sourceID && copy.isAutomaticDefault != true,
               "Keep the copy tied to the same app without selecting it automatically")
    try expect(draft.settings.automaticProfile(for: sourceID, model: .express) == source,
               "Keep the original automatic preset on its supported models")
    try expect(copy.devices["proV2"] == source.devices["proV2"] && copy.devices["proV1"] == nil,
               "Keep all source device maps and fallback behavior")
    let customized = draft.settings.bindings(for: .express, profileID: copy.id)
    try expect(customized[.button(1)] == assignedMacro && customized[.jog(-1)].note == "Previous book",
               "Keep existing bindings and apply tailored changes to the copy")
    try expect(draft.settings.combinationActions(for: .express, profileID: copy.id)[combo] == inherited
               && draft.settings.macros == [macro], "Keep inherited combinations and macro dependencies")

    var unrelated = current
    unrelated.profiles[1].name = "Reader Updated"
    let refreshed = try draft.revalidated(in: unrelated)
    let undone = try refreshed.changes.applying(to: refreshed.settings, undo: true)
    try expect(undone == unrelated, "Undo removes the copy and preserves an unrelated edit")
    let redone = try refreshed.changes.applying(to: undone, undo: false)
    try expect(redone == refreshed.settings, "Redo restores the same copy and its customized bindings")

    var changedSource = current
    changedSource.set(.init(kind: .typeText, text: "Changed"), for: .button(5), model: .express, profileID: sourceID)
    do {
        _ = try draft.revalidated(in: changedSource)
        try fail("A change to the source invalidates the staged copy")
    } catch PresetEditTransactionError.changedMappings { }
    var changedInheritance = current
    changedInheritance.setCombinationAction(.init(kind: .typeText, text: "Changed"), for: combo, model: .express, profileID: nil)
    do {
        _ = try draft.revalidated(in: changedInheritance)
        try fail("A change to the effective inherited mappings invalidates the staged copy")
    } catch PresetEditTransactionError.changedMappings { }

    var changedCopy = draft.settings
    changedCopy.set(.init(kind: .typeText, text: "Later change"), for: .button(5), model: .express, profileID: copy.id)
    do {
        _ = try draft.changes.applying(to: changedCopy, undo: true)
        try fail("Undo must not remove a copy with later changes")
    } catch PresetEditTransactionError.changedMappings { }
    var referencedCopy = draft.settings
    referencedCopy.set(.init(kind: .switchProfile, profileTarget: copy.id), for: .button(5), model: .express, profileID: other.id)
    do {
        _ = try draft.changes.applying(to: referencedCopy, undo: true)
        try fail("Undo must not leave a later binding targeting a removed profile")
    } catch PresetEditTransactionError.changedMappings { }

    let defaults = PresetEditTestDefaults()
    defaults.set(try JSONEncoder().encode(current), forKey: SharedDriverSettings.mappingsKey)
    let driver = SettingsDriver(defaults: defaults)
    let review = try driver.preparePresetEdit(proposal)
    let receipt = try driver.applyPresetEdit(review.id)
    try expect(receipt.changedRows == 2 && driver.settings == draft.settings, "Commit the copy and binding together")
    let restarted = SettingsDriver(defaults: defaults)
    try restarted.undoSettingsChange()
    try expect(restarted.settings == current, "One Undo removes the copy and all of its new bindings after reopening Settings")
    let replayed = try restarted.applyPresetEdit(review.id)
    try expect(replayed.id == receipt.id && restarted.settings == current, "A repeated approval does not recreate the undone copy")
}

func testPresetEditCopyPreservesAutomaticSelection() throws {
    let profile = AppProfile(id: "com.example.reader", name: "Reader", devices: ["express": .editingDefaults])
    let current = MappingSettings(profiles: [profile])
    let id = UUID()
    let operation = PresetEditOperation(kind: .duplicateProfile, profileID: profile.id, name: "Browsing", newProfileID: id)
    let unsupportedModel = PresetEditOperation(kind: .binding, profileID: id.uuidString, model: .proV2, trigger: "button-14",
                                               action: "shortcut", value: "Left Arrow")
    do {
        _ = try PreparedPresetEdit(.init(operations: [operation, unsupportedModel]), current: current)
        try fail("Making a copy cannot implicitly select it as the automatic profile for a new model")
    } catch PresetEditTransactionError.duplicateWouldBecomeAutomatic(_, .proV2) { }

    let matchingProfile = AppProfile(id: id.uuidString.lowercased(), name: "Other", devices: [:])
    do {
        _ = try PreparedPresetEdit(.init(operations: [operation]), current: .init(profiles: [profile, matchingProfile]))
        try fail("The copy requires a profile ID that is absent even with different casing")
    } catch PresetEditTransactionError.duplicateChange { }
}

private final class PresetEditTestDefaults: UserDefaults {
    var storage: [String: Data] = [:]
    var canSave = true

    override func data(forKey defaultName: String) -> Data? { storage[defaultName] }

    override func set(_ value: Any?, forKey defaultName: String) {
        storage[defaultName] = value as? Data
    }

    override func synchronize() -> Bool { canSave }
}

func testPresetEditDriverCommit() throws {
    let profile = AppProfile(id: "org.mozilla.firefox", name: "Mozilla Firefox", devices: [:])
    let original = MappingSettings(profiles: [profile])
    let defaults = PresetEditTestDefaults()
    let key = SharedDriverSettings.mappingsKey
    let originalData = try JSONEncoder().encode(original)
    defaults.set(originalData, forKey: key)
    let driver = SettingsDriver(defaults: defaults)
    let proposal = PresetEditProposal(operations: [.init(kind: .renameProfile, profileID: profile.id, name: "Firefox")])

    let cancelled = try driver.preparePresetEdit(proposal)
    driver.discardPresetEdit(cancelled.id)
    do {
        _ = try driver.applyPresetEdit(cancelled.id)
        try fail("Discarding an edit invalidates its revision ID")
    } catch PresetEditTransactionError.unavailableProposal { }

    let review = try driver.preparePresetEdit(proposal)
    defaults.canSave = false
    do {
        _ = try driver.applyPresetEdit(review.id)
        try fail("A failed storage acknowledgement must not commit a transaction")
    } catch PresetEditTransactionError.unableToSave { }
    try expect(driver.settings == original && driver.settingsUndoName == nil && defaults.data(forKey: key) == originalData,
               "A rejected save retains the previous in-memory settings, preference value and history")

    defaults.canSave = true
    let receipt = try driver.applyPresetEdit(review.id)
    try expect(receipt.driverRefreshPending && driver.settings.profiles.first?.name == "Firefox",
               "An offline driver does not prevent durable approval")
    let repeated = try driver.applyPresetEdit(review.id)
    try expect(repeated == receipt, "Repeating approval returns the same receipt")
    driver.setAction(.init(kind: .typeText, text: "Keep this later edit"), for: .button(1), model: .express,
                     profileID: profile.id)
    let restarted = SettingsDriver(defaults: defaults)
    try expect(restarted.settings.profiles.first?.name == "Firefox" && restarted.settingsUndoName != nil,
               "An ordinary settings save preserves the durable transaction")
    try restarted.undoSettingsChange()
    try expect(restarted.settings.profiles.first?.name == profile.name && restarted.settingsUndoName == nil,
               "One Undo reverses the approved rename after restarting Settings")
    try expect(restarted.settings.bindings(for: .express, profileID: profile.id)[.button(1)].text == "Keep this later edit",
               "Durable Undo preserves a later manual mapping")
    let replayAfterUndo = try restarted.applyPresetEdit(review.id)
    try expect(replayAfterUndo.id == receipt.id && restarted.settings.profiles.first?.name == profile.name,
               "A duplicate approval does not reapply an edit after it is undone")
}
