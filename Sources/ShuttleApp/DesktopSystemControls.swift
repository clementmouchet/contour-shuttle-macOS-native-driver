import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum DesktopSystemControls {
    static func perform(_ action: SystemAction) {
        switch action {
        case .missionControl: openMissionControl(mode: "0")
        case .showDesktop: openMissionControl(mode: "1")
        case .appExpose: openMissionControl(mode: "2")
        case .notificationCenter: toggleNotificationCenter()
        case .stageManager: toggleStageManager()
        default: break
        }
    }

    private static func openMissionControl(mode: String) {
        // All three modes are implemented by macOS's Mission Control launcher.
        let app = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        configuration.arguments = [mode]
        NSWorkspace.shared.openApplication(at: app, configuration: configuration)
    }

    private static func toggleNotificationCenter() {
        if AXIsProcessTrusted(), pressClockMenuItem() { return }

        // macOS's built-in Fn–N command also works when the clock is hidden.
        guard CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .hidSystemState) else { return }
        for pressed in [true, false] {
            guard let event = CGEvent(
                keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_N), keyDown: pressed
            ) else { return }
            event.flags = .maskSecondaryFn
            event.post(tap: .cghidEventTap)
        }
    }

    private static func pressClockMenuItem() -> Bool {
        // MenuBarAgent hosts the clock on newer macOS versions.
        for bundleID in ["com.apple.MenuBarAgent", "com.apple.controlcenter"] {
            guard let process = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { continue }
            let app = AXUIElementCreateApplication(process.processIdentifier)
            _ = AXUIElementSetMessagingTimeout(app, 0.25)
            guard let menu = attribute(app, "AXExtrasMenuBar"),
                  CFGetTypeID(menu) == AXUIElementGetTypeID(),
                  let items = attribute(menu as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement],
                  let clock = items.first(where: {
                      attribute($0, kAXIdentifierAttribute) as? String == "com.apple.menuextra.clock"
                  }) else { continue }
            let status = AXUIElementPerformAction(clock, kAXPressAction as CFString)
            // A timeout can be reported after the press was delivered.
            if status == .success || status == .cannotComplete { return true }
        }
        return false
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func toggleStageManager() {
        // WindowManager watches this per-user preference for the native toggle.
        let domain = "com.apple.WindowManager" as CFString
        let key = "GloballyEnabled" as CFString
        guard !CFPreferencesAppValueIsForced(key, domain),
              CFPreferencesAppSynchronize(domain) else { return }
        let enabled = CFPreferencesCopyAppValue(key, domain) as? Bool ?? false
        CFPreferencesSetAppValue(key, enabled ? kCFBooleanFalse : kCFBooleanTrue, domain)
        CFPreferencesAppSynchronize(domain)
    }
}
