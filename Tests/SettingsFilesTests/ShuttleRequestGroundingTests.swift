import Carbon.HIToolbox
import Foundation

func testShuttleGroundsLiteralKeysAndWheels() throws {
    let fixtures: [(String, String, UInt16)] = [
        ("buton 3 cmand+s pls", "button-3", UInt16(kVK_ANSI_S)),
        ("Mets la touche espace sur le bouton 2, juste celui-là.", "button-2", UInt16(kVK_Space)),
        ("Mets Contrôle+Tab sur la molette vers la droite.", "jog-right", UInt16(kVK_Tab)),
        ("Bague G3, envoie Échap.", "shuttle--3", UInt16(kVK_Escape)),
        ("Bague Droite 2, envoie F8.", "shuttle-2", UInt16(kVK_F8)),
        ("Pon F10 al mover el jog a la dcha.; hacia el otro lado déjalo tal cual.", "jog-right", UInt16(kVK_F10)),
        ("Map Shuttle L3 to Escape.", "shuttle--3", UInt16(kVK_Escape)),
        ("Shuttle transition from -2 to 0, send F8.", "shuttle-transition:-2:0", UInt16(kVK_F8)),
        ("Hold Button 2 and turn the jog clockwise to send Space.", "2|jog-right", UInt16(kVK_Space)),
        ("Press Button 2 + Button 3 to send F6.", "2+3", UInt16(kVK_F6)),
        ("Hold Button 2 and map both jog directions to F6.", "2|jog-all", UInt16(kVK_F6)),
    ]
    for (request, trigger, keyCode) in fixtures {
        let grounding = ShuttleRequestGrounding(request: request, focus: "button-5", model: .express)
        let edits = grounding.explicitEdits() ?? []
        try expectEqual(edits.map(\.trigger), [trigger], request)
        let shortcut = edits.first?.value.flatMap(AppleIntelligenceDraft.shortcut)
        try expectEqual(shortcut?.keyCode, keyCode, request)
        try expect(!grounding.allowsLookup, "Literal key assignments skip app shortcut lookup")
    }

    let dual = ShuttleRequestGrounding(request: "Map Button 2 to Command+F and Button 3 to Command+T.",
                                      focus: nil, model: .express)
    try expectEqual(dual.explicitEdits()?.map(\.trigger), ["button-2", "button-3"],
                    "Modifier separators don't combine otherwise independent mappings")
}

func testFrenchStarterPrompts() throws {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Localizations/fr.lproj")
    guard let french = Bundle(url: url) else { try fail("Missing French resources") }
    func prompt(_ key: String) -> String {
        french.localizedString(forKey: key, value: "", table: nil)
    }
    func edits(_ key: String) -> [AppleIntelligenceDraftPlan.Edit] {
        ShuttleRequestGrounding(request: prompt(key), focus: "button-5", model: .express).explicitEdits() ?? []
    }

    let jog = edits("Counterclockwise jog should send Option+Left Arrow, and Clockwise jog should send Option+Right Arrow.")
    try expectEqual(jog.map(\.trigger), ["jog-left", "jog-right"], "Recognize both French jog directions")
    try expectEqual(jog.compactMap { $0.value.flatMap(AppleIntelligenceDraft.shortcut)?.keyCode },
                    [UInt16(kVK_LeftArrow), UInt16(kVK_RightArrow)], "Keep arrow keys distinct from jog directions")
    let combo = edits("Only when I press Button 2 and Button 4 together, send Escape.")
    try expectEqual(combo.map(\.trigger), ["2+4"], "The buttons must be pressed together")
    let tab = edits("Put Command+T on Button 3 and label it “New tab”.")
    try expectEqual(tab.first?.note, "Nouvel onglet", "French quoting spaces are outside the label")
    let text = edits("When I tap Button 4, it should type “[DRAFT]” exactly.")
    try expectEqual(text.first?.value, "[BROUILLON]", "Keep literal text inside French quotes")
    try expect(ShuttleDraftShortcutSyntax.overview(prompt("What keyboard shortcuts does this app have?")),
               "Allow a narrow nonbreaking space before French question marks")
    try expectEqual(ShuttleDraftShortcutSyntax.question(prompt("What's the shortcut for Go to Folder?")),
                    "Aller au dossier", "Strip French punctuation before looking up the command")
}

func testShuttleGroundsOnlyCompleteScrollAssignments() throws {
    for request in [
        "Should Counterclockwise jog scroll down?",
        "Counterclockwise jog should scroll down, and Clockwise jog should send F11.",
        "Counterclockwise jog should scroll down and Counterclockwise jog should scroll up.",
        "Counterclockwise jog should scroll down three lines.",
        "Hold Button 2 and make Counterclockwise jog scroll down.",
    ] {
        let grounding = ShuttleRequestGrounding(request: request, focus: nil, model: .express)
        try expect(grounding.explicitEdits() == nil, request)
    }
}

func testShuttleGroundsNamedAndContextualControls() throws {
    let selected = ShuttleRequestGrounding(request: "Hier bitte F8. Als Bezeichnung hätte ich gern Schnitt.",
                                          focus: "shuttle-transition:-2:0", model: .express)
    try expectEqual(selected.explicitEdits()?.first?.trigger, "shuttle-transition:-2:0", "Honor the focused transition")
    try expectEqual(selected.explicitEdits()?.first?.note, "Schnitt", "Use the user's label verbatim")
    try expect(selected.shortcut("F9", evidence: "F8") == nil, "Reject an invented key")
    try expect(selected.note("Schnitt!") == nil, "Reject an invented label")

    let unidentified = ShuttleRequestGrounding(request: "Make the button send Escape.", focus: "button-2", model: .express)
    try expect(unidentified.explicitEdits() == nil && unidentified.control("button-2") == nil,
               "A generic button description isn't a reference to the Preview selection")
    let protected = ShuttleRequestGrounding(request: "Map Button 3 to Escape. Leave Button 2 alone.",
                                             focus: nil, model: .express)
    try expect(protected.control("button-2") == nil && protected.control("button-3") != nil,
               "Reject generated changes to a control the user wants to preserve")
    let quoted = ShuttleRequestGrounding(request: "Set Button 4 to type ‘Button 2 F11’.", focus: nil, model: .express)
    try expectEqual(quoted.mentionedControls, ["button-4"], "Don't interpret text to be typed as a control or key")
    try expect(!quoted.hasLiteralKey, "Don't treat the text as a shortcut")
    let combo = ShuttleRequestGrounding(request: "Hold Button 2 and turn jog clockwise to send Space.",
                                       focus: nil, model: .express)
    try expect(combo.control("button-2") == nil && combo.control("jog-left") == nil,
               "A generated binding must preserve the explicitly requested combination")
    try expectEqual(combo.control("2|jog-right"), "2|jog-right", "Accept the requested combination")

    for (model, expected) in [(ShuttleModel.express, 1), (.proV1, 5), (.proV2, 14)] {
        let named = ShuttleRequestGrounding(request: "Map the left-side button to F9.", focus: nil, model: model)
        try expectEqual(named.explicitEdits()?.first?.trigger, "button-\(expected)", "Resolve the position on each model")
    }
}

func testShuttleGroundsTransferOperands() throws {
    let requests: [(String, String, [String], [String])] = [
        ("Trade whatever Buttons 2 and 4 are doing. Leave Button 3 alone.", "swap", ["button-2"], ["button-4"]),
        ("What button 2 does, let 3 do that too pls", "copy", ["button-2"], ["button-3"]),
        ("Button 2's job belongs on Button 3. Clear the old button after moving it.", "move", ["button-2"], ["button-3"]),
        ("Was Taste 3 macht, soll auf Taste 4 auch gehen. 3 so lassen.", "copy", ["button-3"], ["button-4"]),
        ("The jog directions and Buttons 2 and 4 need to trade jobs. Jog left goes with Button 2, jog right goes with Button 4.",
         "swap", ["jog-left", "jog-right"], ["button-2", "button-4"]),
    ]
    for (request, action, sources, destinations) in requests {
        let grounding = ShuttleRequestGrounding(request: request, focus: nil, model: .express)
        let expected = grounding.explicitTransfers() ?? []
        try expectEqual(expected.compactMap(\.value), sources, request)
        try expectEqual(expected.map(\.trigger), destinations, request)
        try expect(expected.allSatisfy { $0.action == action }, request)
    }
    for request in ["Don't move Button 2 to Button 3.", "Copy Button 2 to Button 3?", "Move Button 2 to Button 3 with F8.",
                    "Copy Button 2 to the button."] {
        let grounding = ShuttleRequestGrounding(request: request, focus: "button-3", model: .express)
        try expect(grounding.explicitTransfers() == nil, request)
    }
}
