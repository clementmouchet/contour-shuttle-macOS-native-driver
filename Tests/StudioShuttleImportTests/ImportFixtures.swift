import Foundation

func loadStockPreset() throws -> UlanziStudioPreset {
    let stockURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("StudioPresetTests/Fixtures/studio-d100h-default.ulanziDeckProfile")
    let archive = try UlanziPresetArchive.read(stockURL)
    return try UlanziStudioPreset.decode(profileManifest: archive.profileManifest, pageManifest: archive.pageManifest,
                                             fallbackName: "Fixture")
}

private func action(_ identifier: String, _ parameters: [String: Any]) -> [String: Any] {
    ["Action": identifier, "ActionParam": parameters]
}

func loadSparsePreset() throws -> UlanziStudioPreset {
    let hotkey = "com.ulanzi.dial.system.hotkey"
    let sequence = "com.ulanzi.ulanzideck.multiactions.routine"
    let combination = "com.ulanzi.ulanzideck.keylogic.combo"
    let nested = ["KEY_MULTI_INFO": ["Actions": [action(hotkey, ["Hotkey": "⌘ Z"])]]]
    let metadata = try JSONSerialization.data(withJSONObject: ["Device": ["Model": "Dial"], "Name": "Sparse"])
    let partialPage = try JSONSerialization.data(withJSONObject: ["Controllers": [
        ["Type": "Keypad", "Actions": [
            "0_1": action(hotkey, ["Hotkey": "⌘ C"]),
            "1_1": action(sequence, nested),
            "1_2": action(hotkey, ["Hotkey": "⌘ V"]),
            "2_0": action(combination, ["KEY_MULTI_INFO": ["Actions": [action(sequence, nested),
                                                                         action(sequence, nested)]]]),
        ]],
        ["Type": "Encoder", "Actions": ["0_2": action(hotkey, ["knob_press": ["Hotkey": "Volumn_Mute"]])]],
    ]])
    return try UlanziStudioPreset.decode(profileManifest: metadata, pageManifest: partialPage, fallbackName: "Fixture")
}
