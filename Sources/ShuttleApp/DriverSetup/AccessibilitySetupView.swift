import SwiftUI

struct AccessibilitySetupView: View {
    @ObservedObject var driver: SettingsDriver
    @Environment(\.dismiss) private var dismiss
    @ViewState private var requestedAccess = false
    @ViewState private var relaunching = false
    @ViewState private var relaunchError: String?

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
                    Text("Follow the macOS prompt to open System Settings and enable Shuttle OSS Driver.")
                        .foregroundStyle(.secondary)
                    Button("Relaunch After Enabling Access", action: relaunch)
                        .buttonStyle(.link)
                } else {
                    Text("You can edit your mappings and enable access later.")
                        .foregroundStyle(.secondary)
                }
                if let relaunchError {
                    Text(verbatim: relaunchError).foregroundStyle(.secondary)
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
                    Button("Request Access…") {
                        requestedAccess = true
                        relaunchError = nil
                        driver.requestAccessibilityAccess { error in
                            if let error {
                                requestedAccess = false
                                relaunchError = error.localizedDescription
                            }
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .nativeSettingsButton(prominent: true)
                }
            }
        }
        .disabled(relaunching)
        .padding(22)
        .frame(width: 430, alignment: .leading)
    }

    private func relaunch() {
        guard !relaunching, !driver.accessibilityGranted else { return }
        relaunching = true
        relaunchError = nil
        driver.restart { error in
            relaunching = false
            relaunchError = error?.localizedDescription
        }
    }
}
