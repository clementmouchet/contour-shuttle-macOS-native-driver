import AppKit
import Foundation

enum DraftShortcuts {
    static func standardMacOS(layout: AppShortcutKeyboardLayout? = .current()) -> [AppShortcutMatch] {
        guard let layout else { return [] }
        let source = AppShortcutSource(kind: .standardMacOS, title: "Keyboard shortcuts on your Mac",
                                       url: URL(string: "https://support.apple.com/guide/mac-help/keyboard-shortcuts-mchlgtd_kbd01/mac"))
        let commands: [(title: String, key: String, flags: NSEvent.ModifierFlags)] = [
            ("Copy", "C", .command),
            ("Cut", "X", .command),
            ("Paste", "V", .command),
            ("Undo", "Z", .command),
            ("Redo", "Z", [.command, .shift]),
            ("Select All", "A", .command),
            ("Save", "S", .command),
            ("Close", "W", .command),
        ]
        return commands.compactMap { command in
            guard let key = layout.key(for: command.key, flags: command.flags) else { return nil }
            let shortcut = Shortcut(keyCode: key.code, modifiers: UInt64(key.flags.rawValue), keyLabel: command.key)
            return AppShortcutMatch(command: command.title, menuPath: nil, shortcut: shortcut, source: source)
        }
    }

    static func suggestedWheelLayout(devices: [AppleIntelligenceDraftModel.DeviceContext], shortcuts: [AppShortcutMatch]) -> AppleIntelligenceDraftPlan {
        let positions: [WheelButtonPosition] = [.aboveCenter, .left, .right, .aboveLeft, .aboveRight]
        let empty = positions.filter { position in
            devices.allSatisfy { !$0.bindings[.button(position.number(on: $0.model))].isAssigned }
        }
        guard !empty.isEmpty else {
            return .init(edits: [], clarification: String(localized: "The buttons near the wheel already have mappings. Which should I replace?"),
                         shortcutAnswer: Array(shortcuts.prefix(5)))
        }
        var distinct: [AppShortcutMatch] = []
        for match in shortcuts where !distinct.contains(where: {
            $0.shortcut.keyCode == match.shortcut.keyCode && $0.shortcut.modifiers == match.shortcut.modifiers
        }) { distinct.append(match) }
        return .init(edits: zip(empty, distinct).flatMap { position, match in
            devices.map { device in
                .init(trigger: ShuttleControl.button(position.number(on: device.model)).key,
                      action: ActionKind.shortcut.rawValue, matchedShortcut: match, model: device.model)
            }
        })
    }
}
