# Shuttle OSS for macOS

Shuttle OSS[^oss] is a native macOS app and user-space USB driver for Contour Shuttle devices. It uses `SwiftUI`, `AppKit`, `IOKit`, and `Core Graphics` and runs in the signed-in user’s session. Each model has independent mappings, and multiple devices can be connected at once.

> **Independent project.** This is an unofficial driver for hardware manufactured by Contour Design. Clément Mouchet 
> and this project are unaffiliated with Contour Design.
> 
> The names Contour Design, ShuttlePRO, and ShuttleXpress identify compatible hardware. macOS is a trademark of Apple 
> Inc., registered in the U.S. and other countries and regions. Other trademarks belong to their respective owners.
> 
> The software is provided **as is**, without warranty of any kind. The [MIT License](LICENSE) sets out the full terms, including the limitation of liability.

[Project website](https://clementmouchet.github.io/contour-shuttle-macOS-native-driver/) · [Illustrated user guide](docs/UserGuide.md)

- Map every button, each jog direction, all seven shuttle positions on either side, and the transitions between them.
- Assign one action to two or more buttons, or hold buttons while using the jog wheel or shuttle ring. [Control combinations](#control-combinations)
- Send keyboard shortcuts, Unicode text, mouse clicks, scrolling, and [macOS system controls](docs/UserGuide.md#use-system-controls) for switching Spaces, window tiling, screenshots, and media playback. Hold modifier keys with a button or shuttle position, or bind a control to open an application.
- Run imported or custom macros. A macro runs one group of steps on each activation and cycles through multiple groups.
- Assign mappings per application. Switching apps selects that app’s profile automatically. Profile can be renamed, 
  duplicated and re-assigned to another application. Hide inactive profiles from the list.
- See which controls are active on the interactive device drawings. Enable launch at login from Settings.

![Shuttle OSS Settings with the ShuttlePRO v2 diagram, application profiles, and the keyboard shortcut editor for 
Right 2 to Right 3](docs/images/shuttle-transitions.png)

## Device compatibility

| Model | Hardware testing |
| --- | --- |
| ShuttleXpress | Tested on Intel and Apple silicon Macs |
| ShuttlePRO v2 | Tested on Intel and Apple silicon Macs |
| ShuttlePRO v1 | Support included. Testing with a physical device is pending. |

## Control combinations

Open **Combinations…** in the mapping inspector. Select controls on the diagram or record a combination from a connected Shuttle. You can choose from buttons **1–5** on the ShuttleXpress, **1–13** on the ShuttlePRO v1, and **1–15** on the ShuttlePRO v2.

| Model | Buttons only | Buttons + wheel | Total assignable combinations |
| --- | ---: | ---: | ---: |
| ShuttleXpress | 26 | 7,037 | **7,063** |
| ShuttlePRO v1 | 8,178 | 1,859,357 | **1,867,535** |
| ShuttlePRO v2 | 32,752 | 7,438,109 | **7,470,861** |

Button-only combinations use at least two buttons, and press order does not change the count. With one or more buttons held, there are 227 possible wheel inputs per button set. Those are two jog directions, 15 ring zones including Center, and 210 directed ring transitions. The totals describe what you can assign in Settings. A physical combination depends on which simultaneous inputs the device reports.

For the wheel examples, hold **Button 1** on ShuttleXpress, **Button 10** on ShuttlePRO v1, or **Button 14** on ShuttlePRO v2 with your thumb. Move the wheel with your index or middle finger. In the corresponding app profile, choose **Keyboard Shortcut** for each action.

| Combination | One-handed example |
| --- | --- |
| Two or more buttons on the same Shuttle | Press adjacent **Button 1 + Button 2** to add a marker (`M`) in Premiere Pro. |
| One or more held buttons + an inner jog turn | Hold the thumb button and jog counterclockwise (`Left Arrow`) or clockwise (`Right Arrow`) to select the previous or next Filmstrip photo in Lightroom Classic. |
| One or more held buttons + an outer-ring zone | Hold the thumb button and keep the ring at **Right 1** to repeat `Right Arrow` and browse the Filmstrip in Lightroom Classic. |
| One or more held buttons + a directed outer-ring transition | Hold the thumb button and move from **Center → Right 1** to play forward (`L`) in Premiere Pro. Keep the button held and let the ring return to **Center** to stop (`K`). |

Adobe’s default shortcuts are listed in the [Premiere Pro shortcut reference](https://helpx.adobe.com/premiere/desktop/get-started/keyboard-shortcuts/default-keyboard-shortcuts.html), [Premiere Pro playback guide](https://helpx.adobe.com/premiere/desktop/render-and-export/render-sequences-for-playback/play-active-sequence-in-program-monitor.html), and [Lightroom Classic shortcut reference](https://helpx.adobe.com/lightroom-classic/desktop/introduction-to-lightroom-classic/keyboard-shortcuts.html).

The held buttons must match the saved set. Use one wheel input per combination. Profiles can inherit, override, or disable combinations from **All Applications**. A participating button’s standalone action waits for release, so its hold or repeat mapping sends one press. [Recording and transition details](docs/UserGuide.md#combine-device-controls)

## Why a native driver?

The goal is to keep Shuttle devices useful on modern macOS with one small installation.
The background driver reads USB reports through macOS’s built-in IOKit HID support, applies per-app mappings, and sends actions through Core Graphics. 
Settings runs in a separate process when you open it. 
The driver keeps your mappings and optional menu bar controls active after Settings quits. 
You can import settings from the official **Contour Shuttle** (v4) and **Contour Design Multimedia** (v5) apps.

### Measured size and RAM

Measured on a `Mac15,10` running macOS 26.7.3 on 29 November 2026. Shuttle OSS disk figures use locally packaged 0.5.1 builds.

| Disk space | Shuttle OSS 0.5.1 Apple silicon | Shuttle OSS 0.5.1 Intel | Contour Design Multimedia |
| --- | ---: | ---: | ---: |
| DMG download | 3.38 MiB | 3.42 MiB | 282.99 MiB (5.1.1 build 41) |
| Installed app bundle | 6.18 MiB | 6.18 MiB | 279.74 MiB |
| Background components included in the bundle | 1.53 MiB driver app | 1.51 MiB driver app | 4.97 MiB login helper and 328 KiB DriverKit extension |

The Apple silicon executables measure **3.14 MiB** for Settings and **0.73 MiB** for the driver. The Intel executables measure **3.16 MiB** for Settings and **0.72 MiB** for the driver.
Contour’s installed Qt frameworks account for 196.02 MiB and its plug-ins for 55.19 MiB.


| Running process or state | Resident memory (RSS) | macOS physical footprint |
| --- | ---: | ---: |
| Shuttle OSS driver with Settings closed | 43.6 MiB | **12.5 MiB** |
| Shuttle OSS driver with Settings open | 49.0 MiB | 13.2 MiB |
| Shuttle OSS Settings | 153.9 MiB | 71.2 MiB |
| Shuttle OSS with Settings open, combined | — | **83.3 MiB** |
| Contour Design Multimedia (`shuttleUI`) | 178.3 MiB | 377.2 MiB |
| Contour login helper (`ContourShuttleHelper`) | 86.8 MiB | 27.0 MiB |
| Contour app and login helper, combined | — | **404.0 MiB** |
| Contour DriverKit extension, six processes observed separately | 1.53–1.64 MiB each | — |

The Shuttle OSS RAM figures are medians of three idle samples per state from the native 0.5.1 Apple silicon build. 
The benchmark used an isolated app identity with default settings and Accessibility off.
My ShuttleXpress and ShuttlePRO v2 stayed connected to the same driver process after Settings quit.

The Contour app and helper figures come from an earlier snapshot on the same Mac with Shuttle OSS stopped. Combined footprints use the shared-memory-adjusted total from `footprint`. Memory varies with activity and configuration.

To repeat the measurement, run the driver-only sample after closing Settings, then reopen Settings for the combined sample.

```sh
for architecture in apple-silicon intel; do
  shuttle_app="build/$architecture/Shuttle OSS.app"
  shuttle_driver="$shuttle_app/Contents/Library/LoginItems/Shuttle OSS Driver.app"
  du -sk "$shuttle_app" "$shuttle_driver"
  stat -f '%z bytes %N' \
    "$shuttle_app/Contents/MacOS/ContourShuttle" "$shuttle_driver/Contents/MacOS/ShuttleDriver"
done
du -sk '/Applications/Contour Design Multimedia.app'
stat -f '%z bytes %N' 'build/distribution/Shuttle OSS (Apple silicon).dmg' \
  'build/distribution/Shuttle OSS (Intel).dmg'
ps -axo rss=,comm= | grep -E '/(ContourShuttle|ShuttleDriver|shuttleUI|ContourShuttleHelper|com\.contourdesign\.shuttle\.dext)$'
footprint --noCategories --format bytes -p ShuttleDriver
footprint --noCategories --format bytes -p ShuttleDriver -p ContourShuttle
footprint --noCategories --format bytes -p shuttleUI -p ContourShuttleHelper
```

## Install and use

Open **Apple menu → About This Mac** to check which build you need. A Mac with an Apple **Chip** uses **Shuttle OSS (Apple silicon).dmg**. A Mac with an Intel **Processor** uses **Shuttle OSS (Intel).dmg**. [Identify your Mac’s chip](https://support.apple.com/en-us/116943)

Get the matching disk image on the project website or download **Shuttle-OSS-Apple-silicon** or **Shuttle-OSS-Intel** from the **Artifacts** section of a completed **Build macOS** run in GitHub Actions. The PDF is available as **Shuttle-OSS-User-Guide**. [Project website](https://clementmouchet.github.io/contour-shuttle-macOS-native-driver/)

Open the DMG and drag **Shuttle OSS** into the **Applications** shortcut. Both disk images install the same app and use the same preferences and mappings.

If you installed an earlier independent build of this project named **Contour Shuttle**, disable its **Launch at login** setting, quit it, and move that copy to the Trash before installing **Shuttle OSS**. Shuttle OSS keeps the independent build’s bundle identifier so its mappings and preferences carry over. After opening Shuttle OSS, turn **Launch at login** back on if you used it.

The [illustrated user guide](docs/UserGuide.md) covers system requirements, permissions, setup, control mappings, legacy profile migration, and uninstalling.

## Build and run

Requires macOS 15 or later and Apple’s Xcode Command Line Tools. The default local build produces a universal app with Apple silicon and Intel slices.

```sh
./scripts/build.sh
open "build/Shuttle OSS.app"
```

The script signs locally with an ad-hoc signature by default. macOS can require a new Accessibility grant after you replace an ad-hoc build. To keep the grant across updates, set `SIGN_IDENTITY` to the same Apple code-signing identity in your keychain for each build. Builds with the macOS 26 SDK or later use Liquid Glass controls when running on a supported macOS release.

Open **Shuttle OSS** from Applications or choose **Settings…** from its menu bar icon. When running outside Applications, choose **Shuttle OSS → Install Driver…** to copy the signed app and bundled driver into `~/Applications`. **Launch at login** starts the background driver when you sign in. On upgrade from a single-process version, open Settings once to move its login setting to the bundled driver.

In **Driver Settings…**, set **Show menu bar icon** to **When Connected**, **Always**, or **Never**. **When Connected** is the default and shows the icon while at least one Shuttle is connected. You can still open Settings from Applications or with the global **Open Settings** shortcut, **Control–Option–Command–S** by default. Closing or quitting Settings leaves the driver running. Use **Stop Driver** in Driver Settings or quit from the menu bar to stop it.

In **Driver Settings… → Appearance**, choose the Settings app’s Dock icon or select **Match Connected Devices**. Automatic selection prefers ShuttlePRO v2, then ShuttlePRO v1, then the standard ShuttleXpress icon. Choose **ShuttleXpress (Alternate)** for a close-up of the Xpress wheel. The menu bar uses the same symbol for ShuttlePRO v1 and ShuttleXpress. Finder displays the packaged Pro v2 icon.

When you open Shuttle OSS and the driver needs permission, the app opens Accessibility setup. Choose **Request Access…** to request macOS approval for **Shuttle OSS Driver**, or **Set Up Later** to edit mappings first. If the driver is missing from the Accessibility list, use **Copy Driver Folder Path** in setup. Click **+** in the list and use **Shift–Command–G** in the file picker to paste that path and select the driver. You can return from **Set Up…** in the Settings banner or **Driver Settings… → Set Up Accessibility…**. If you are upgrading from a single-process version, macOS may ask you to grant access to the new driver process.

The driver checks for a new grant while running, including after you close setup. If the status still shows access as off after you enable it in macOS, use **Relaunch After Enabling Access** in setup.

The default mappings scroll vertically. The jog moves one line per detent. The shuttle scrolls continuously, speeds up as you turn farther from center, and slows down smoothly as you turn back. It stops at center. Buttons start unassigned. To edit a mapping, click a control in the diagram, choose **Left** or **Right** in the **Jog** row, select a shuttle position, or use the **Control** menu. **All Applications** is the fallback profile. A new application profile copies the current fallback mappings for each model.

Switch between **Diagram** and **List** above the mappings. List shows each control’s assignment and description. Select a row to edit it in the inspector. For a keyboard shortcut, toggle the modifiers and choose a special key from the keyboard menu, or click the displayed key to record a chord. Use **Repetition** to choose how a supported control repeats while held.

For a shuttle position, choose **Scroll** and **Repetition → Smooth Scroll** to use the ring’s position to control speed. **Shuttle Zone Interval** sends discrete scroll steps at the position’s default interval.

Click an arrow between two shuttle positions to map that movement. Right arrows select clockwise movement and left arrows select counterclockwise movement. Find **Clockwise Transitions** and **Counterclockwise Transitions** in the **Control** menu. After selecting a transition, use **From** and **To** to choose any pair, including **Center**. A transition across multiple positions runs when consecutive device reports match its endpoints.

To set up **Switch Profile**, right-click an application profile and duplicate it. Bind a control to the next or previous profile for the frontmost application, a named profile, or automatic selection. Switches apply to the physical device that triggered them. Use **Macros…** to view or edit imported groups, or to create a sequence of actions.

Drag the sidebar divider to give long profile names more room. Right-click a profile and choose **Rebind to Application** to assign its mappings to another app. Select a profile and press **Command–Delete** to remove it. **Profile Filters → Hide Profiles for Missing Apps** keeps the sidebar focused on installed apps and manual profiles.

Turn on **Hide Disconnected Devices** in the **Device Filters** menu next to **Devices** to show models detected on your Mac. The list updates as you plug and unplug devices.

## Import and export settings

Open **Settings Files** in the settings sidebar. Under **Import Settings**, choose a format or **Any Supported Format…**. The import preview shows the detected format. **Export All Settings** and **Export Current Profile** can write each format.

| Format | Extension | Use |
| --- | --- | --- |
| Shuttle OSS Backup | `.contourshuttle` | Preserve all mappings available in this app |
| Contour Shuttle (v4) | `.shuttleSettings` | Exchange binary plist settings with the official legacy app |
| Contour Design Multimedia (v5) | `.contourmmcfgm` | Exchange JSON settings with the official current app |

ShuttlePRO v1 profiles can be imported and exported in the native backup and Contour Shuttle v4 formats. Exporting to v5 skips v1 mappings. Importing v1-specific mappings from official v5 files remains unverified.

After opening a file, use **Import Everything** to load the full file or choose profiles and use **Import Selected**. Selected profiles bring their referenced macros. You can also include the file’s **All Applications** mappings. Settings asks before replacing existing mappings or macros and keeps alternate named profiles for the same application. When migrating a full v5 backup and a preferred v4 profile for the same application, import the full backup first and the preferred profile second.

Supported Contour actions include application launches, clicks, scrolling, system keys, typing, modifier holds, profile switches, and macro groups. Imports translate the v4 scroll-wheel mode and v5 continuous scrolling zones to **Smooth Scroll**. Application launches use `.app` bundles. Executable commands with arguments and unsupported vendor-specific actions are reported during import. Export reports settings that the selected format cannot represent, including nonadjacent transitions in v4.

To transfer a D100H preset from Ulanzi Studio, choose **Settings Files → Import Settings → Ulanzi Studio Preset…**. Pick your Shuttle model, review the position-based mapping and any omissions, then import the profile and its macros. [Studio preset import guide](docs/UserGuide.md#import-a-ulanzi-studio-preset)

## Connect an MCP harness

In the app, choose **Help → MCP Setup** for instructions, **Copy MCP Configuration** for the path to the bundled server, and **Show Preset Skill in Finder** to find the skill folder. [MCP and skill setup guide](docs/UserGuide.md#connect-an-mcp-harness)

Shuttle OSS includes `shuttle-oss-mcp`. Configure your harness to launch it as a local stdio server. For harnesses with an `mcpServers` configuration, use the path to your installed app or local build.

```json
{
  "mcpServers": {
    "shuttle-oss": {
      "command": "/Applications/Shuttle OSS.app/Contents/MacOS/shuttle-oss-mcp"
    }
  }
}
```

| Tool | Arguments | Result |
| --- | --- | --- |
| `describe_preset_schema` | None | Native backup structure, supported controls and action kinds, fields, allowed values, and format rules |
| `list_presets` | None | Saved profile IDs, names, target apps, and device models |
| `lookup_app_shortcuts` | `query` and `profile_id` or `bundle_id` | Local shortcuts for an app command, plus app-declared documentation URLs |
| `search_app_shortcuts` | `terms` and `profile_id` or `bundle_id` | Local shortcuts for commands relevant to a workflow, plus app-declared documentation URLs |
| `export_preset` | `profile_id` | Native single-preset backup JSON with its dependencies |
| `validate_backup` | Absolute `path` to a `.contourshuttle` file | Native codec validation and counts |
| `preview_import` | Absolute `path` to a native, Contour v4, or Contour v5 file | Changes a full import would make to saved profiles, defaults, and macros, plus an omission count |

Use `describe_preset_schema` to plan a mapping and `validate_backup` to check the drafted file. Use **Settings Files → Import Settings** to apply a reviewed change.

The shortcut tools check live menus and bundled Help. The harness can use the returned `documentation_urls` for further research with its own tools.

## Apply approved preset edits

In the app, choose **Help → Agent Edit Setup**. Add the bundled `shuttle-oss-agent` executable with the argument `acp` to IntelliJ or Zed to review and approve live preset edits, including copies tailored to a different workflow. A local Codex or Claude Code session can also run `prepare` on a JSON batch and apply its reviewed ID. Shuttle OSS saves each approved batch as one transaction. **Edit → Undo** can reverse it after a restart. [ACP and local command setup](docs/UserGuide.md#apply-approved-preset-edits)

## Build the DMGs and PDF locally

On macOS, install Pandoc and Typst with Homebrew. Install `dmgbuild` into a Python virtual environment and put its scripts on `PATH` for packaging.

```sh
brew install pandoc typst
python3 -m venv build/.dmg-venv
build/.dmg-venv/bin/python -m pip install 'dmgbuild==1.6.7'
./scripts/build.sh app apple-silicon
./scripts/build.sh app intel
PATH="$PWD/build/.dmg-venv/bin:$PATH" ./scripts/package-dmg.sh \
  'build/apple-silicon/Shuttle OSS.app' 'build/distribution/Shuttle OSS (Apple silicon).dmg'
PATH="$PWD/build/.dmg-venv/bin:$PATH" ./scripts/package-dmg.sh \
  'build/intel/Shuttle OSS.app' 'build/distribution/Shuttle OSS (Intel).dmg'
./scripts/build-guide.sh 'build/distribution/Shuttle OSS User Guide.pdf'
```

Run `./scripts/capture-screenshots.sh` on macOS to render the sample devices and profiles to `docs/images`. Use `./scripts/capture-screenshots.sh --native` to require window-only captures with native shadows. Run it in a desktop session on a Retina display from a terminal that already has Screen Recording access. On macOS 26 or later with the macOS 26 SDK or newer, native capture includes the system-rendered Liquid Glass effects.

The default command can fall back to a 2× AppKit render with a transparent shadow when the native renderer is unavailable. AppKit draws the window contents without the compositor’s glass effects. Rebuild the PDF to include the refreshed images.
The capture keeps full 2× window detail and transparent shadows. It uses macOS window capture when Screen Recording is already available on a Retina display.

After editing `docs/UserGuide.md`, run `./scripts/update-help.sh` to refresh the offline Help book bundled with the app. Commit the rendered HTML along with the Markdown changes.

Run `./scripts/capture-screenshots.sh --all --native` to refresh every screenshot used by the website. The guide screenshots go to `docs/images`, and the profile, macro, and combination screenshots go to `site/images`. Use `--site` in place of `--all` to refresh only the three images in `site/images`.

On GitHub, run **Build macOS** manually with `refresh_screenshots` enabled to get the **Shuttle-OSS-Screenshots** preview artifact with all seven images. Published builds use the committed screenshots.

## Localize Shuttle OSS

Copy `Resources/Localizations/en.lproj` to a directory named for your language, such as `fr.lproj`. Translate the values in `Localizable.strings` and `DriverInfoPlist.strings`, and adapt the plural forms in `Localizable.stringsdict`. Keep the keys and the types of placeholders such as `%@` and `%lld`. Use positional placeholders such as `%2$@` when your language needs a different word order.

The build includes these resources in the app and background driver. To translate the offline guide, add an `index.html` in the corresponding `.lproj` directory under `Resources/ShuttleOSS.help/Contents/Resources`. The build indexes each guide and makes the existing screenshots available to it.

When changing user-facing text in Swift, use SwiftUI's localizable labels or `String(localized:)` for values passed to AppKit. Run `./scripts/update-localizations.sh` to regenerate the English string table with the Swift command line tools and Python 3.

## Run automated tests

Run `./scripts/build.sh test` on macOS. The suites under `Tests/` report individual cases for HID input, shuttle motion, settings files, Studio preset import, and driver settings.

To check your Contour exports too, pass the After Effects v4 export, Premiere v4 export, and full v5 export in that order. You can append the v4 defaults and v5 factory settings.

Run `./scripts/build.sh test --coverage` to write a summary and LCOV report under `build/coverage/`. The reports cover production sources linked into the test executables. CI collects the same reports on its Apple silicon build. The macro tests advance a simulated schedule so they can verify delays, repetition, and cancellation without sleeping or posting input to other apps.

## Test connected devices

1. Uninstall the official Contour driver with its vendor uninstaller and follow its restart instructions. Connect your Shuttle devices and launch **Shuttle OSS**.
2. Check that each connected model shows **Connected**. In each diagram, test every button, both jog directions, and the outer ring. If the first movement after plug-in is a jog detent, it may establish the wheel’s counter baseline. The next detent should register.
3. Give **Shuttle OSS Driver** Accessibility permission. Focus a scrollable document and verify that the jog scrolls a line at a time. Hold the shuttle away from center and move it through several positions to check that speed rises, falls smoothly, and stops at center. With multiple models connected, assign different shortcuts to check that their mappings remain independent.
4. Unplug and reconnect a device. It should stop sending events and reappear automatically when plugged back in. If you have another device connected, check that it continues working.

To inspect input without sending actions, use the standalone probe. It prints control changes decoded from USB HID reports.

```sh
./scripts/build.sh probe
./build/shuttle-probe --list
./build/shuttle-probe
```

The app opens the physical USB interfaces in shared mode. If macOS reports a device-open error, check the device is connected and use **Reconnect devices** after closing other software that may hold it. If macOS requests Input Monitoring for HID access, grant it and relaunch.

## References

The ShuttleXpress and ShuttlePRO v2 report format and button bits were cross-checked against hardware HID descriptors and community drivers. ShuttlePRO v1 support uses the five-byte report format documented by LinuxCNC and the USB IDs listed by Kdenlive. [OpenContourShuttle](https://github.com/EMATech/OpenContourShuttle), [shuttle_pro_v2_driver](https://github.com/Twix166/shuttle_pro_v2_driver), [LinuxCNC shuttle driver](https://github.com/LinuxCNC/linuxcnc/blob/master/src/hal/user_comps/shuttle.c), [Kdenlive device table](https://github.com/KDE/kdenlive/blob/master/src/lib/external/media_ctrl/mediactrl.c#L237-L245)

[^oss]: OSS stands for **Open Source Software**.
