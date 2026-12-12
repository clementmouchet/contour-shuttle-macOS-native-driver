import AppKit
import ApplicationServices
import Carbon.HIToolbox
import IOKit.hidsystem

enum DesktopSystemControls {
    static func perform(_ action: SystemAction) {
        if let shortcut = action.keyboardShortcut {
            post(shortcut)
            return
        }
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
        post(SystemControlShortcut(keyCode: CGKeyCode(kVK_ANSI_N), flags: .maskSecondaryFn))
    }

    private static func post(_ shortcut: SystemControlShortcut) {
        guard CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .hidSystemState),
              let events = shortcut.keyboardEvents(source: source, heldFlags: CGEventSource.flagsState(.combinedSessionState))
        else { return }
        for event in events { event.post(tap: .cghidEventTap) }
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

extension SystemControlShortcut {
    func keyboardEvents(source: CGEventSource?, heldFlags: CGEventFlags) -> [CGEvent]? {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else { return nil }
        down.flags = flags
        up.flags = flags

        // The app switcher commits when the Command modifier is released.
        guard keyCode == CGKeyCode(kVK_Tab), flags == .maskCommand, !heldFlags.contains(.maskCommand) else {
            return [down, up]
        }
        let commandKey = CGKeyCode(kVK_Command)
        guard let commandDown = CGEvent(keyboardEventSource: source, virtualKey: commandKey, keyDown: true),
              let commandUp = CGEvent(keyboardEventSource: source, virtualKey: commandKey, keyDown: false) else { return nil }
        let leftCommand = CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK))
        commandDown.type = .flagsChanged
        commandDown.flags = heldFlags.union(.maskCommand).union(leftCommand)
        down.flags.formUnion(leftCommand)
        up.flags.formUnion(leftCommand)
        commandUp.type = .flagsChanged
        commandUp.flags = heldFlags
        return [commandDown, down, up, commandUp]
    }
}
