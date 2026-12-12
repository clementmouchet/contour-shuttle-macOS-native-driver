func testCoalescedTextHistory() throws {
    let history = SettingsHistory()
    var text = ""
    func recordText(_ value: String) {
        history.record("Edit Text", from: text, to: value, coalescingKey: "Text") { text = $0 }
        text = value
    }
    recordText("a")
    recordText("ab")
    history.finishCoalescing()
    recordText("abc")
    try history.undo()
    try expect(text == "ab", "Undo reverts only the current text editing session")
    try history.undo()
    try expect(text.isEmpty, "Undo coalesces consecutive typing")
    try history.redo()
    try expect(text == "ab", "Redo replays the full text editing session")
    recordText("alternate")
    try expect(history.redoName == nil, "A new edit invalidates the redo branch")
}

func testNoOpHistory() throws {
    let sliderHistory = SettingsHistory()
    var level = 0
    func setLevel(_ value: Int) {
        sliderHistory.record("Change Level", from: level, to: value, coalescingKey: "Level") { level = $0 }
        level = value
    }
    setLevel(1)
    setLevel(0)
    try expect(sliderHistory.undoName == nil, "A coalesced edit returning to its original value disappears from history")
    setLevel(2)
    try sliderHistory.undo()
    setLevel(0)
    try expect(sliderHistory.redoName == "Change Level", "Recording an identical value preserves the redo branch")
    try sliderHistory.redo()
    try expect(level == 2, "A no-op does not change the value available to redo")
}

func testHistoryCapacity() throws {
    let history = SettingsHistory()
    var editNumber = 0
    for number in 1...101 {
        history.record("Change Mapping", from: editNumber, to: number) { editNumber = $0 }
        editNumber = number
    }
    for number in (1...100).reversed() {
        try history.undo()
        try expect(editNumber == number, "Undo preserves order through the latest 100 changes")
    }
    try expect(history.undoName == nil, "The oldest change rotates out of memory")
    for number in 2...101 {
        try history.redo()
        try expect(editNumber == number, "Redo restores changes in order")
    }
    try expect(history.redoName == nil, "Redo drains the available changes")
}

func testRetryFailedHistoryOperations() throws {
    enum RegistrationError: Error { case shortcutUnavailable }
    let shortcutHistory = SettingsHistory()
    var canRegister = false
    var shortcut = 124
    shortcutHistory.record("Change Settings Shortcut", from: 123, to: shortcut) {
        guard canRegister else { throw RegistrationError.shortcutUnavailable }
        shortcut = $0
    }
    do {
        try shortcutHistory.undo()
        try fail("A failed shortcut registration should be reported")
    } catch RegistrationError.shortcutUnavailable {
        try expect(shortcut == 124 && shortcutHistory.undoName != nil && shortcutHistory.redoName == nil,
               "A failed undo leaves the change available to retry")
    }
    canRegister = true
    try shortcutHistory.undo()
    try expect(shortcut == 123, "Undo succeeds when registration is available again")
    canRegister = false
    do {
        try shortcutHistory.redo()
        try fail("A failed shortcut registration on redo should be reported")
    } catch RegistrationError.shortcutUnavailable {
        try expect(shortcut == 123 && shortcutHistory.redoName == "Change Settings Shortcut" && shortcutHistory.undoName == nil,
               "A failed redo leaves the change available to retry")
    }
    canRegister = true
    try shortcutHistory.redo()
    try expect(shortcut == 124 && shortcutHistory.undoName == "Change Settings Shortcut",
           "A successful redo moves the change back to the undo history")
}
