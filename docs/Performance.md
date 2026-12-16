# Driver architecture and performance

## How the driver runs

### Settings and background driver

Settings starts the bundled user-space driver when needed. Both processes run in the signed-in user’s session and use the same preferences. Settings sends live mapping changes and requests device status through a local Core Foundation message port. The driver keeps mappings and optional menu bar controls active after Settings quits.

```mermaid
flowchart TB
    accTitle: Settings and background driver
    accDescr: Settings saves shared preferences and exchanges live updates and status with the driver. The driver loads saved preferences at startup. macOS can start it at login.
    settings["Shuttle OSS Settings<br/>SwiftUI and AppKit"]
    preferences[("Shared preferences<br/>Profiles and mappings")]
    login["macOS login item<br/>If enabled"]
    driver["Shuttle OSS Driver<br/>Background process"]

    settings -->|Saves changes| preferences
    preferences -->|Startup settings| driver
    settings <-->|Mapping updates and status| driver
    login -->|Starts at sign-in| driver
```

### From a Shuttle control to a macOS action

The driver decodes each device’s HID reports independently. It uses the device model and frontmost app to select mappings, with support for manual profile overrides and the **All Applications** fallback. Posting input events requires Accessibility access.

```mermaid
flowchart TB
    accTitle: From Shuttle input to macOS action
    accDescr: A Shuttle device sends USB HID reports. The driver decodes them, resolves the applicable mapping, and runs the action through Core Graphics or another macOS API.
    device["Contour Shuttle<br/>Buttons, jog wheel, and shuttle ring"]
    hid["macOS IOKit HID"]
    activeApp["Frontmost app<br/>NSWorkspace"]

    subgraph driver["Driver process"]
        decode["Decode each device’s reports"]
        selectProfile["Select mappings for the device"]
        resolve["Resolve the control or combination"]
        runAction["Run the mapped action"]
        decode --> selectProfile --> resolve --> runAction
    end

    inputEvents["Core Graphics<br/>Keyboard, mouse, and scroll events"]
    otherActions["Other macOS APIs<br/>App launches and system actions"]

    device -->|USB HID reports| hid
    hid --> decode
    activeApp --> selectProfile
    runAction --> inputEvents
    runAction --> otherActions
```

## Idle work and live updates

The driver starts AppKit and creates one menu bar item at launch. **When Connected** shows it while at least one device is connected. **Always** and **Never** override that rule. The same button and menu stay attached across disconnects and reconnects.

The driver waits for USB reports and skips duplicate idle reports after decoding. It caches the active bindings for each Shuttle model and shares identical actions when reading presets. Editing a mapping still replaces just the selected control.

Visible Settings receives a change notification and requests a fresh snapshot, up to 30 times per second during active input. A two-second check covers missed notifications and Accessibility changes. Jog and ring highlights expire on the next scheduled snapshot. Hidden Settings suspends status polling while still retrying undelivered edits. The driver continues to check permissions while holding keys, modifiers or locked mouse buttons.

### Repeatable driver measurements

Run `python3 scripts/measure-driver.py` on macOS to sample the running driver three times for 60 seconds each. The script reports CPU as a percentage of one core, interrupt wakeups per second, physical footprint and resident memory. It never sends commands to the driver. Use `--pid` to select an isolated test process.

Keep profiles, hardware, build type and foreground app the same when comparing revisions. Allow a minute to settle after launch. Measure connected and disconnected states separately with Settings closed, visible and minimised. Check reconnect latency and the first input, application switching, held keys and combinations in a separate active run.

## Measured size and RAM

These measurements were taken on a Mac identified as Mac15,10 running macOS 26.7.3 on 29 November 2026. Shuttle OSS disk figures use locally packaged 0.5.1 builds.

### Download and installed size

| Disk space | Shuttle OSS 0.5.1 Apple silicon | Shuttle OSS 0.5.1 Intel | Contour Design Multimedia |
| --- | ---: | ---: | ---: |
| DMG download | 3.38 MiB | 3.42 MiB | 282.99 MiB (5.1.1 build 41) |
| Installed app bundle | 6.18 MiB | 6.18 MiB | 279.74 MiB |
| Background components included in the bundle | 1.53 MiB driver app | 1.51 MiB driver app | 4.97 MiB login helper and 328 KiB DriverKit extension |

The Apple silicon executables measure **3.14 MiB** for Settings and **0.73 MiB** for the driver. The Intel executables measure **3.16 MiB** for Settings and **0.72 MiB** for the driver. Contour’s installed Qt frameworks account for 196.02 MiB and its plug-ins for 55.19 MiB.

### Memory use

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

The Shuttle OSS RAM figures are medians of three idle samples per state from the native 0.5.1 Apple silicon build. The benchmark used an isolated app identity with default settings and Accessibility off. The ShuttleXpress and ShuttlePRO v2 stayed connected to the same driver process after Settings quit.

The Contour app and helper figures come from an earlier snapshot on the same Mac with Shuttle OSS stopped. Combined footprints use the shared-memory-adjusted total from `footprint`. Memory varies with activity and configuration.

## Repeat the measurements

Build and package both architectures, then run the disk measurements from the repository root. [Build and packaging instructions](Build.md)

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
```

For memory, take the driver-only sample after closing Settings, then reopen Settings for the combined sample. With Shuttle OSS stopped, use the Contour process names to sample the official app and login helper.

```sh
ps -axo rss=,comm= | grep -E '/(ContourShuttle|ShuttleDriver|shuttleUI|ContourShuttleHelper|com\.contourdesign\.shuttle\.dext)$'
footprint --noCategories --format bytes -p ShuttleDriver
footprint --noCategories --format bytes -p ShuttleDriver -p ContourShuttle
footprint --noCategories --format bytes -p shuttleUI -p ContourShuttleHelper
```
