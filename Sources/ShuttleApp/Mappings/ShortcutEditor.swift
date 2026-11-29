import Carbon.HIToolbox
import SwiftUI

struct ShortcutEditor: View {
    @Binding var action: BindingAction
    @ObservedObject var recorder: ShortcutRecorder

    private static let specialKeys: [(name: String, code: Int)] = [
        ("Escape", kVK_Escape), ("Delete", kVK_Delete), ("Forward Delete", kVK_ForwardDelete),
        ("Return", kVK_Return), ("Enter", kVK_ANSI_KeypadEnter), ("Tab", kVK_Tab),
        ("Space", kVK_Space), ("Home", kVK_Home), ("End", kVK_End),
        ("Page Up", kVK_PageUp), ("Page Down", kVK_PageDown),
        ("Left Arrow", kVK_LeftArrow), ("Right Arrow", kVK_RightArrow),
        ("Up Arrow", kVK_UpArrow), ("Down Arrow", kVK_DownArrow),
        ("Help", kVK_Help), ("Clear", kVK_ANSI_KeypadClear),
    ]

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private var modifiers: UInt64 { action.shortcut?.modifiers ?? action.modifierFlags ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Shortcut").font(.callout)

            HStack(spacing: 5) {
                modifierToggle(.control, symbol: "⌃")
                modifierToggle(.option, symbol: "⌥")
                modifierToggle(.shift, symbol: "⇧")
                modifierToggle(.command, symbol: "⌘")
            }
            .controlSize(.regular)

            HStack(spacing: 6) {
                Button(action: recordShortcut) {
                    Label(recorder.isRecording ? "Cancel Recording" : action.shortcut?.keyLabel ?? "Record Shortcut…",
                          systemImage: "record.circle")
                        .frame(maxWidth: .infinity)
                }
                .accessibilityLabel(recorder.isRecording ? "Cancel Recording" : "Record Shortcut")
                .accessibilityValue(action.shortcut?.keyLabel ?? "No Key")
                .help(recorder.isRecording ? "Cancel Recording" : "Record Shortcut…")

                Menu {
                    Button("No Key") { selectKey(nil) }
                    Section("Special Keys") {
                        ForEach(Self.specialKeys, id: \.code) { key in
                            Button(key.name) { selectKey(UInt16(key.code)) }
                        }
                    }
                    Section("Function Keys") {
                        ForEach(Self.functionKeys, id: \.self) { code in
                            let key = Shortcut(keyCode: UInt16(code))
                            Button(key.keyLabel) { selectKey(key.keyCode) }
                        }
                    }
                } label: {
                    Image(systemName: "keyboard")
                }
                .fixedSize()
                .accessibilityLabel("Choose Special Key")
                .help("Choose Special Key")
            }
            if recorder.isRecording {
                Text("Press a key or shortcut.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func modifierToggle(_ modifier: ModifierKey, symbol: String) -> some View {
        Toggle(isOn: Binding(
            get: { modifiers & modifier.flag.rawValue != 0 },
            set: { enabled in
                recorder.stop()
                var flags = CGEventFlags(rawValue: modifiers)
                if enabled { flags.insert(modifier.flag) } else { flags.remove(modifier.flag) }
                let updated = action.shortcut.map {
                    Shortcut(keyCode: $0.keyCode, modifiers: flags.rawValue, keyLabel: $0.keyLabel)
                }
                storeShortcut(updated, draftModifiers: flags.rawValue)
            }
        )) {
            Text(symbol).font(.title3).frame(maxWidth: .infinity)
        }
        .toggleStyle(.button)
        .accessibilityLabel(modifier.title)
        .help(modifier.title)
    }

    private func recordShortcut() {
        if recorder.isRecording { recorder.stop() }
        else { recorder.start { storeShortcut($0) } }
    }

    private func selectKey(_ code: UInt16?) {
        recorder.stop()
        let flags = modifiers
        storeShortcut(code.map { Shortcut(keyCode: $0, modifiers: flags) }, draftModifiers: flags)
    }

    private func storeShortcut(_ shortcut: Shortcut?, draftModifiers: UInt64 = 0) {
        var value = action
        value.shortcut = shortcut
        value.modifierFlags = shortcut == nil && draftModifiers != 0 ? draftModifiers : nil
        action = value
    }
}
