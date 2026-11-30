# Shuttle OSS User Guide

> Shuttle OSS[^oss] is an independent, unofficial driver for hardware manufactured by [Contour Design](https://www.contourdesign.eu/).
> The author of this project is not affiliated with Contour Design.
> The software is provided **as is**, without warranty of any kind, under the MIT License.

## Requirements

- An Apple silicon or Intel Mac running macOS 15 Sequoia or later.
- A USB-connected **ShuttleXpress**, **ShuttlePRO v2**, or **ShuttlePRO v1** from Contour Design. The app keeps separate mappings for each model.
- Accessibility access for **Shuttle OSS Driver** to send keystrokes, text, mouse events, and system controls. You can configure mappings and view device activity before granting access.

**ShuttleXpress** and **ShuttlePRO v2** were tested on Intel and Apple silicon Macs. **ShuttlePRO v1** support is included. Testing with a physical v1 device is pending.

## Install and update

If you use the official Contour driver, export the profiles you want to keep before switching. See **Import from the official driver** for the file formats. Quit the official software, use its uninstaller if supplied, and follow its restart instructions.

1. Choose **Apple menu → About This Mac**. For an Apple **Chip**, download **Shuttle OSS (Apple silicon).dmg**. For an Intel **Processor**, download **Shuttle OSS (Intel).dmg**. If you downloaded a GitHub Actions artifact ZIP, extract it first. [Identify your Mac’s chip](https://support.apple.com/en-us/116943)
2. Open the DMG and drag **Shuttle OSS** onto the **Applications** shortcut. Both builds install the same app and use the same preferences and mappings.
3. Eject the disk image. In Finder, open **Applications**, then open **Shuttle OSS**.
4. Connect your Shuttle and check for **Connected** next to the model in Settings.
5. Grant the permissions described below and test a mapped control with its target app in front.

GitHub Actions builds use an ad hoc signature. If macOS blocks the first launch and you trust the downloaded build, go to **System Settings → Privacy & Security** after attempting to launch it. Use **Open Anyway** and confirm. [Apple’s guide to opening downloaded apps](https://support.apple.com/en-us/102445)

To update Shuttle OSS, quit the driver from the menu bar or stop it in **Driver Settings…**. Quit Settings, follow the same DMG steps, and choose **Replace** when Finder asks. Open Settings once after upgrading from a single-process version to carry forward its login setting. macOS may require fresh Accessibility approval for the bundled driver and after updates to ad hoc builds. [Apple’s code signing requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/)

To replace an older independent **Contour Shuttle** build, turn off its **Launch at login**, quit it, and move that copy to the Trash. Install **Shuttle OSS** and re-enable **Launch at login** if needed. The shared bundle identifier carries over your mappings and preferences.

## Permissions and background use

### Accessibility

Choose **Request Access…** in setup, then open **Accessibility** and turn on **Shuttle OSS Driver**. If the driver is missing, choose **Copy Driver Folder Path** in setup and use **Open Accessibility…**. In the Accessibility list, click **+**, press **Shift–Command–G**, and paste the copied folder path. Select **Shuttle OSS Driver**, click **Open**, then turn it on. [Apple’s Accessibility permissions guide](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac)

The driver picks up the grant while running. If the status still shows access as off after enabling it, use **Relaunch After Enabling Access**. **Set Up Later** defers setup, and **Set Up Accessibility…** in Settings resumes it.

### Input Monitoring

If macOS requests Input Monitoring for the USB device, enable **Shuttle OSS Driver** under **System Settings → Privacy & Security → Input Monitoring**. Stop the driver in **Driver Settings…**, then reopen Shuttle OSS. [Apple’s Input Monitoring guide](https://support.apple.com/guide/mac-help/mchl4cedafb6/mac)

### Launch at login

**Shuttle OSS Driver** runs in the background in your signed-in session. Choose **Shuttle OSS → Settings…** or press **⌘,** to open Driver Settings and enable **Launch at login**. If approval is pending, click **Review Login Items…** and look for Shuttle OSS under **System Settings → General → Login Items & Extensions**. [Apple’s Login Items & Extensions guide](https://support.apple.com/en-gb/guide/mac-help/mtusr003/mac)

Closing the Settings window or quitting Settings leaves the driver running. Reopen Settings from the menu bar, Finder, or with **Control–Option–Command–S**. In **Driver Settings…**, you can hide the menu bar icon or change the shortcut. To stop the driver, use **Stop Driver** there or quit from the menu bar.

### Dock and Finder icons

Use **Appearance → Dock icon** to choose an icon for the Settings app or select **Match Connected Devices**. Automatic selection prefers ShuttlePRO v2, then ShuttlePRO v1, then the standard ShuttleXpress icon. Choose **ShuttleXpress (Alternate)** for a close-up of the Xpress wheel. The menu bar uses the same symbol for ShuttlePRO v1 and ShuttleXpress. Finder displays the packaged Pro v2 icon.

## Use the app

Choose **Help → Shuttle OSS Help** from the macOS menu bar to open this guide offline.

The screenshots use sample devices and application profiles.

![ShuttlePRO v2 in Diagram view. Button 3 is selected on the device, and its keyboard shortcut is open in the inspector.](images/pro-v2-mapping.png)

### Map a control

1. Select your model under **Devices**. Use **Device Filters → Hide Disconnected Devices** to show detected models. Pick **All Applications** to edit fallback mappings, or select an app profile.
2. Use **Diagram** to click a physical control or **List** to select a row and see its assignment and description. You can also choose a control from the inspector’s **Control** menu. Moving the physical controls highlights activity in Settings, and the last active app appears below the connection status.
3. Choose an **Action** and fill in its options. For **Keyboard Shortcut**, toggle the modifiers and choose a special key from the keyboard menu. To record a whole chord, click the key display or **Record Shortcut…** and press the combination. For **Open Application**, use **Choose…** to pick an app. Select **Unassigned** to clear a mapping.
4. Bring the target app to the front and try the control. On a new setup, the jog scrolls one line per detent. The shuttle scrolls continuously and speeds up as you turn farther from center. Turn back toward center to slow down, or release the ring to stop. Counterclockwise scrolls up and clockwise scrolls down. Buttons start unassigned.

Choose **Edit → Undo** or press **⌘Z** to revert a saved change. Choose **Edit → Redo** or press **⇧⌘Z** to reapply it. Shuttle OSS keeps the most recent 100 changes until you quit Settings. An import or saved macro edit counts as one change.

![ShuttleXpress in List view with a shortcut selected. The inspector shows the key, modifier toggles, and repetition options.](images/xpress-shortcuts.png)

### Map the shuttle ring

Click a numbered position on the horizontal track to map what happens when the ring reaches that position. For supported controls and actions, the **Repetition** menu offers a single activation, preset repeat rates, or a custom interval. Keyboard shortcuts can also keep the key held until you release the control.

**Center** runs its action once when the outer ring returns from either side. Assign it in the profile your target app uses for that device. Bring the target app to the front, turn the ring away from center, and let it spring back. Use **Left 1 → Center** or **Right 1 → Center** for a side-specific action.

For **Scroll** actions on a position away from center, choose **Repetition → Smooth Scroll** to control continuous scroll speed with the ring. Choose **Shuttle Zone Interval** for discrete scroll steps at the position’s default interval.

Click an arrow between two positions to map a transition. The right arrow selects movement toward the right of the track. The left arrow selects the reverse movement. The **Control** menu groups positions and transitions by direction. Select a transition and use **From** and **To** to choose any distinct positions, including **Center**. A transition between nonadjacent positions fires when two consecutive device reports match those endpoints.

![The shuttle transition from position 2 to position 3 is selected on the track. The inspector shows the From and To controls.](images/shuttle-transitions.png)

### Create and switch profiles

Click **+** next to **Profiles**. Select a running app or use **Choose Application…**. The new profile starts with a copy of **All Applications** for each model. The driver selects the matching profile as you change the active app. The menu bar menu shows each connected device and its active profile.

Drag the sidebar divider to make room for longer names. To assign a profile’s existing mappings to another app, right-click it and choose **Rebind to Application**. Select a profile and press **Command–Delete** to remove it. Use **Profile Filters → Hide Profiles for Missing Apps** to hide profiles whose apps macOS cannot find. Manual profiles stay visible.

To create an alternate set of mappings for the same app, right-click its profile and choose **Duplicate Profile**. Bind a control to **Switch Profile**, then choose the next or previous profile for the current app, a named profile, or **Automatic Selection**. A switch applies to the device that triggered it.

### Use macros

Open **Macros…** to inspect imported macros or create one with **+**. Use **Add Step** to build a sequence and set a delay for each step as needed. If you add multiple groups, successive activations cycle through those groups. Click **Done**, then choose **Run Macro** for a control and select the macro.

If a device disconnects, plug it back in. If the app reports a USB open error, close any other software using the device and click **Reconnect devices**.

### Use system controls

Choose **System Control** to browse **Audio**, **Media**, **Display**, **Windows and Desktop**, **Session**, and **Power**. Use **Windows and Desktop** for App Exposé, Show Desktop, Mission Control, Notification Center, and Stage Manager. **Switch User** opens macOS user selection where available and keeps your current session running.

**Log Out**, **Restart**, and **Shut Down** use macOS confirmation dialogs. macOS may also ask for Automation permission the first time the driver requests restart or shutdown. **Energy Mode Settings…** opens Battery or Energy settings, where you can choose from the modes your Mac supports. [Apple’s Power Modes guide](https://support.apple.com/en-us/101613)

## Import and export configurations

| Format | File extension | Use |
| :-------------------- | :------------------ | :----------------------------------------- |
| Shuttle OSS Backup | `.contourshuttle` | Back up or transfer mappings and macros from this app. |
| Contour Shuttle (v4) | `.shuttleSettings` | Exchange settings with the official legacy app. |
| Contour Design Multimedia (v5) | `.contourmmcfgm` | Exchange settings with the official current app. |

ShuttlePRO v1 profiles can be imported and exported in the native backup and Contour Shuttle v4 formats. Exporting to v5 skips v1 mappings. Importing v1-specific mappings from official v5 files remains unverified.

### Export or back up configurations

1. In Shuttle OSS Settings, open **Settings Files** in the sidebar.
2. Select **Export All Settings** for all profiles, fallback mappings, and macros. To share a single profile, select it in the sidebar and choose **Export Current Profile**. A single profile export includes its referenced macros.
3. Choose the format and save location. Use **Shuttle OSS Backup** to preserve this app’s mappings. Contour v4 and v5 exports can omit mappings or options that their formats cannot represent. For example, v4 cannot store nonadjacent shuttle transitions. Review any omissions reported after export.

### Import from the official driver

In **Contour Shuttle** (v4), choose **Export Settings…** or **Export All Settings…** in **Settings Management Tools**. [Contour’s v4 manual](https://www.bhphotovideo.com/lit_files/616191.pdf#page=6)

In the official current **Contour Design Multimedia** (v5) app, export a `.contourmmcfgm` configuration. The v4 scroll-wheel mode and v5 continuous scrolling zones import as **Smooth Scroll**.

1. Open **Settings Files → Import Settings**. Choose the source format or **Any Supported Format…**, then select the file. The preview names the detected format.
2. Choose **Import Everything** for the full file. To import a subset, check the profiles you want and click **Import Selected**. Their referenced macros are included. Use **Include All Applications mappings** to bring in the fallback mappings from the file as well.
3. If **Replace existing settings?** appears, review the matching device mappings or macros that will be replaced and any changes to a profile’s target app. Choose **Import** or **Cancel**. The import merges supported settings and keeps other profiles.
4. Review the import summary. Check reported skipped or simplified actions and test the imported profiles in their target apps. If an imported **Open Application** action points to a different path on your Mac, choose the local app in its mapping.

Import a full v5 export before a preferred v4 profile for the same app. Make a native backup of any mappings you want to keep.

![Contour Design Multimedia import preview with two profiles selected.](images/import-profiles.png)

## Uninstall

1. To save your mappings and macros, choose **Settings Files → Export All Settings → Shuttle OSS Backup…** and save the file elsewhere.
2. Open **Driver Settings…** and turn off **Launch at login** if enabled. If an older Shuttle OSS entry remains under **System Settings → General → Login Items & Extensions → Open at Login**, select it and click **−**.
3. Stop the driver from **Driver Settings…** or the menu bar, then quit Settings.
4. In **System Settings → Privacy & Security**, turn off or remove the **Shuttle OSS Driver** entry in **Accessibility** and, if present, **Input Monitoring**. Remove any old **Shuttle OSS** entries there too.
5. In Finder, move **Shuttle OSS** to the Trash from **Applications** or `~/Applications`. [Apple’s uninstall guide](https://support.apple.com/en-ie/102610)

To erase local preferences, profiles, and macros too, quit the app and run this in Terminal. Exported backups stay where you saved them.

```sh
defaults delete io.github.clementmouchet.shuttle-oss
```

[^oss]: OSS stands for **Open Source Software**.
