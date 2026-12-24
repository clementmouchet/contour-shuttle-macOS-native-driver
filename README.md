# Shuttle OSS for macOS

Shuttle OSS[^oss] is a native macOS app and USB driver for Contour Shuttle devices. Map buttons, the jog wheel, and the shuttle ring to shortcuts, scrolling, macros, and more. Use different mappings for each app.

[Download Shuttle OSS](https://clementmouchet.github.io/contour-shuttle-macOS-native-driver/) · [Versioned releases](https://github.com/clementmouchet/contour-shuttle-macOS-native-driver/releases) · [Illustrated user guide](docs/UserGuide.md) · [Guide en français](docs/UserGuide.fr.md)

## Install and use

You need an Apple silicon or Intel Mac running **macOS 15 Sequoia or later** and a USB-connected **ShuttleXpress**, **ShuttlePRO v2**, or **ShuttlePRO v1**. ShuttlePRO v1 support is included, with physical-device testing pending.

If you use the official Contour driver, export the profiles you want to keep and follow the [switching instructions](docs/UserGuide.md#install-and-update) before installing.

1. Open **Apple menu → About This Mac**. Download the **Apple silicon** DMG if you see an Apple **Chip**, or the **Intel** DMG if you see an Intel **Processor**.
2. Open the DMG, drag **Shuttle OSS** onto the **Applications** shortcut, then open **Shuttle OSS** from Applications.
3. Plug in your Shuttle and check that its model shows **Connected** in Settings.
4. Choose **Request Access…** in the setup window and enable **Shuttle OSS Driver** in macOS Accessibility so it can send keystrokes and other actions. [Accessibility setup](docs/UserGuide.md#accessibility)
5. Open a scrollable page and turn the jog wheel or shuttle ring to try the default mappings. To assign a button, select it in the device diagram and choose an **Action** in the inspector. [Map a control](docs/UserGuide.md#map-a-control)

If macOS blocks the first launch, follow the guide’s [steps for opening a trusted build](docs/UserGuide.md#install-and-update).

You can also get the DMGs from **Artifacts** in a completed [Build macOS run](https://github.com/clementmouchet/contour-shuttle-macOS-native-driver/actions/workflows/build-macos.yml). Download **Shuttle-OSS-Apple-silicon** or **Shuttle-OSS-Intel** and extract the ZIP to get the disk image.

![Shuttle OSS Settings showing a ShuttlePRO v2 button and its keyboard shortcut assignment](docs/images/pro-v2-mapping.png)

## Set up your mappings

- [Create app-specific profiles](docs/UserGuide.md#create-and-switch-profiles) or [combine buttons with wheel movements](docs/UserGuide.md#combine-device-controls).
- Import [Contour settings](docs/UserGuide.md#import-from-the-official-driver) or [presets from Ulanzi Studio](docs/UserGuide.md#import-a-ulanzi-studio-preset).
- [Draft presets with Apple Intelligence](docs/UserGuide.md#draft-with-apple-intelligence), [connect an MCP client](docs/UserGuide.md#connect-an-mcp-harness), or [review and apply agent edits](docs/UserGuide.md#apply-approved-preset-edits).
- [Run the driver at login](docs/UserGuide.md#launch-at-login) to use your mappings without opening Settings.

## Technical documentation

- [Build, package, localize, and test](docs/Build.md)
- [Driver design, disk size, and memory footprint](docs/Performance.md)
- [Device and settings compatibility](docs/Compatibility.md)
- [MCP tool reference](docs/MCPTools.md)

Shuttle OSS is an independent, unofficial driver for Contour Design hardware. Clément Mouchet and this project are unaffiliated with Contour Design. Contour Design, ShuttlePRO, and ShuttleXpress identify compatible hardware. macOS is a trademark of Apple Inc., registered in the U.S. and other countries and regions. Other trademarks belong to their respective owners.

The software is provided **as is**, without warranty of any kind. See the [MIT License](LICENSE) for the full terms.

[^oss]: OSS stands for **Open Source Software**.
