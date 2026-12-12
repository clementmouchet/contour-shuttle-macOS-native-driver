import Carbon.HIToolbox
import SwiftUI

struct ShortcutEditor: View {
    @Binding var action: BindingAction
    @ObservedObject var recorder: ShortcutRecorder

    private static let specialKeys: [(name: String, code: Int)] = [
        (String(localized: "Escape"), kVK_Escape),
        (String(localized: "Delete", comment: "Keyboard key name."), kVK_Delete),
        (String(localized: "Forward Delete"), kVK_ForwardDelete),
        (String(localized: "Return"), kVK_Return),
        (String(localized: "Enter"), kVK_ANSI_KeypadEnter),
        (String(localized: "Tab"), kVK_Tab),
        (String(localized: "Space"), kVK_Space),
        (String(localized: "Home"), kVK_Home),
        (String(localized: "End"), kVK_End),
        (String(localized: "Page Up"), kVK_PageUp),
        (String(localized: "Page Down"), kVK_PageDown),
        (String(localized: "Left Arrow"), kVK_LeftArrow),
        (String(localized: "Right Arrow"), kVK_RightArrow),
        (String(localized: "Up Arrow"), kVK_UpArrow),
        (String(localized: "Down Arrow"), kVK_DownArrow),
        (String(localized: "keyboard.help", defaultValue: "Help", comment: "Help key label."), kVK_Help),
        (String(localized: "keyboard.clear", defaultValue: "Clear", comment: "Numeric keypad Clear key label."), kVK_ANSI_KeypadClear),
    ]

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    private var modifiers: UInt64 { action.shortcut?.modifiers ?? action.modifierFlags ?? 0 }

    private var recordingHint: String {
        recorder.isRecording ? String(localized: "Cancel Recording") : String(localized: "Record Shortcut…")
    }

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
                    Label(recorder.isRecording ? recordingHint : action.shortcut?.displayKeyLabel ?? recordingHint,
                          systemImage: "record.circle")
                        .frame(maxWidth: .infinity)
                }
                .accessibilityLabel(recorder.isRecording ? recordingHint : String(localized: "Record Shortcut"))
                .accessibilityValue(action.shortcut?.displayKeyLabel ?? String(localized: "No Key"))
                .help(recordingHint)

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
                .nativeSettingsMenu()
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
