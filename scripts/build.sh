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
core=("$root"/Sources/ShuttleCore/*.swift)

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
        for key in CFBundleShortVersionString CFBundleVersion; do
            version="$(plutil -extract "$key" raw "$bundle/Contents/Info.plist")"
            plutil -insert "$key" -string "$version" "$driver_bundle/Contents/Info.plist"
        done
        cp "$root/Resources/AppIcon.icns" "$root/Resources/AppIconExpress.icns" \
            "$root/Resources/ShuttleXpress.svg" "$root/Resources/ShuttleProV2.svg" \
            "$root/LICENSE" \
            "$bundle/Contents/Resources/"
        cp "$root/Resources/AppIcon.icns" \
            "$root/Resources/MenuBarIcon.pdf" "$root/Resources/MenuBarIconExpress.pdf" \
            "$driver_bundle/Contents/Resources/"
        settings_sources=()
        for source in "${core[@]}" "$root"/Sources/ShuttleApp/*.swift; do
            case "${source##*/}" in
                ActionOutput.swift|DesktopSystemControls.swift|Driver.swift|EnergySystemControls.swift|SessionSystemControls.swift|ShuttleHID.swift|SystemAudio.swift) ;;
                *) settings_sources+=("$source") ;;
            esac
        done
        driver_sources=(
            "${core[@]}"
            "$root/Sources/ShuttleDriver/main.swift"
            "$root"/Sources/ShuttleApp/{AppIconChoice,Bindings,Driver,DriverRelaunch,ActionOutput,DriverIPC,SharedDriverSettings,SettingsHotKey,SystemAudio}.swift
            "$root"/Sources/ShuttleApp/{DesktopSystemControls,EnergySystemControls,SessionSystemControls}.swift
        )
        build_binary "$bundle/Contents/MacOS/ContourShuttle" ContourShuttle "$architecture" \
            "${settings_sources[@]}"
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
        build_binary "$work/shuttle-probe" ShuttleProbe universal "${core[@]}" "$root/Sources/ShuttleProbe/main.swift"
        mv -f "$work/shuttle-probe" "$output/shuttle-probe"
        printf '%s\n' "$output/shuttle-probe"
        ;;
    test)
        "$swiftc" "${common[@]}" -target "$(uname -m)-apple-macosx$deployment_target" \
            "$root/Sources/ShuttleCore/ShuttleReport.swift" "$root/Tests/ShuttleCoreTests/main.swift" \
            -o "$work/test"
        "$work/test"
        shift
        "$swiftc" "${common[@]}" -target "$(uname -m)-apple-macosx$deployment_target" \
            "$root/Sources/ShuttleCore/ShuttleReport.swift" \
            "$root/Sources/ShuttleApp/Bindings.swift" "$root/Sources/ShuttleApp/SettingsFiles.swift" \
            "$root/Sources/ShuttleApp/LegacyV4.swift" "$root/Sources/ShuttleApp/LegacyV5.swift" \
            "$root/Tests/SettingsFilesTests/main.swift" -o "$work/settings-test"
        "$work/settings-test" "$@"
        ;;
    *)
        printf 'Usage: %s [app [universal|apple-silicon|intel]|probe|test]\n' "$0" >&2
        exit 2
        ;;
esac
