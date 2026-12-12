import Foundation

private func withIsolatedDefaults(_ test: (UserDefaults) throws -> Void) throws {
    let suite = "io.github.clementmouchet.shuttle-oss.tests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { try fail("Create isolated test preferences") }
    defer { defaults.removePersistentDomain(forName: suite) }
    try test(defaults)
}

func testProfileOverlayPreferencePersistsAndUndoes() throws {
    try withIsolatedDefaults { defaults in
        let history = SettingsHistory()
        let preferences = AppPreferences(defaults: defaults, history: history)

        try expectEqual(preferences.menuBarVisibility, .whenConnected, "Show the menu bar icon with connected devices by default")
        try expect(!preferences.showsProfileSwitchOverlay, "Keep the profile overlay off by default")
        var overlayChanges: [Bool] = []
        preferences.onProfileSwitchOverlayChanged = { overlayChanges.append($0) }
        preferences.setShowsProfileSwitchOverlay(false)
        try expect(history.undoName == nil && overlayChanges.isEmpty, "Ignore an unchanged profile overlay preference")

        preferences.setShowsProfileSwitchOverlay(true)
        try expect(AppPreferences(defaults: defaults).showsProfileSwitchOverlay, "Reload the enabled profile overlay from storage")
        try history.undo()
        try expect(!preferences.showsProfileSwitchOverlay && !defaults.bool(forKey: SharedDriverSettings.profileSwitchOverlayKey),
               "Undo the profile overlay change in memory and storage")
        try history.redo()
        try expect(defaults.bool(forKey: SharedDriverSettings.profileSwitchOverlayKey) && overlayChanges == [true, false, true],
               "Notify the driver when the profile overlay changes, including undo and redo")
        try expectEqual(SharedDriverSettings.menuBarVisibility(in: defaults), .whenConnected,
                        "Keep menu bar visibility separate from the overlay")
    }
}

func testShortcutRegistrationFailurePreservesPreferences() throws {
    try withIsolatedDefaults { defaults in
        let shortcutHistory = SettingsHistory()
        let shortcutPreferences = AppPreferences(defaults: defaults, history: shortcutHistory)
        let original = shortcutPreferences.settingsShortcut
        let replacement = Shortcut(keyCode: 36, modifiers: 1 << 18, keyLabel: "Return")
        enum RegistrationError: Error { case occupied }
        var rejectedShortcut: Shortcut? = replacement
        shortcutPreferences.onRegisterShortcut = { shortcut in
            if shortcut == rejectedShortcut { throw RegistrationError.occupied }
        }

        do {
            try shortcutPreferences.setSettingsShortcut(replacement)
            try fail("The occupied settings shortcut should fail to register")
        } catch RegistrationError.occupied {}
        try expect(shortcutPreferences.settingsShortcut == original && defaults.data(forKey: SharedDriverSettings.shortcutKey) == nil,
               "A rejected shortcut does not change the visible or stored shortcut")
        try expect(shortcutHistory.undoName == nil, "A rejected shortcut creates no undo entry")

        rejectedShortcut = nil
        try shortcutPreferences.setSettingsShortcut(replacement)
        try expect(SharedDriverSettings.shortcut(in: defaults) == replacement, "Persist the shortcut after successful registration")
        rejectedShortcut = original
        do {
            try shortcutHistory.undo()
            try fail("Undo should report an occupied shortcut")
        } catch RegistrationError.occupied {}
        try expect(shortcutPreferences.settingsShortcut == replacement && SharedDriverSettings.shortcut(in: defaults) == replacement,
               "A failed undo preserves the registered shortcut and its saved value")
        rejectedShortcut = nil
        try shortcutHistory.undo()
        try expect(SharedDriverSettings.shortcut(in: defaults) == original, "Allow retrying the undo after registration becomes available")
    }
}

func testCorruptPreferencesFallBackToDefaults() throws {
    try withIsolatedDefaults { defaults in
        let invalidData = Data("invalid JSON".utf8)
        defaults.set(invalidData, forKey: SharedDriverSettings.shortcutKey)
        defaults.set(invalidData, forKey: SharedDriverSettings.mappingsKey)
        try expect(SharedDriverSettings.shortcut(in: defaults) == SharedDriverSettings.defaultShortcut, "Fall back from a corrupt shortcut")
        try expect(SharedDriverSettings.mappings(in: defaults) == MappingSettings(), "Fall back from corrupt mappings")
    }
}

func testMenuBarVisibilityCallbackAndHistory() throws {
    try withIsolatedDefaults { defaults in
        let history = SettingsHistory()
        let preferences = AppPreferences(defaults: defaults, history: history)
        var updates: [MenuBarVisibility] = []
        preferences.onMenuBarVisibilityChanged = { updates.append($0) }

        preferences.setMenuBarVisibility(.never)
        preferences.setMenuBarVisibility(.never)
        try expectEqual(updates, [.never], "A no-op does not send a duplicate menu bar request")
        try expectEqual(AppPreferences(defaults: defaults).menuBarVisibility, .never, "Reload the edited visibility")
        try history.undo()
        try expect(preferences.menuBarVisibility == .whenConnected && updates == [.never, .whenConnected],
                   "Undo restores contextual visibility and notifies the driver")
        try history.redo()
        try expect(updates == [.never, .whenConnected, .never] && !preferences.showsProfileSwitchOverlay,
                   "Redo sends visibility without affecting the profile overlay")
    }
}

func testMenuBarVisibilityMigrationAndConnectionPolicy() throws {
    try withIsolatedDefaults { defaults in
        func expectVisibility(_ visibility: MenuBarVisibility, _ message: String) throws {
            try expectEqual(SharedDriverSettings.menuBarVisibility(in: defaults), visibility, message)
        }
        try expectVisibility(.whenConnected, "Default to showing the icon only when connected")
        defaults.set(true, forKey: "ShowsMenuBarIcon")
        try expectVisibility(.whenConnected, "The old enabled setting does not opt in to Always")
        defaults.set(false, forKey: "ShowsMenuBarIcon")
        try expectVisibility(.never, "Keep the older explicit off setting")
        defaults.set(false, forKey: "AlwaysShowMenuBarIcon")
        try expectVisibility(.whenConnected, "The newer switch off setting takes precedence over the older off setting")
        defaults.set(true, forKey: "AlwaysShowMenuBarIcon")
        try expectVisibility(.always, "Keep the newer switch on setting")
        defaults.set(MenuBarVisibility.never.rawValue, forKey: SharedDriverSettings.menuBarVisibilityKey)
        try expectVisibility(.never, "The current selection takes precedence over both earlier settings")
        defaults.set("unrecognized", forKey: SharedDriverSettings.menuBarVisibilityKey)
        try expectVisibility(.whenConnected, "An unknown current value uses the default")
    }

    try expectEqual(MenuBarVisibility.allCases.filter { $0.showsIcon(hasConnectedDevice: false) }, [.always],
                    "Display the icon with no devices only in Always mode")
    try expectEqual(MenuBarVisibility.allCases.filter { $0.showsIcon(hasConnectedDevice: true) }, [.whenConnected, .always],
                    "Display the icon with a connected device except in Never mode")
}

func testEditorPreferencesPersistIndependently() throws {
    try withIsolatedDefaults { defaults in
        defaults.set(true, forKey: "ShowsMappingsAsList")
        try expect(AppPreferences(defaults: defaults).mappingViewMode == .list, "Retain the saved List view from older versions")
        defaults.removeObject(forKey: "ShowsMappingsAsList")

        defaults.set("notes", forKey: "MappingViewMode")
        try expect(AppPreferences(defaults: defaults).mappingViewMode == .preview, "Migrate a saved Notes view to Preview")
        try expect(defaults.string(forKey: "MappingViewMode") == "preview", "Persist the migrated mode")
        defaults.removeObject(forKey: "MappingViewMode")

        let history = SettingsHistory()
        let preferences = AppPreferences(defaults: defaults, history: history)
        try expect(preferences.hidesDisconnectedDevices, "Hide disconnected devices by default")
        preferences.setAppIconChoice(.expressAlternate)
        preferences.setHidesDisconnectedDevices(false)
        preferences.setHidesProfilesForMissingApps(true)
        preferences.setSidebarWidth(275)
        preferences.setMappingViewMode(.list)
        preferences.setMappingViewMode(.preview)

        let reloaded = AppPreferences(defaults: defaults)
        try expect(reloaded.appIconChoice == .expressAlternate && !reloaded.hidesDisconnectedDevices && reloaded.hidesProfilesForMissingApps,
                   "Keep the explicitly disabled device filter and the enabled profile filter after reopening")
        try expect(reloaded.sidebarWidth == 275 && reloaded.mappingViewMode == .preview, "Reload the layout preferences")

        try history.undo()
        try expect(preferences.mappingViewMode == .list && AppPreferences(defaults: defaults).mappingViewMode == .list,
                   "Undo the Preview view in memory and storage")
        try history.undo()
        try expect(preferences.mappingViewMode == .diagram && preferences.sidebarWidth == 275,
                   "Undo only the most recent layout change")
        try history.undo()
        try expect(preferences.sidebarWidth == 215 && !preferences.hidesDisconnectedDevices,
                   "Undo resizing while keeping the earlier device filter")
    }
}

func testAutomaticIconPrefersConnectedModels() throws {
    let express = ShuttleDevice(id: 1, model: .express)
    let proV1 = ShuttleDevice(id: 2, model: .proV1)
    let proV2 = ShuttleDevice(id: 3, model: .proV2)
    try expect(AppIconChoice.automatic.resolved(for: []) == .proV2, "Use the Pro v2 icon when nothing is connected")
    try expect(AppIconChoice.automatic.resolved(for: [express]) == .express, "Recognize Xpress on its own")
    try expect(AppIconChoice.automatic.resolved(for: [express, proV1]) == .proV1, "Prefer the attached original Pro to Xpress")
    try expect(AppIconChoice.automatic.resolved(for: [proV1, express, proV2]) == .proV2, "Prefer Pro v2 regardless of discovery order")
    try expect(AppIconChoice.expressAlternate.resolved(for: [proV2]) == .expressAlternate, "Honor a manually selected icon")
}

func testAccessibilityOfferIsScopedToAppLaunch() throws {
    try withIsolatedDefaults { defaults in
        defaults.set(true, forKey: "HasOfferedDriverAccessibilitySetup")
        let preferences = AppPreferences(defaults: defaults)
        preferences.presentAccessibilitySetup()
        try expect(preferences.showsAccessibilitySetup && !preferences.hasOfferedAccessibilitySetup,
                   "A queued setup sheet does not count as an offer")

        preferences.recordAccessibilitySetupOffer()
        preferences.showsAccessibilitySetup = false
        try expect(preferences.hasOfferedAccessibilitySetup, "Remember the offer after dismissal during this launch")

        let reloaded = AppPreferences(defaults: defaults)
        try expect(!reloaded.hasOfferedAccessibilitySetup && !reloaded.showsAccessibilitySetup,
                   "A new launch can offer setup after checking the driver permission")
    }
}
