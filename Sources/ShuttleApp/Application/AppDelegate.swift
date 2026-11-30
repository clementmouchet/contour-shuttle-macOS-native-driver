import AppKit
import Combine
import CoreServices
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private let driver = SettingsDriver()
    private lazy var desktop = AppPreferences(history: driver.history)
    private var observations: Set<AnyCancellable> = []
    private var settingsWindow: NSWindow?
    private var isRelaunching = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if desktop.isDriverInstalled { driver.migrateLegacyLoginItem() }
        let arguments = ProcessInfo.processInfo.arguments
        if !arguments.contains("--show-settings") && (arguments.contains("--background") || launchedAsLoginItem) {
            NSApp.setActivationPolicy(.prohibited)
            driver.startDriver { _ in NSApp.terminate(nil) }
            return
        }

        installApplicationMenu()
        desktop.onMenuBarVisibilityChanged = { [weak self] in self?.driver.setMenuBarVisible($0) }
        desktop.onRegisterShortcut = { [weak self] in try self?.driver.registerShortcut($0) }
        desktop.onOpenDriver = { [weak self] in self?.openInstalledCopy(at: $0, completion: $1) }

        desktop.$appIconChoice.combineLatest(driver.$snapshot)
            .map { choice, snapshot in choice.model(for: snapshot?.devices ?? []) }
            .removeDuplicates()
            .sink { NSApp.applicationIconImage = AppIconChoice.image(for: $0) }
            .store(in: &observations)

        driver.$snapshot.sink { [weak self] snapshot in
            guard let self, let snapshot, !snapshot.accessibilityGranted,
                  !desktop.hasOfferedAccessibilitySetup, settingsWindow?.isVisible == true else { return }
            desktop.presentAccessibilitySetup()
        }
        .store(in: &observations)

        showSettings()
        driver.startMonitoring()
        driver.startDriver()
    }

    func applicationWillTerminate(_ notification: Notification) {
        driver.stopMonitoring()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) { driver.refreshPermissions() }

    func applicationDidResignActive(_ notification: Notification) { driver.history.finishCoalescing() }

    private func showSettings() {
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: SettingsView(driver: driver, desktop: desktop))
            controller.sizingOptions = [.minSize]
            let window = NSWindow(contentViewController: controller)
            window.identifier = SettingsView.windowIdentifier
            window.title = String(localized: "Shuttle OSS Settings")
            window.setContentSize(NSSize(width: 990, height: 690))
            window.contentMinSize = NSSize(width: 880, height: 610)
            window.isReleasedWhenClosed = false
            window.tabbingMode = .disallowed
            window.center()
            window.setFrameAutosaveName("ContourShuttleSettings")
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private var canShowDriverSettings: Bool {
        !desktop.showsAccessibilitySetup && (settingsWindow?.attachedSheet == nil || desktop.showsDriverSettings)
    }

    @objc private func showDriverSettings() {
        guard canShowDriverSettings, !desktop.showsDriverSettings else { return }
        showSettings()
        desktop.showsDriverSettings = true
    }

    private func installApplicationMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Shuttle OSS")
        appMenu.addItem(withTitle: String(localized: "About Shuttle OSS"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: String(localized: "Settings…"), action: #selector(showDriverSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "Quit Shuttle OSS"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        bar.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: String(localized: "Edit"))
        let undo = editMenu.addItem(withTitle: String(localized: "Undo"), action: #selector(undoChange), keyEquivalent: "z")
        undo.target = self
        let redo = editMenu.addItem(withTitle: String(localized: "Redo"), action: #selector(redoChange), keyEquivalent: "Z")
        redo.target = self
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        bar.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: String(localized: "Window"))
        windowMenu.addItem(withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        bar.addItem(windowItem)
        AppHelp.install(in: bar)
        NSApp.mainMenu = bar
    }

    private var usesSettingsHistory: Bool {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow, let settingsWindow else { return false }
        if window === settingsWindow { return settingsWindow.attachedSheet == nil }
        return desktop.showsDriverSettings && window.sheetParent === settingsWindow
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(showDriverSettings) { return canShowDriverSettings }
        let undo = menuItem.action == #selector(undoChange)
        guard undo || menuItem.action == #selector(redoChange) else { return true }
        let plainTitle = undo ? String(localized: "Undo") : String(localized: "Redo")
        if usesSettingsHistory {
            let name = undo ? driver.history.undoName : driver.history.redoName
            menuItem.title = name.map { name in
                undo
                    ? String(localized: "Undo \(name)", comment: "Edit menu item. The placeholder is the name of the change.")
                    : String(localized: "Redo \(name)", comment: "Edit menu item. The placeholder is the name of the change.")
            } ?? plainTitle
            return name != nil
        }
        let manager = NSApp.keyWindow?.firstResponder?.undoManager
        menuItem.title = (undo ? manager?.undoMenuItemTitle : manager?.redoMenuItemTitle) ?? plainTitle
        return (undo ? manager?.canUndo : manager?.canRedo) ?? false
    }

    @objc private func undoChange() { performHistory(undo: true) }
    @objc private func redoChange() { performHistory(undo: false) }

    private func performHistory(undo: Bool) {
        if usesSettingsHistory {
            do {
                if undo { try driver.history.undo() }
                else { try driver.history.redo() }
            } catch {
                NSApp.presentError(error)
            }
        } else if let manager = NSApp.keyWindow?.firstResponder?.undoManager {
            if undo && manager.canUndo { manager.undo() }
            if !undo && manager.canRedo { manager.redo() }
        }
    }

    private var launchedAsLoginItem: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAELaunchedAsLogInItem)) != nil
            || event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == AEKeyword(keyAELaunchedAsLogInItem)
    }

    private func openInstalledCopy(at url: URL, completion: @escaping (Error?) -> Void) {
        guard !isRelaunching else { return }
        let source = SharedDriverSettings.driverURL(in: Bundle.main.bundleURL).resolvingSymlinksInPath()
        let worker = NSRunningApplication.runningApplications(withBundleIdentifier: SharedDriverSettings.driverIdentifier)
            .first { $0.bundleURL?.resolvingSymlinksInPath() == source }
        isRelaunching = true
        let open = { [weak self] (error: Error?) in
            guard let self else { return }
            do {
                if let error { throw error }
                try DriverRelaunch.scheduleOpen(at: url)
                self.desktop.showsAccessibilitySetup = false
                completion(nil)
                NSApp.terminate(nil)
            } catch {
                self.isRelaunching = false
                if worker != nil { self.driver.startDriver() }
                completion(error)
            }
        }
        if worker != nil { driver.stopDriver(completion: open) }
        else { open(nil) }
    }
}
