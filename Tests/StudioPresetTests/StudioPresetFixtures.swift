import AppKit
import Foundation

let stockPresetURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("Fixtures/studio-d100h-default.ulanziDeckProfile")

let studioSystemPrefix = "com.ulanzi.ulanzideck.system."
let calculatorURL = URL(fileURLWithPath: "/System/Applications/Calculator.app")
let calculatorID = "com.apple.calculator"

func json(_ object: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: object)
}

func action(_ identifier: String, _ parameters: [String: Any]) -> [String: Any] {
    ["Action": identifier, "ActionParam": parameters]
}

func keypad(_ actions: [String: Any]) -> [String: Any] {
    ["Type": "Keypad", "Actions": actions]
}

func shortcut(_ key: Int, _ name: String, _ modifiers: NSEvent.ModifierFlags = []) -> BindingAction {
    BindingAction(kind: .shortcut, shortcut: Shortcut(keyCode: UInt16(key), modifiers: UInt64(modifiers.rawValue), keyLabel: name),
                  repeatsWhileHeld: false)
}

func media(_ action: SystemAction) -> BindingAction {
    BindingAction(kind: .system, repeatsWhileHeld: false, systemAction: action)
}

func typeText(_ text: String) -> BindingAction {
    BindingAction(kind: .typeText, repeatsWhileHeld: false, text: text)
}

func website(_ address: String) -> BindingAction {
    BindingAction(kind: .openWebsite, repeatsWhileHeld: false, websiteAddress: address)
}
