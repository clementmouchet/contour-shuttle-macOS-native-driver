import Foundation

func testRuntimeActionStorage() throws {
    let slot = #"{"kind":"scroll","scrollDirection":"down","scrollLines":3,"repeatsWhileHeld":true,"note":"Down","repeatIntervalMilliseconds":47}"#
    let data = Data("""
    {"defaults":{"proV2":{"actions":{"button-1":\(slot),"button-2":\(slot)}}},"profiles":[]}
    """.utf8)
    let decoder = JSONDecoder()
    let original = try decoder.decodeSharingActions(MappingSettings.self, from: data)
    try expect(decoder.userInfo.isEmpty, "The IPC decoder releases its action pool after decoding")
    let roundTrip = try JSONEncoder().encode(original)
    try expectEqual(try JSONSerialization.jsonObject(with: roundTrip) as? NSDictionary,
                    try JSONSerialization.jsonObject(with: data) as? NSDictionary,
                    "Decode and re-encode the existing flat action schema, including notes and repeat timing")

    var edited = original
    edited.defaults["proV2"]?[.button(1)].note = "Changed"
    edited.defaults["proV2"]?[.button(1)].repeatIntervalMilliseconds = 59
    try expectEqual(edited.defaults["proV2"]?[.button(2)], original.defaults["proV2"]?[.button(1)],
                    "Editing a shared action leaves the other slot and the original value intact")
    try expectEqual(original.defaults["proV2"]?[.button(1)].note, "Down", "The original note is preserved")
    // These compare equal in Swift but must still emit their original codepoints.
    let composed = "é"
    let decomposed = "e\u{301}"
    edited.defaults["proV2"]?[.button(3)] = BindingAction(kind: .typeText, text: composed)
    edited.defaults["proV2"]?[.button(4)] = BindingAction(kind: .typeText, text: decomposed)
    let command = try JSONEncoder().encode(DriverCommand.updateMappings(edited))
    guard case .updateMappings(let received) = try decoder.decodeSharingActions(DriverCommand.self, from: command) else {
        try fail("Expected an updateMappings command")
    }
    try expectEqual(received, edited, "Updated mappings preserve different notes and intervals for similar actions")
    try expect(received.defaults["proV2"]?[.button(3)].text?.utf8.elementsEqual(composed.utf8) == true &&
               received.defaults["proV2"]?[.button(4)].text?.utf8.elementsEqual(decomposed.utf8) == true,
               "Keep distinct Unicode encodings when sharing otherwise equal assignments")
    do {
        _ = try decoder.decodeSharingActions(MappingSettings.self, from: Data("{}".utf8))
        try fail("Reject a missing mappings payload")
    } catch is DecodingError {
        try expect(decoder.userInfo.isEmpty, "Release the temporary pool even after a malformed request")
    }
}

func testRuntimeProfileResolution() throws {
    let chord = ShuttleCombination(buttons: [1, 2])
    let inherited = ShuttleCombination(buttons: [1], wheel: .jog(1))
    let scroll = BindingAction(kind: .scroll)
    var global = DeviceBindings()
    global[.button(1)] = scroll
    global.combinations = [chord: scroll, inherited: scroll]
    var preferred = DeviceBindings()
    preferred[.button(2)] = BindingAction(kind: .typeText, note: "Insert", text: "x")
    preferred.combinations = [chord: BindingAction()]
    var manual = DeviceBindings()
    manual.inheritsCombinations = false
    let bundle = "com.example.Video"
    let settings = MappingSettings(defaults: ["proV2": global], profiles: [
        AppProfile(id: bundle, name: "Video", devices: ["proV2": global, "express": global]),
        AppProfile(id: "cut", name: "Cut", devices: ["proV2": preferred], targetBundleID: bundle, isAutomaticDefault: true),
        AppProfile(id: "manual", name: "Manual", devices: ["proV2": manual], targetBundleID: ""),
    ])
    let runtime = RuntimeMappings(settings)
    let automatic = runtime.resolve(for: .proV2, bundleID: bundle.lowercased(), overrideID: nil)
    try expectEqual(automatic.profileID, "cut", "Use the app default for the requested model")
    try expectEqual(automatic.bindings, preferred, "Keep the selected profile's own ordinary bindings")
    try expectEqual(automatic.combinations, [inherited: scroll], "Explicitly cleared combinations mask inherited ones")
    let express = runtime.resolve(for: .express, bundleID: bundle, overrideID: nil)
    try expectEqual(express.profileID, bundle, "Another model resolves independently")
    try expect(automatic === runtime.resolve(for: .proV2, bundleID: bundle.lowercased(), overrideID: nil),
               "Reuse a resolution until the selected app or override changes")
    let pinned = runtime.resolve(for: .proV2, bundleID: bundle.lowercased(), overrideID: "manual")
    try expect(pinned.profileID == "manual" && pinned.combinations.isEmpty, "Manual selection can disable inheritance")
    let unbound = runtime.resolve(for: .proV2, bundleID: "other", overrideID: nil)
    try expect(unbound.profileID == nil && unbound.bindings == global, "Resume All Applications for an unbound app")
    let unavailable = runtime.resolve(for: .express, bundleID: bundle, overrideID: "cut")
    try expect(unavailable.profile == nil && unavailable.bindings == .editingDefaults,
               "Explicit targets on a different model retain the model's normal fallback")

    var changed = settings
    changed.set(scroll, for: .button(2), model: .proV2, profileID: "cut")
    let updated = RuntimeMappings(changed).resolve(for: .proV2, bundleID: bundle, overrideID: nil)
    try expectEqual(updated.bindings[.button(2)], scroll, "A new settings revision cannot reuse the previous cache")
}
