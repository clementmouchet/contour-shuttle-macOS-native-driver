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

The driver picks up the grant while running. If the status still shows access as off after enabling it, choose **Relaunch After Enabling Access**, then click **Done** when access is enabled. Choose **Set Up Later** to keep editing mappings. To resume, use **Set Up…** in the Settings banner or **Driver Settings… → Set Up Accessibility…**.

### Input Monitoring

If macOS requests Input Monitoring for the USB device, enable **Shuttle OSS Driver** under **System Settings → Privacy & Security → Input Monitoring**. Stop the driver in **Driver Settings…**, then reopen Shuttle OSS. [Apple’s Input Monitoring guide](https://support.apple.com/guide/mac-help/mchl4cedafb6/mac)

### Launch at login

**Shuttle OSS Driver** runs in the background in your signed-in session. Choose **Shuttle OSS → Settings…** or press **⌘,** to open Driver Settings and enable **Launch at login**. If approval is pending, click **Review Login Items…** and look for Shuttle OSS under **System Settings → General → Login Items & Extensions**. [Apple’s Login Items & Extensions guide](https://support.apple.com/en-gb/guide/mac-help/mtusr003/mac)

Closing the Settings window or quitting Settings leaves the driver running. In **Driver Settings…**, set **Show menu bar icon** to **When Connected**, **Always**, or **Never**. **When Connected** is the default and shows the icon while at least one Shuttle is connected. Reopen Settings from the menu bar when visible, from Finder, or with **Control–Option–Command–S**. To change the shortcut or stop the driver, open **Driver Settings…**.

### Dock and Finder icons

Use **Appearance → Dock icon** to choose an icon for the Settings app or select **Match Connected Devices**. Automatic selection prefers ShuttlePRO v2, then ShuttlePRO v1, then the standard ShuttleXpress icon. Choose **ShuttleXpress (Alternate)** for a close-up of the Xpress wheel. The menu bar uses the same symbol for ShuttlePRO v1 and ShuttleXpress. Finder displays the packaged Pro v2 icon.

## Use the app

Choose **Help → Shuttle OSS Help** from the macOS menu bar to open this guide offline.

The screenshots use sample devices and application profiles.

![ShuttlePRO v2 in Diagram view. Button 3 is selected on the device, and its keyboard shortcut is open in the inspector.](images/pro-v2-mapping.png)

### Map a control

1. Select your model under **Devices**. Use **Device Filters → Hide Disconnected Devices** to show detected models. Pick **All Applications** to edit fallback mappings, or select an app profile.
2. Use **Diagram** to click a physical control or **List** to select a row and see its assignment and description. Use **Left** or **Right** in the **Jog** row, or choose **Jog Counterclockwise** or **Jog Clockwise** from the inspector’s **Control** menu. Moving the physical controls highlights activity in Settings, and the last active app appears below the connection status.
3. Choose an **Action** and fill in its options. For **Keyboard Shortcut**, toggle the modifiers and choose a special key from the keyboard menu. To record a whole chord, click the key display or **Record Shortcut…** and press the combination. For **Open Application**, use **Choose…** to pick an app. Select **Unassigned** to clear a mapping.
4. Bring the target app to the front and try the control. On a new setup, **Jog Counterclockwise** scrolls up one line per detent and **Jog Clockwise** scrolls down. Turn the outer shuttle ring counterclockwise to scroll up continuously or clockwise to scroll down. Turning farther from Center increases the speed. Turn back toward Center to slow down, or release the ring to stop. Buttons start unassigned.

Choose **Preview** to see button assignments beside the device diagram and scroll through the wheel and combination assignments below it. Button labels show their descriptions when available. Operate a connected Shuttle to highlight its active controls and scroll their rows into view. Select a wheel or combination mapping to highlight its controls on the diagram.

Choose **Edit → Undo** or press **⌘Z** to revert a saved change. Choose **Edit → Redo** or press **⇧⌘Z** to reapply it. Shuttle OSS keeps the most recent 100 changes until you quit Settings. An import or saved macro edit counts as one change.

![ShuttleXpress in List view with a shortcut selected. The inspector shows the key, modifier toggles, and repetition options.](images/xpress-shortcuts.png)

### Map the shuttle ring

Click a numbered position on the horizontal track to map what happens when the ring reaches that position. For supported controls and actions, the **Repetition** menu offers a single activation, preset repeat rates, or a custom interval. Keyboard shortcuts can also keep the key held until you release the control.

**Center** runs its action once when the outer ring returns from either side. Assign it in the profile your target app uses for that device. Bring the target app to the front, turn the ring away from center, and let it spring back. Use **Left 1 → Center** or **Right 1 → Center** for a side-specific action.

For **Scroll** actions on a position away from center, choose **Repetition → Smooth Scroll** to control continuous scroll speed with the ring. Choose **Shuttle Zone Interval** for discrete scroll steps at the position’s default interval.

Click an arrow between two positions to map a transition. The right arrow selects clockwise movement. The left arrow selects counterclockwise movement. Find **Clockwise Transitions** and **Counterclockwise Transitions** in the **Control** menu. Select a transition and use **From** and **To** to choose any distinct positions, including **Center**. A transition between nonadjacent positions fires when two consecutive device reports match those endpoints.

![The shuttle transition from position 2 to position 3 is selected on the track. The inspector shows the From and To controls.](images/shuttle-transitions.png)

### Create and switch profiles

The sidebar shows **All Applications** first, then groups profiles A–Z by name. Names that begin with a number or fall outside A–Z appear under **#**.

Click **+** next to **Profiles**. Select a running app, use **Choose Application…**, or choose **New Manual Profile…**. Choose **Blank Preset** or **Inherit All Applications**. Application profiles take the app’s name. Enter a name for a manual profile. Inheriting copies the current button and wheel mappings and inherits shared combinations. Select the same app again to create another profile for it. The driver loads the app’s automatic profile when the app comes to the front. The menu bar menu shows each connected device and its active profile.

To use a manual profile, open the **Shuttle OSS** menu bar icon, open the connected device’s submenu, then choose a profile under **Manual Profiles**. The selection stays active as you switch apps. Choose **Resume Automatic Selection** in the same submenu to follow the frontmost app again.

When the active app has more than one profile for a connected Shuttle, open the **Shuttle OSS** menu bar icon, then open that device’s submenu and choose a profile. A checkmark shows the current choice. This switch applies to that device for the current app, and automatic selection resumes when you switch apps.

Drag the sidebar divider to make room for longer names. To assign a profile’s existing mappings to another app, right-click it and choose **Rebind to Application**. Use **Profile Filters → Hide Profiles for Missing Apps** to hide profiles whose apps macOS cannot find. Manual profiles stay visible.

Shift-click to select a range of profiles, or Command-click to add or remove individual profiles from the selection. Press **Command–Delete** to delete the selection. For a multi-profile selection, right-click a selected row and choose **Delete Selected Profiles**. **Command–Z** restores the deleted profiles together.

To start with an existing profile’s mappings, right-click it and choose **Duplicate Profile**. When an app has several profiles, right-click the one you want to use on activation and choose **Set as Automatic Default**. A star identifies the automatic default. If it has no mappings for the connected model, the driver uses the first matching profile with mappings for that model.

Bind a control to **Switch Profile**, then choose the next or previous profile for the current app, a named profile, or **Automatic Selection** to return to the automatic default. A switch applies to the device that triggered it and lasts until the frontmost app changes. To cycle with a single button, assign that button to **Switch Profile → Next for Current App** in every profile in the cycle.

Enable **Show profile switch overlay** under **Driver Settings… → Profile Switching** to briefly show the new profile when you switch within the current app. The overlay dismisses automatically and stays out of Notification Center.

### Combine device controls

Select **All Applications** or a profile, choose your Shuttle model, and open **Combinations…** in the mapping inspector. The diagram offers buttons **1–5** on the ShuttleXpress, **1–13** on the ShuttlePRO v1, and **1–15** on the ShuttlePRO v2. Choose buttons on one device and at most one wheel input, then assign a shortcut, macro, or another action. Profiles can inherit, override, or disable combinations from **All Applications**.

| Model | Buttons only | Buttons + wheel | Total assignable combinations |
| --- | ---: | ---: | ---: |
| ShuttleXpress | 26 | 7,037 | **7,063** |
| ShuttlePRO v1 | 8,178 | 1,859,357 | **1,867,535** |
| ShuttlePRO v2 | 32,752 | 7,438,109 | **7,470,861** |

The button-only column counts sets of two or more buttons once, regardless of press order. Each nonempty button set can also pair with one of 227 wheel inputs. These include two jog directions, 15 ring zones including Center, and 210 directed transitions. Each transition starts in one of 15 positions and ends in one of the 14 others. The totals describe what Settings can assign. Whether you can trigger a given combination depends on the simultaneous inputs your Shuttle reports.

For the wheel examples, hold **Button 1** on ShuttleXpress, **Button 10** on ShuttlePRO v1, or **Button 14** on ShuttlePRO v2 with your thumb. Move the wheel with your index or middle finger. In the corresponding app profile, choose **Keyboard Shortcut** for each action.

| Combination | One-handed example |
| --- | --- |
| Two or more buttons | Press adjacent **Button 1 + Button 2** to add a marker (`M`) in Premiere Pro. Either button can go down first. |
| One or more held buttons + an inner jog turn | In Lightroom Classic, hold the thumb button and jog counterclockwise for the previous Filmstrip photo (`Left Arrow`) or clockwise for the next photo (`Right Arrow`). Save each direction as its own combination. |
| One or more held buttons + an outer-ring zone | In Lightroom Classic, assign `Right Arrow` to the thumb button + **Right 1** combination and set **Repetition** to **5 per second**. Hold both to browse the Filmstrip. Move the ring out of the zone or lift your thumb to stop. |
| One or more held buttons + a directed outer-ring transition | In Premiere Pro, map the thumb button with **Center → Right 1** to play forward (`L`) and with **Right 1 → Center** to stop (`K`). Keep the thumb button held as you let the ring return to center. |

Adobe’s default shortcuts are listed in the [Premiere Pro shortcut reference](https://helpx.adobe.com/premiere/desktop/get-started/keyboard-shortcuts/default-keyboard-shortcuts.html), [Premiere Pro playback guide](https://helpx.adobe.com/premiere/desktop/render-and-export/render-sequences-for-playback/play-active-sequence-in-program-monitor.html), and [Lightroom Classic shortcut reference](https://helpx.adobe.com/lightroom-classic/desktop/introduction-to-lightroom-classic/keyboard-shortcuts.html).

In an After Effects profile, use the same thumb-and-jog gesture with `Page Up` counterclockwise and `Page Down` clockwise to step one frame at a time. [Adobe’s After Effects preview guide](https://helpx.adobe.com/after-effects/desktop/view-and-preview/preview-video-and-audio/previewing.html)

To record from a connected device, choose **Record Combination…**. Hold the buttons together and release one, or turn the jog wheel while holding them. For the outer ring, set **Record Ring As** to **Ring Zone** or **Ring Transition**. Move the ring while holding the buttons, then release a button at the destination. You can refine the selection on the diagram or with the position pickers.

The held buttons must match the saved set. Holding an extra button requires a separate mapping for the larger set. A matching combination takes priority over the standalone action for that input. A participating button’s standalone action waits for release, so a hold or repeat mapping sends one press.

When the ring jumps several positions in one report, the driver uses a matching transition for the reported start and end positions. If there is no direct match, it checks the crossed adjacent transitions in order. A transition combination can run alongside a separate action for the destination zone. Save a **Shuttle OSS Backup** to carry combinations to another Mac.

### Use macros

Open **Macros…** to inspect imported macros or create one with **+**. Use **Add Step** to build a sequence and set a delay for each step as needed. If you add multiple groups, successive activations cycle through those groups. Click **Done**, then choose **Run Macro** for a control and select the macro.

If a device disconnects, plug it back in. If the app reports a USB open error, close any other software using the device and click **Reconnect devices**.

### Use system controls

Choose **System Control → Windows and Desktop** for **Switch Space Left** or **Switch Space Right**. These actions use Control–Left Arrow and Control–Right Arrow. Enable **Move left a space** and **Move right a space** in **System Settings → Keyboard → Keyboard Shortcuts → Mission Control** if needed. [Apple’s Spaces guide](https://support.apple.com/en-sg/guide/mac-help/-mh14112/mac)

Use **Window Tiling** to fill, center, tile, arrange, or restore windows. **System Tools** includes Spotlight, Control Center, and screenshots. **Accessibility** includes keyboard focus and input source switching. The shortcut-based actions use macOS’s standard bindings. [Apple’s keyboard shortcuts](https://support.apple.com/en-us/102650)

**Switch User** opens macOS user selection where available and keeps your current session running.

**Log Out**, **Restart**, and **Shut Down** use macOS confirmation dialogs. macOS may also ask for Automation permission the first time the driver requests restart or shutdown. **Energy Mode Settings…** opens Battery or Energy settings, where you can choose from the modes your Mac supports. [Apple’s Power Modes guide](https://support.apple.com/en-us/101613)

## Draft with Apple Intelligence

On an Apple silicon Mac running macOS 26 or later, turn on Apple Intelligence in System Settings. Shuttle OSS uses the on-device model for preset drafting. [Apple Intelligence requirements](https://support.apple.com/en-us/121115)

1. Select a profile and open **Preview**. Use the sparkle button to show the Agents and Apple Intelligence sidebar. **Settings Files → Agents and Apple Intelligence…** opens the same sidebar.
2. Use **Shuttle Models** to select one or more devices. The model in Preview is selected initially. Keep the selected profile or choose **New Profile**, then set **Start With** to **Blank Preset** or **Inherit All Applications**. Use **Choose Application…** to link the new preset and name it after the app, or enter a name for a manual profile.
3. Describe the changes and click **Send**. You can select an example in the empty chat to fill in the message field, then edit it before sending. You can also click a control in Preview and refer to it in your request. Name the app command, such as “Split Layer,” or supply the keys you want.
4. Follow the activity as the assistant checks requested shortcuts and prepares the draft. Expand **Drafting steps** above a reply to see what ran. Refine the draft in the same chat. To change a single model, name it in your reply.
5. Switch between models in the main sidebar to inspect their proposed mappings. Choose **Apply Draft** to save the changes together or **Discard Draft** to return to the saved mappings. Use **Start Over** to choose a different set of models.

When you ask for the same binding across models, the assistant uses matching positions around the wheel. For example, the left-side button is 1 on ShuttleXpress, 5 on ShuttlePRO v1, and 14 on ShuttlePRO v2. Name each model and button number when you want a different placement.

Shortcut lookup checks the selected app's live menus when the app is running and the driver has Accessibility access. It can also read the app's bundled Help. Preview shows the source beside the proposed binding. When multiple shortcuts match, specify the command or context you want.

Ask “What shortcuts does this app have?” to see verified commands before drafting. You can name a command or refer to its option number, such as “Option 2 on Button 3.” Shuttle OSS checks the shortcut again before preparing the draft. To update a selected control while keeping its description, ask “F7 on that selected button instead. Keep the label.”

When you already know the keys, give the control and shortcut directly, such as “Map Button 3 to Command+K.” These assignments skip app lookup. Copy, move, and swap preserve the existing action, note, and compatible repeat settings. For example, “Swap Button 2 and Button 4” uses the bindings in the current draft. If the control or action is unclear, the assistant asks for the missing detail before proposing a change.

<a name="agent-edit-setup"></a>

## Apply approved preset edits

Shuttle OSS bundles the `shuttle-oss-agent` command. Use it to copy or rename saved presets and change button, jog, shuttle ring, and combination bindings. You can review and approve a batch in an Agent Client Protocol (ACP) client, or prepare and apply it with the local command.

For ACP drafting, enable Apple Intelligence on an eligible Apple silicon Mac running macOS 26 or later. The local command accepts JSON batches on macOS 15 or later. The examples assume Shuttle OSS is installed in `/Applications`. If you installed it elsewhere, use the full path to `Contents/MacOS/shuttle-oss-agent` inside that copy. [Apple Intelligence requirements](https://support.apple.com/en-us/121115)

Choose your client. [JetBrains AI Chat](#agent-jetbrains) · [Zed](#agent-zed) · [Local Codex or Claude Code](#agent-local-command)

### JetBrains AI Chat {#agent-jetbrains}

1. In the **AI Chat** tool window, open the agents menu and choose **Add Custom Agent**. This opens `~/.jetbrains/acp.json`. [JetBrains custom agent setup](https://www.jetbrains.com/help/ai-assistant/acp.html#add-a-custom-agent)
2. For an empty file, paste the configuration below. In an existing configuration, add the **Shuttle OSS** entry to `agent_servers` or add the whole `agent_servers` object if needed.

    ```json
    {
      "agent_servers": {
        "Shuttle OSS": {
          "command": "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-agent",
          "args": ["acp"]
        }
      }
    }
    ```

3. Save the file, select **Shuttle OSS** in AI Chat, and send an edit request. Follow the review steps below.

### Zed {#agent-zed}

1. In a local project, open **Agent Settings → External Agents → Add Agent → Add Custom Agent**. Zed opens the settings file. [Zed custom agent setup](https://zed.dev/docs/ai/external-agents#custom-agents)
2. Replace the placeholder agent entry inside `agent_servers` with **Shuttle OSS**, using the fields below. Keep your other settings and save the file.

    ```json
    {
      "agent_servers": {
        "Shuttle OSS": {
          "type": "custom",
          "command": "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-agent",
          "args": ["acp"]
        }
      }
    }
    ```

3. Use the agent selector in the **Agent Panel** to start a new thread with **Shuttle OSS**. Follow the review steps below.

### Review and approve in ACP {#agent-review}

1. Name an existing preset and describe the intended edit. For example, ask “In my Firefox preset, set Pro v2 Button 14 to Command+L and label it Focus Address Bar.” For edits across devices, name the models or ask for the equivalent control on all models.
2. Follow progress in the client as Shuttle OSS drafts and reviews the changes. Verify the before-and-after list, including the profile and device for each change.
3. Choose **Apply once** if the review is correct. Approval follows your client's permission settings. If the affected settings changed while you reviewed the batch, check the revised review before approving again. [ACP permission requests](https://agentclientprotocol.com/protocol/v1/tool-calls#requesting-permission)

To build a new variant, ask “Make a copy of my calibre preset for library and book browsing.” The agent uses the same preset and shortcut search as the MCP tools. Review the new profile and its proposed bindings together. The copy uses the source's app association, and the source remains available with its existing bindings.

### Local Codex or Claude Code {#agent-local-command}

1. Start a local session on the Mac that has Shuttle OSS installed. In the ChatGPT desktop app, choose **Codex** and **Local**. In Claude Desktop, open the **Code** tab and choose a **Local** environment. The flow also works with their command-line clients. [Codex environments](https://learn.chatgpt.com/docs/environments/modes) · [Claude Code desktop environments](https://code.claude.com/docs/en/desktop#environment-configuration)
2. Find the existing preset's ID with the MCP `list_presets` tool. You can also export the current profile as a Shuttle OSS Backup and read its `id` under `mappings.profiles`. Ask the assistant to save the requested edits as `changes.json`. Replace the sample ID with the ID from your preset.

    ```json
    {
      "version": 1,
      "operations": [
        {
          "kind": "renameProfile",
          "profileID": "org.mozilla.firefox",
          "name": "Firefox Browser"
        },
        {
          "kind": "binding",
          "profileID": "org.mozilla.firefox",
          "model": "proV2",
          "trigger": "button-14",
          "action": "shortcut",
          "value": "Command+L",
          "note": "Focus Address Bar"
        }
      ]
    }
    ```

    Add one binding operation per device using `express`, `proV1`, or `proV2` as the model. The `jog-left` control is the counterclockwise jog. The `14|jog-right` combination holds Button 14 while turning the jog clockwise. For `copy`, `move`, and `swap`, put the source control ID in `value` and the destination in `trigger`.

    To duplicate a preset, use `"kind": "duplicateProfile"` with the source `profileID`, a `name` for the copy, and a new UUID string in `newProfileID`. Use that UUID as the `profileID` in any bindings you want to change on the copy in the same batch.

3. Ask the assistant to run this command and show the review. The JSON output includes the review `id` and the before-and-after rows.

    ```sh
    '/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-agent' prepare changes.json
    ```

4. When the review is correct, ask the assistant to run `apply` with the returned `id`. The local session's command permissions apply. To abandon a review, run `discard` with the same ID. If the settings have changed or the review is no longer staged, run `prepare` again and check the new review.

    ```sh
    '/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-agent' apply 'REVIEW-ID'
    ```

### Undo a batch {#agent-undo}

Open Shuttle OSS Settings and choose **Edit → Undo Approved Preset Edits** when it is the next Undo action. All changes in the approved batch revert together. Approved edits can be undone after restarting Shuttle OSS. If a later change conflicts with the batch, Shuttle OSS stops Undo before reverting any of it.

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

1. Open the file in Finder with Shuttle OSS to see its import review. If Finder uses another app for that extension, choose **Open With → Shuttle OSS**. You can also select the file from **Settings Files → Import Settings**. The preview names the detected format.
2. Choose **Import Everything** for the full file. To import a subset, check the profiles you want and click **Import Selected**. Their referenced macros are included. Use **Include All Applications mappings** to bring in the fallback mappings from the file as well.
3. If **Replace existing settings?** appears, review the matching device mappings or macros that will be replaced and any changes to a profile’s target app. Choose **Import** or **Cancel**. The import merges supported settings and keeps other profiles.
4. Review the import summary. Check reported skipped or simplified actions and test the imported profiles in their target apps. If an imported **Open Application** action points to a different path on your Mac, choose the local app in its mapping.

Import a full v5 export before a preferred v4 profile for the same app. Make a native backup of any mappings you want to keep.

![Contour Design Multimedia import preview with two profiles selected.](images/import-profiles.png)

### Import a Ulanzi Studio preset

1. Export a single-layout D100H preset as an `.ulanziDeckProfile` or `.zip` file. [Ulanzi Studio preset instructions](https://bbs.ulanzistudio.com/thread-159-1-1.html)
2. In Shuttle OSS, choose **Settings Files → Import Settings → Ulanzi Studio Preset…**. Pick a Shuttle model and click either device diagram or a mapping row to see the source and destination together. Review the skipped actions before importing. For an app-specific profile, open **Manual Profile → Choose Application…** before importing.
3. Choose **Import Profile**. This adds a profile for the selected model and its referenced macros in one undoable edit.

The top three D100H buttons map across the upper button area of the Shuttle. On ShuttleXpress, the outer buttons take the lower D100H side actions, or the corresponding upper side actions when the lower ones are empty. If a side has both actions, select the one to keep in the preview. The center button can take **Dial Click** when the D100H top-middle button is unassigned. ShuttlePRO v1 and v2 have space for both side pairs, and **Dial Click** maps to a button just above the jog wheel.

**Turn Counterclockwise** and **Turn Clockwise** map to **Jog Counterclockwise** and **Jog Clockwise** on the inner wheel. **Press and Turn Counterclockwise** and **Press and Turn Clockwise** fire once when the outer ring moves from Center to Left 1 or Right 1, respectively. The preview reports actions that do not fit, including D100H double presses, long presses, button-and-turn gestures, and unsupported plug-in actions. Review character shortcuts if you use a non-US keyboard layout.

<a name="mcp-setup"></a>

## Connect an MCP harness

The Shuttle OSS app includes the MCP server and the `shuttle-presets` Agent Skill. The server runs on the same Mac as the assistant's local session. The installed copy of Shuttle OSS has everything it needs to run the server.

The `lookup_app_shortcuts` tool takes a command query and either a preset ID (`profile_id` from `list_presets`) or an app bundle ID (`bundle_id`). It returns native shortcut fields with their sources. For example, send `{"bundle_id":"com.adobe.AfterEffects.application","query":"Split Layer"}`.

Use `search_app_shortcuts` to find commands for a workflow. Supply a preset or app ID and one to eight `terms`. For example, send `{"bundle_id":"net.kovidgoyal.calibre","terms":["view","book details","cover grid"]}` to find browsing commands and their shortcut sources.

Both tools check live menus and bundled Help. The `documentation_urls` field lists Help, documentation, support, or website URLs declared by the installed app, even when no local shortcuts match. The harness decides whether to open those links or use its own research tools to find the publisher's shortcut guide.

The `edit_proposal` section from `describe_preset_schema` describes the JSON accepted by the local command and includes an example that duplicates a preset and edits a binding on the copy. Prepare the proposal and review its changes before applying it. [Local command setup](#agent-local-command)

When creating a new preset, the bundled skill asks you to choose a starting point if you haven’t already specified one. The `get_preset_starting_point` tool returns the native starting maps for `blank` or `all_applications`.

1. In Shuttle OSS, choose **Help → Copy MCP Configuration**. Paste it into a plain-text note if you need to see the `command` value. The examples below assume you installed the app in `/Applications`. Use the copied path if your app is elsewhere, and update the client configuration if you move it.
2. Choose **Help → Show Preset Skill in Finder**. When a step asks you to copy the skill, copy the whole `shuttle-presets` folder so that it contains both `SKILL.md` and `references`. In Finder, use **Go → Go to Folder** (Shift–Command–G) to open a destination that begins with `~`.

Choose your client. [Claude Desktop](#mcp-claude-desktop) · [Claude Code](#mcp-claude-code) · [Codex](#mcp-codex) · [VS Code with GitHub Copilot](#mcp-copilot) · [Grok Build (Cursor)](#mcp-cursor)

### Claude Desktop {#mcp-claude-desktop}

1. Open Claude Desktop. If your version shows **Settings → Developer → Edit Config**, use it to open the configuration file. You can also open it in TextEdit with these commands in macOS Terminal.

    ```sh
    mkdir -p "$HOME/Library/Application Support/Claude"
    touch "$HOME/Library/Application Support/Claude/claude_desktop_config.json"
    open -e "$HOME/Library/Application Support/Claude/claude_desktop_config.json"
    ```

2. For an empty file or `{}`, paste the full JSON copied from Shuttle OSS. If the file already has an `mcpServers` object, add the `shuttle-oss` entry inside it. If the file has other settings only, add the copied `mcpServers` object alongside them.
3. Save the file, quit Claude Desktop with Command–Q, and reopen it. In a new desktop chat, open **+ → Connectors** and look for `shuttle-oss`. [Claude Desktop connection check](https://support.claude.com/en/articles/10949351-getting-started-with-local-mcp-servers-on-claude-desktop) · [Local configuration file](https://modelcontextprotocol.io/docs/develop/connect-local-servers)
4. Copy the revealed skill folder to Downloads. In Finder, right-click that copy and choose **Compress “shuttle-presets”**. In Claude, go to **Customize → Skills → + → Create skill → Upload a skill**. Upload the ZIP and enable the skill. If Skills is hidden, check that code execution and file creation are enabled in **Settings → Capabilities**. [Claude skill installation](https://support.claude.com/en/articles/12512180-use-skills-in-claude)

### Claude Code {#mcp-claude-code}

1. In Terminal, register the helper and create the personal skill directory.

    ```sh
    claude mcp add --transport stdio --scope user shuttle-oss -- \
      '/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp'
    mkdir -p ~/.claude/skills
    ```

2. In Finder, copy the skill folder into `~/.claude/skills/`. Open a new local Claude Code session. Run `/mcp` to check that `shuttle-oss` is connected, then start your preset request with `/shuttle-presets`. [Claude Code MCP setup](https://code.claude.com/docs/en/mcp) · [Claude Code skill locations](https://code.claude.com/docs/en/skills)

### Codex {#mcp-codex}

1. In the ChatGPT desktop app, open **Settings → MCP servers → Add server**. Set the name to `shuttle-oss`, choose **STDIO**, and paste the executable path from `command` into the command field. Leave arguments empty. Save and select **Restart**. If you use Codex CLI, run this command in Terminal to register the server instead. [OpenAI MCP setup](https://learn.chatgpt.com/docs/extend/mcp?surface=cli)

    ```sh
    codex mcp add shuttle-oss -- \
      '/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp'
    ```

2. Run `mkdir -p ~/.agents/skills` in Terminal if needed. In Finder, copy the skill folder into `~/.agents/skills/`.
3. Open a new local Codex session and use `/mcp` to check the connection. Select `shuttle-presets` by typing `@` in the desktop composer or `$` in the CLI. [OpenAI skill locations and invocation](https://learn.chatgpt.com/docs/build-skills)

### VS Code with GitHub Copilot {#mcp-copilot}

1. Sign in to GitHub Copilot, open a local folder in VS Code, and select **Copilot** in Chat's **Session Target** menu. You can create an empty folder to work on presets.
2. Open the Command Palette (Shift–Command–P) and run **MCP: Add Server**. Choose **Command (stdio)** and enter the executable path in double quotes so that spaces in the path stay together.

    ```text
    "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp"
    ```

3. Enter `shuttle-oss` as the server ID. Choose **Global → Copilot Global**. Review the trust prompt and approve the server if it shows the Shuttle OSS command you entered. [VS Code MCP setup](https://code.visualstudio.com/docs/agent-customization/mcp-servers#add-a-server-by-url-or-command)
4. Run `mkdir -p ~/.copilot/skills` in Terminal if needed. In Finder, copy the skill folder into `~/.copilot/skills/`. Open a fresh Copilot chat and select `/shuttle-presets` for your preset request. [Copilot skill setup](https://code.visualstudio.com/docs/agent-customization/agent-skills)

### Grok Build (formerly Cursor) {#mcp-cursor}

1. In Terminal, open the global MCP configuration file in TextEdit.

    ```sh
    mkdir -p ~/.cursor/skills
    touch ~/.cursor/mcp.json
    open -e ~/.cursor/mcp.json
    ```

2. Use the JSON below for an empty file. If the file already has an `mcpServers` object, add the `shuttle-oss` entry inside it. Use the command path copied from Shuttle OSS and save the file.

    ```json
    {
      "mcpServers": {
        "shuttle-oss": {
          "type": "stdio",
          "command": "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp"
        }
      }
    }
    ```

3. In Finder, copy the skill folder into `~/.cursor/skills/`. Quit and reopen Grok Build, then check that `shuttle-oss` is enabled under **Customize**. Start a local Agent chat and type `/` to select `shuttle-presets`. [Grok Build MCP setup](https://docs.grok.com/build/agents-window/mcp) · [Grok Build skill setup](https://docs.grok.com/build/agents-window/skills)

### Test the connection and make a preset {#mcp-try-a-preset}

1. Ask your assistant “Use the Shuttle OSS tools to list my saved presets and show which wheel combinations I can map on ShuttlePRO v2.” Look for calls to `list_presets` and `describe_preset_schema`.
2. Try a specific request, such as “Create a ShuttlePRO v2 preset for Affinity. Make the shuttle ring scroll vertically. While I hold Button 14, make it scroll horizontally. Save it as a `.contourshuttle` file.”
3. Save or download the file to your Mac. In Finder, select it and press Option–Command–C to copy its absolute path. Give that path to the assistant and ask it to run `validate_backup` and `preview_import`.
4. Review the preview, then use **Settings Files → Import Settings → Shuttle OSS Backup** in Shuttle OSS when you're ready to apply the preset.

For another local client, add a stdio server named `shuttle-oss` using the copied command path and leave its arguments empty. Use the client's skill loader or provide the two bundled Markdown files as instructions.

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
