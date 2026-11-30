import AppKit
import SwiftUI

struct AccessibilitySetupView: View {
    @ObservedObject var driver: SettingsDriver
    @Environment(\.dismiss) private var dismiss
    @ViewState private var requestedAccess = false
    @ViewState private var requestingAccess = false
    @ViewState private var copiedDriverFolder = false
    @ViewState private var relaunching = false
    @ViewState private var setupError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Set Up Accessibility", systemImage: "hand.raised")
                .font(.title2.weight(.semibold))

            if driver.accessibilityGranted {
                Label("Accessibility enabled", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Text("Shuttle OSS Driver uses this permission to send mapped keystrokes, clicks, and scroll events to other apps.")
                if requestedAccess {
                    Text("Turn on Shuttle OSS Driver in Accessibility. If it’s missing, click +, press Shift–Command–G in the file picker, and paste the copied folder path. Select Shuttle OSS Driver, click Open, then turn it on.")
                        .foregroundStyle(.secondary)
                    Button(action: copyDriverFolderPath) {
                        if copiedDriverFolder {
                            Label("Driver Folder Path Copied", systemImage: "checkmark")
                        } else {
                            Label("Copy Driver Folder Path", systemImage: "doc.on.doc")
                        }
                    }
                    .buttonStyle(.link)
                    Button("Relaunch After Enabling Access", action: relaunch)
                        .buttonStyle(.link)
                } else {
                    Text("You can edit your mappings and enable access later.")
                        .foregroundStyle(.secondary)
                }
                if let setupError {
                    Text(verbatim: setupError).foregroundStyle(.secondary)
                    Button("Request Access Again…", action: requestAccess)
                        .buttonStyle(.link)
                }
            }

            Divider()

            HStack {
                if !driver.accessibilityGranted {
                    Button("Set Up Later", role: .cancel) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
                Spacer()
                if driver.accessibilityGranted {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.defaultAction)
                        .nativeSettingsButton(prominent: true)
                } else if requestedAccess {
                    Button("Open Accessibility…") { driver.openAccessibilitySettings() }
                        .keyboardShortcut(.defaultAction)
                        .nativeSettingsButton(prominent: true)
                } else {
                    Button("Request Access…", action: requestAccess)
                        .keyboardShortcut(.defaultAction)
                        .nativeSettingsButton(prominent: true)
                }
            }
        }
        .disabled(requestingAccess || relaunching)
        .padding(22)
        .frame(width: 430, alignment: .leading)
    }

    private func requestAccess() {
        guard !requestingAccess else { return }
        requestedAccess = true
        requestingAccess = true
        setupError = nil
        driver.requestAccessibilityAccess { error in
            requestingAccess = false
            setupError = error?.localizedDescription
        }
    }

    private func copyDriverFolderPath() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        copiedDriverFolder = pasteboard.setString(driver.accessibilityDriverURL.deletingLastPathComponent().path, forType: .string)
    }

    private func relaunch() {
        guard !relaunching, !driver.accessibilityGranted else { return }
        relaunching = true
        setupError = nil
        driver.restart { error in
            relaunching = false
            setupError = error?.localizedDescription
        }
    }
}
