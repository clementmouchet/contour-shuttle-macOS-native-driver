import AppKit
import ServiceManagement
import SwiftUI

struct DriverSettingsView: View {
    @ObservedObject var driver: SettingsDriver
    @ObservedObject var desktop: AppPreferences
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = ShortcutRecorder()
    @ViewState private var error: String?
    @ViewState private var showAccessibilitySetup = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("USB driver") {
                    LabeledContent("Background driver") {
                        if driver.snapshot != nil {
                            Label("Running", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Button("Start Driver") { driver.startDriver { error = $0?.localizedDescription } }
                        }
                    }
                }
                Section("macOS") {
                    LabeledContent("Accessibility", value: driver.accessibilityGranted
                                   ? String(localized: "Allowed") : String(localized: "Required for system events"))
                    if !driver.accessibilityGranted {
                        Button("Set Up Accessibility…") { showAccessibilitySetup = true }
                    }
                    Toggle("Launch at login", isOn: Binding(
                        get: { driver.loginStatus == .enabled || driver.loginStatus == .requiresApproval },
                        set: { enabled in perform { try driver.setLaunchAtLogin(enabled) } }
                    ))
                    if driver.loginStatus == .requiresApproval {
                        Button("Open Login Items Settings…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                Section("Appearance") {
                    HStack(spacing: 10) {
                        if let icon = desktop.appIconChoice.resolved(for: driver.devices).image {
                            Image(nsImage: icon)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 36, height: 36)
                                .accessibilityHidden(true)
                        }
                        NativeSettingsPicker("Dock icon", selection: Binding(get: { desktop.appIconChoice }, set: desktop.setAppIconChoice), fallback: .menu) {
                            ForEach(AppIconChoice.allCases, id: \.self) { choice in
                                if choice != .automatic, let icon = choice.image {
                                    Label {
                                        Text(choice.title)
                                    } icon: {
                                        Image(nsImage: icon)
                                            .renderingMode(.original)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 18, height: 18)
                                    }
                                    .tag(choice)
                                } else {
                                    Text(choice.title).tag(choice)
                                }
                            }
                        }
                    }
                }
                Section("Profile Switching") {
                    Toggle("Show profile switch overlay", isOn: Binding(
                        get: { desktop.showsProfileSwitchOverlay }, set: desktop.setShowsProfileSwitchOverlay
                    ))
                }
                Section("Settings access") {
                    NativeSettingsPicker("Show menu bar icon", selection: Binding(
                        get: { desktop.menuBarVisibility }, set: desktop.setMenuBarVisibility
                    ), fallback: .menu) {
                        ForEach(MenuBarVisibility.allCases, id: \.self) { visibility in
                            Text(visibility.title).tag(visibility)
                        }
                    }
                    LabeledContent("Open Settings shortcut") {
                        HStack(spacing: 8) {
                            Text(desktop.settingsShortcut.label)
                                .font(.system(.body, design: .monospaced))
                            Button(recorder.isRecording ? String(localized: "Cancel Recording") : String(localized: "Change…")) {
                                if recorder.isRecording { recorder.stop() }
                                else { recorder.start { shortcut in perform { try desktop.setSettingsShortcut(shortcut) } } }
                            }
                            .nativeSettingsButton()
                        }
                    }
                    if recorder.isRecording {
                        Text("Press a shortcut with Control, Option, or Command.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    if let shortcutError = driver.shortcutError {
                        Label(shortcutError, systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Button("Reset Shortcut") { perform { try desktop.resetSettingsShortcut() } }
                    Text("You can also open Settings by double-clicking Shuttle OSS in Finder.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if driver.snapshot != nil {
                    Button("Stop Driver") { driver.stopDriver { error = $0?.localizedDescription } }
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .nativeSettingsButton()
            }
            .padding(16)
        }
        .nativeSettingsButton(fallback: .automatic)
        .frame(width: 530, height: 475)
        .onAppear { driver.refreshPermissions() }
        .onDisappear { recorder.stop() }
        .sheet(isPresented: $showAccessibilitySetup) {
            AccessibilitySetupView(driver: driver, desktop: desktop)
        }
        .alert("Shuttle OSS", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) { error = nil }
        } message: {
            Text(verbatim: error ?? "")
        }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() }
        catch { self.error = error.localizedDescription }
    }
}
