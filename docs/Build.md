# Build and test Shuttle OSS

## Build and run locally

Build on macOS 15 or later with Apple’s Xcode Command Line Tools. From the repository root, build and open the universal app for Apple silicon and Intel Macs.

```sh
./scripts/build.sh
open "build/Shuttle OSS.app"
```

To build for one architecture, run `./scripts/build.sh app apple-silicon` or `./scripts/build.sh app intel`. Each command writes `Shuttle OSS.app` to its corresponding directory under `build/`.

The script uses ad hoc code signing by default. macOS can require a new Accessibility grant after you replace an ad hoc build. To keep the grant across updates, set `SIGN_IDENTITY` to the same Apple code-signing identity in your keychain for each build. Builds with the macOS 26 SDK or later use Liquid Glass controls when running on a supported macOS release.

When running from the build directory, choose **Shuttle OSS → Install Driver…** to copy the signed app and its bundled driver to `~/Applications`. See the guide for [Accessibility and background operation](UserGuide.md#permissions-and-background-use).

## Build disk images, the PDF, and the website

Install Pandoc and Typst with Homebrew and install `dmgbuild` into a Python virtual environment. Build and package both architectures, then generate the PDF and website from the repository root.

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
./scripts/build-site.sh build/site build/distribution
```

### Refresh screenshots and bundled Help

Run `./scripts/capture-screenshots.sh` to render the sample devices and profiles to `docs/images`. Use `--site` to refresh the profile, macro, and combination images in `site/images`. Use `--all` to refresh both sets.

To require window-only captures with native shadows, add `--native`. Run it from a terminal that already has Screen Recording access in a desktop session on a Retina display. Native capture includes system-rendered Liquid Glass effects on macOS 26 or later when built with the macOS 26 SDK or newer. The default mode can fall back to a 2× AppKit render with transparent shadows. AppKit renders the window contents without the compositor’s glass effects.

To get a preview of all seven screenshots from GitHub Actions, run **Build macOS** manually with `refresh_screenshots` enabled and download **Shuttle-OSS-Screenshots**. Published builds use the committed screenshots. Rebuild the PDF and site after refreshing their images.

After editing [the User Guide](UserGuide.md), run `./scripts/update-help.sh` to refresh the offline Help book. Commit the rendered HTML along with the Markdown changes.

## Publish a versioned release

Set `CFBundleShortVersionString` to the release version (`X.Y.Z`) and increment `CFBundleVersion` in [Resources/Info.plist](../Resources/Info.plist). Commit the change. From the commit you want to release, push a new tag to the official repository.

```sh
version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
git tag -a "v$version" -m "Shuttle OSS $version"
git push origin "refs/tags/v$version"
```

[Build macOS](../.github/workflows/build-macos.yml) checks the tag against the app version. After tests, packaging, and the website build pass, it creates a [GitHub release](https://github.com/clementmouchet/contour-shuttle-macOS-native-driver/releases) with generated notes, versioned Apple silicon and Intel DMGs, the PDF user guide, and `SHA256SUMS`. Branch pushes, pull requests, and manual runs do not publish releases.

To verify the downloads on macOS, save all the listed files and `SHA256SUMS` in one directory and run `shasum -a 256 -c SHA256SUMS` there.

## Localize Shuttle OSS

Copy `Resources/Localizations/en.lproj` to a directory named for your language, such as `es.lproj`. Translate the values in `Localizable.strings` and `DriverInfoPlist.strings` and adapt the plural forms in `Localizable.stringsdict`. Keep the keys and placeholder types such as `%@` and `%lld`. Use positional placeholders such as `%2$@` when your language needs a different word order.

The build includes these resources in the app and background driver. To update the [French guide](UserGuide.fr.md), run `./scripts/update-help.sh fr` and commit the generated HTML. For another language, follow the French Markdown file’s naming and metadata conventions and pass the language code to the script. Keep the Help anchors intact and match the book title in both localized `InfoPlist.strings` files. The build indexes each guide and makes the existing screenshots available to it.

Use SwiftUI’s localizable labels for user-facing text and `String(localized:)` for values passed to AppKit. Run `./scripts/update-localizations.sh` to regenerate the English string table with the Swift command-line tools and Python 3.

## Run automated tests

Run `./scripts/build.sh test` on macOS. The suites under `Tests/` report individual cases for HID input, shuttle motion, settings files, Studio preset import, and driver settings. The macro tests advance a simulated schedule to verify delays, repetition, and cancellation without sleeping or posting input to other apps.

To run the optional Contour fixture tests, pass paths to the After Effects v4 export, Premiere v4 export, and full v5 export in that order. You can append the v4 defaults and then the v5 factory settings.

Run `./scripts/build.sh test --coverage` to write `summary.txt` and `coverage.lcov` under `build/coverage/`. The reports cover production sources linked into the test executables. CI collects the same reports for the Apple silicon build.

## Test connected devices

1. Follow the [migration instructions](UserGuide.md#install-and-update) if the official Contour driver is installed. Connect your Shuttle devices and launch **Shuttle OSS**.
2. Check that each model shows **Connected**. In its diagram, test every button, both jog directions, and the outer ring. The first jog detent after plug-in may establish the wheel’s counter baseline. The next detent should register.
3. [Grant Accessibility access](UserGuide.md#accessibility) to **Shuttle OSS Driver**. With the default scroll mappings, focus a scrollable document and check that the jog scrolls a line at a time. Move the shuttle through several positions and verify that scroll speed increases and falls smoothly as you turn the ring away from and back toward center. Scrolling stops at center. If you have multiple models connected, assign different shortcuts to check that their mappings work independently.
4. Unplug a device and check that its events stop. Reconnect it and check that it reappears automatically. If another device is connected, check that it keeps working.

Use the standalone probe to print control changes decoded from USB HID reports without sending actions.

```sh
./scripts/build.sh probe
./build/shuttle-probe --list
./build/shuttle-probe
```

The app opens the physical USB interfaces in shared mode. If macOS reports a device-open error, check that the device is connected, close any other software using it, and choose **Reconnect devices**. If macOS requests Input Monitoring, [grant access and restart the driver](UserGuide.md#input-monitoring).
