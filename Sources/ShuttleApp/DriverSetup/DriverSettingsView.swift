import AppKit
import ServiceManagement
import SwiftUI

struct DriverSettingsView: View {
    @ObservedObject var driver: SettingsDriver
    @ObservedObject var desktop: AppPreferences
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = ShortcutRecorder()
    @ViewState private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("USB driver") {
                    LabeledContent("Installation") {
                        if desktop.isDriverInstalled {
                            Label("Installed", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                        } else {
                            Button("Install Driver…", systemImage: "square.and.arrow.down") {
                                desktop.offerDriverInstallation()
                            }
                            .nativeSettingsButton(prominent: true)
                            .disabled(desktop.isInstalling)
                        }
                    }
                    Text("An unofficial USB driver for Contour Shuttle devices. This project and its author are unaffiliated with Contour Design, the manufacturer.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if let license = Bundle.main.url(forResource: "LICENSE", withExtension: nil) {
                        Link("MIT License", destination: license).font(.callout)
                    }
                    Toggle("Launch at login", isOn: Binding(
                        get: { driver.loginStatus == .enabled || driver.loginStatus == .requiresApproval },
                        set: { enabled in perform { try driver.setLaunchAtLogin(enabled) } }
                    ))
                    if driver.loginStatus == .requiresApproval {
                        Button("Review Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    LabeledContent("Background driver") {
                        if driver.snapshot != nil {
                            Label("Running", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Button("Start Driver") { driver.startDriver { error = $0?.localizedDescription } }
                        }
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
                        Picker("Dock icon", selection: Binding(get: { desktop.appIconChoice }, set: desktop.setAppIconChoice)) {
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
                        .pickerStyle(.menu)
                    }
                }
                Section("Settings access") {
                    Toggle("Show in menu bar", isOn: Binding(get: { desktop.showsMenuBarIcon }, set: desktop.setMenuBarIconVisible))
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
        .frame(width: 530, height: 475)
        .onAppear { driver.refreshPermissions() }
        .onDisappear { recorder.stop() }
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
