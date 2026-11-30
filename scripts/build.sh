#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
output="$root/build"
mkdir -p "$output"
work="$(mktemp -d "$output/.compile.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT

swiftc="$(xcrun --find swiftc)"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
sdk_version="$(xcrun --sdk macosx --show-sdk-version)"
common=(-sdk "$sdk" -module-cache-path "$output/.module-cache")
deployment_target=15.0
if [[ "${sdk_version%%.*}" -ge 26 ]]; then
    common+=(-D HAS_LIQUID_GLASS)
fi
source "$root/scripts/source-files.sh"

build_binary() {
    local executable="$1"
    local module="$2"
    local architecture="$3"
    shift 3
    local architectures=("$architecture")
    if [[ "$architecture" == universal ]]; then
        architectures=(arm64 x86_64)
    fi
    local arch
    for arch in "${architectures[@]}"; do
        "$swiftc" "${common[@]}" -target "$arch-apple-macosx$deployment_target" \
            -O -whole-module-optimization -module-name "$module" \
            -Xlinker -platform_version -Xlinker macos -Xlinker "$deployment_target" -Xlinker "$sdk_version" \
            "$@" -o "$work/$arch-$module"
    done
    if [[ "$architecture" == universal ]]; then
        xcrun lipo -create "$work/arm64-$module" "$work/x86_64-$module" -output "$executable"
    else
        mv "$work/$architecture-$module" "$executable"
    fi
    for arch in "${architectures[@]}"; do
        xcrun lipo "$executable" -verify_arch "$arch"
    done
}

case "${1:-app}" in
    app)
        if [[ $# -gt 2 ]]; then
            printf 'Usage: %s app [universal|apple-silicon|intel]\n' "$0" >&2
            exit 2
        fi
        variant="${2:-universal}"
        destination="$output/${variant}"
        case "$variant" in
            universal) architecture=universal; destination="$output" ;;
            apple-silicon) architecture=arm64 ;;
            intel) architecture=x86_64 ;;
            *)
                printf 'Usage: %s app [universal|apple-silicon|intel]\n' "$0" >&2
                exit 2
                ;;
        esac
        name="Shuttle OSS.app"
        bundle="$work/$name"
        driver_bundle="$bundle/Contents/Library/LoginItems/Shuttle OSS Driver.app"
        mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
        mkdir -p "$driver_bundle/Contents/MacOS" "$driver_bundle/Contents/Resources"
        cp "$root/Resources/Info.plist" "$bundle/Contents/Info.plist"
        cp "$root/Resources/DriverInfo.plist" "$driver_bundle/Contents/Info.plist"
        help_bundle="$bundle/Contents/Resources/ShuttleOSS.help"
        help_resources="$help_bundle/Contents/Resources"
        help_images="$help_resources/en.lproj/images"
        cp -R "$root/Resources/ShuttleOSS.help" "$help_bundle"
        mkdir -p "$help_images"
        for image in "$root"/docs/images/*.png; do
            # Keep Retina detail at the Help page's maximum 48rem content width.
            preview="$help_images/${image##*/}"
            width="$(/usr/bin/sips -g pixelWidth "$image" | awk '/pixelWidth:/ {print $2}')"
            if [[ "$width" -gt 1536 ]]; then
                /usr/bin/sips --resampleWidth 1536 "$image" --out "$preview" >/dev/null
            else
                cp "$image" "$preview"
            fi
        done
        for key in CFBundleShortVersionString CFBundleVersion; do
            version="$(plutil -extract "$key" raw "$bundle/Contents/Info.plist")"
            plutil -insert "$key" -string "$version" "$driver_bundle/Contents/Info.plist"
            plutil -insert "$key" -string "$version" "$help_bundle/Contents/Info.plist"
        done
        for help_pages in "$help_resources"/*.lproj; do
            [[ -f "$help_pages/index.html" ]] || continue
            help_locale="${help_pages##*/}"
            help_locale="${help_locale%.lproj}"
            if [[ ! -e "$help_pages/images" ]]; then
                ln -s ../en.lproj/images "$help_pages/images"
            fi
            index_options=(-I corespotlight -C -a -l "$help_locale")
            case "${help_locale%%-*}" in
                en|es|de|fr|sv|hu|it) index_options+=(-s "${help_locale%%-*}") ;;
            esac
            /usr/bin/hiutil "${index_options[@]}" -f "$help_pages/ShuttleOSS.cshelpindex" "$help_pages"
        done
        cp "$root/Resources/AppIcon.icns" "$root/Resources/AppIconExpress.icns" \
            "$root/Resources/AppIconProV1.icns" "$root/Resources/AppIconExpressAlternate.icns" \
            "$root/Resources/ShuttleXpress.svg" \
            "$root/Resources/ShuttleProV1.svg" "$root/Resources/ShuttleProV2.svg" \
            "$root/LICENSE" \
            "$bundle/Contents/Resources/"
        cp "$root/Resources/AppIcon.icns" \
            "$root/Resources/MenuBarIcon.pdf" "$root/Resources/MenuBarIconExpress.pdf" \
            "$driver_bundle/Contents/Resources/"
        for localization in "$root"/Resources/Localizations/*.lproj; do
            app_locale="$bundle/Contents/Resources/${localization##*/}"
            driver_locale="$driver_bundle/Contents/Resources/${localization##*/}"
            mkdir -p "$app_locale" "$driver_locale"
            for table in "$localization"/*.strings "$localization"/*.stringsdict; do
                [[ -f "$table" ]] || continue
                plutil -lint "$table" >/dev/null
                case "${table##*/}" in
                    InfoPlist.strings) cp "$table" "$app_locale/InfoPlist.strings" ;;
                    DriverInfoPlist.strings) cp "$table" "$driver_locale/InfoPlist.strings" ;;
                    *) cp "$table" "$app_locale/"; cp "$table" "$driver_locale/" ;;
                esac
            done
        done
        build_binary "$bundle/Contents/MacOS/ContourShuttle" ContourShuttle "$architecture" \
            "${application_sources[@]}"
        build_binary "$driver_bundle/Contents/MacOS/ShuttleDriver" ShuttleDriver "$architecture" \
            "${driver_sources[@]}"
        codesign --force --sign "${SIGN_IDENTITY:--}" "$driver_bundle"
        codesign --force --sign "${SIGN_IDENTITY:--}" "$bundle"
        codesign --verify --deep --strict --all-architectures "$bundle"
        mkdir -p "$destination"
        rm -rf "$destination/$name"
        mv "$bundle" "$destination/$name"
        printf '%s\n' "$destination/$name"
        ;;
    probe)
        build_binary "$work/shuttle-probe" ShuttleProbe universal "${core_sources[@]}" "$root/Sources/ShuttleProbe/main.swift"
        mv -f "$work/shuttle-probe" "$output/shuttle-probe"
        printf '%s\n' "$output/shuttle-probe"
        ;;
    test)
        "$swiftc" "${common[@]}" -target "$(uname -m)-apple-macosx$deployment_target" \
            "$report_source" "$root/Tests/ShuttleCoreTests/main.swift" \
            -o "$work/test"
        "$work/test"
        shift
        "$swiftc" "${common[@]}" -target "$(uname -m)-apple-macosx$deployment_target" \
            "$report_source" "$root/Sources/ShuttleShared/Bindings.swift" \
            "$root/Sources/ShuttleApp/Settings/SettingsHistory.swift" \
            "$root"/Sources/ShuttleApp/SettingsFiles/{SettingsFiles,LegacyV4,LegacyV5}.swift \
            "$root/Tests/SettingsFilesTests/main.swift" -o "$work/settings-test"
        "$work/settings-test" "$@"
        ;;
    *)
        printf 'Usage: %s [app [universal|apple-silicon|intel]|probe|test]\n' "$0" >&2
        exit 2
        ;;
esac
