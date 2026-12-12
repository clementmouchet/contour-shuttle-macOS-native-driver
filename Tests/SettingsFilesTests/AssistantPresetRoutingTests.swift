import Foundation

@MainActor
func testAssistantCopiesMappingInPreciselyNamedProfile() async throws {
    let model = ShuttleModel.express
    let action = BindingAction(kind: .shortcut, shortcut: .arrow(1), repeatsWhileHeld: false, note: "Next frame")
    let existing = BindingAction(kind: .shortcut, shortcut: .arrow(-1), note: "Previous frame")
    var bindings = DeviceBindings()
    bindings[.button(2)] = action
    bindings[.button(4)] = existing
    let editing = AppProfile(id: "pro-editing", name: "Premiere Pro", devices: [model.rawValue: bindings])
    let similarlyNamed = AppProfile(id: "other-editing", name: "Premiere", devices: [model.rawValue: bindings])
    let saved = MappingSettings(profiles: [editing, similarlyNamed])
    for request in [
        "Copy Button 2 to Button 4 on ShuttleXpress in the Premiere Pro profile.",
        "Copy Button 2 to Button 4 on ShuttleXpress in “Premiere Pro”.",
        "Dans le profil « Premiere Pro », copy Button 2 to Button 4 on ShuttleXpress."
    ] {
        let result = try await PresetEditPlanner.plan(messages: [.init(role: .user, text: request)],
                                                      settings: saved, progress: { _ in })
        guard case .transfer(let proposal, let transfers) = result else {
            try fail("Prepare a scoped mapping copy with an exact preset qualifier: \(request)")
        }
        let edit = try PreparedPresetEdit(proposal, current: saved, physicalTransfers: transfers, usesRequestedNotesOnly: true)
        let updated = edit.settings.bindings(for: model, profileID: editing.id)
        try expectEqual(updated[.button(2)], action, "Keep the original binding and its note")
        try expectEqual(updated[.button(4)], action, "Copy the complete binding to the named button")
        try expectEqual(edit.settings.profile(withID: similarlyNamed.id), similarlyNamed, "Keep the similarly named profile")
    }

    for request in [
        "Button 2 type “Welcome to Premiere Pro”.",
        "Button 2 type “Rename Premiere Pro”.",
        "Set Button 2 to Command+S and label it “Premiere Pro”."
    ] {
        let result = try await PresetEditPlanner.plan(messages: [.init(role: .user, text: request)],
                                                      settings: saved, progress: { _ in })
        guard case .reply(let question, let shortcuts) = result else {
            try fail("Ask for a preset when its name only appears inside a literal or caption: \(request)")
        }
        try expectEqual(question, String(localized: "Which saved preset should I use?"), "Clarify the missing preset")
        try expectEqual(shortcuts.count, 0, "Do not look up shortcuts before resolving the preset")
    }

    let deviceLiteral = PresetEditMessage(role: .user,
        text: "In the Premiere Pro profile, jog clockwise type “ShuttleXpress”.")
    let result = try await PresetEditPlanner.plan(messages: [deviceLiteral], settings: saved, progress: { _ in })
    guard case .proposal(let proposal) = result else {
        try fail("Prepare the literal binding on the available models")
    }
    try expectEqual(Set(proposal.operations.compactMap(\.model)), Set(ShuttleModel.allCases),
                    "Text to type must not restrict the ACP edit to one model")
    try testQuotedDeviceScope()
}

private func testQuotedDeviceScope() throws {
    let available: [ShuttleModel] = [.express, .proV2]
    let devices = available.map { AppleIntelligenceDraftModel.DeviceContext(
        model: $0, bindings: .init(), combinations: [:], changedTriggers: [], focusedTrigger: nil
    ) }
    let requests = [
        "Button 2 type “ShuttlePRO v2 with the same button numbers”.",
        "Set Button 2 to F6 and label it “ShuttlePRO v2”."
    ]
    for request in requests {
        let scope = ShuttleDraftControlScope(devices: devices, reference: .express, request: request)
        try expectEqual(scope.models, available, "Keep all selected devices when a model name is part of a payload")
        try expect(!scope.literalNumbers && !scope.explicitlyMentions(.proV2), "Ignore directives inside a quoted payload")
        let single = ShuttleDraftControlScope(devices: Array(devices.prefix(1)), reference: .express, request: request)
        try expect(!single.hasUnavailableDevices, "A quoted payload must not require an unavailable model")
    }

    for request in [
        "On “ShuttleXpress”, Button 2 type “ShuttlePRO v2”.",
        "Button 2 type “ShuttlePRO v2” sur « ShuttleXpress »."
    ] {
        let scope = ShuttleDraftControlScope(devices: devices, reference: .proV2, request: request)
        try expectEqual(scope.models, [.express], "Use the explicitly requested quoted model")
        try expectEqual(scope.reference, .express, "Use its button numbering")
        try expectEqual(AssistantRequestSyntax.exactText(scope.request)?.value, "ShuttlePRO v2",
                        "Keep the entire literal after removing the device qualifier")
    }
}
