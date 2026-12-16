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
        preset_skill="$root/.agents/skills/shuttle-presets"
        bundled_skill="$bundle/Contents/Resources/AgentSkills/shuttle-presets"
        mkdir -p "$bundled_skill"
        cp "$preset_skill/SKILL.md" "$bundled_skill/"
        cp -R "$preset_skill/references" "$bundled_skill/"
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
        mcp_helper="$bundle/Contents/MacOS/shuttle-oss-mcp"
        build_binary "$mcp_helper" ShuttleMCP "$architecture" \
            "$report_source" "$root"/Sources/ShuttleShared/{Bindings,ShuttleCombinations,SharedDriverSettings,PresetCatalog,PresetEditProtocol}.swift \
            "${shortcut_sources[@]}" "${settings_format_sources[@]}" "${mcp_sources[@]}" "$root/Sources/ShuttleMCP/main.swift"
        agent_helper="$bundle/Contents/MacOS/shuttle-oss-agent"
        build_binary "$agent_helper" ShuttleAgent "$architecture" \
            "$report_source" "$root"/Sources/ShuttleShared/{Bindings,ShuttleCombinations,SharedDriverSettings,AppShortcut,PresetEditProtocol,PresetEditTransport}.swift \
            "$root"/Sources/ShuttleAgent/*.swift
        codesign --force --sign "${SIGN_IDENTITY:--}" "$driver_bundle"
        codesign --force --sign "${SIGN_IDENTITY:--}" "$mcp_helper"
        codesign --force --sign "${SIGN_IDENTITY:--}" "$agent_helper"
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
        shift
        coverage=false
        if [[ "${1:-}" == --coverage ]]; then
            coverage=true
            shift
        fi
        source "$root/scripts/test-coverage.sh"
        if "$coverage"; then prepare_test_coverage; fi

        test_target="$(uname -m)-apple-macosx$deployment_target"
        bindings_sources=("$report_source" "$root"/Sources/ShuttleShared/{Bindings,ShuttleCombinations}.swift)
        driver_settings_source="$root/Sources/ShuttleShared/SharedDriverSettings.swift"
        history_source="$root/Sources/ShuttleApp/Settings/SettingsHistory.swift"
        suites=()

        compile_test() {
            local suite="$1"
            shift
            "$swiftc" "${common[@]}" -target "$test_target" \
                "$@" "$root/Tests/TestSupport.swift" "$root/Tests/$suite/"*.swift -o "$work/$suite"
            suites+=("$suite")
        }

        compile_test ShuttleCoreTests "$report_source"
        compile_test ShuttleMotionTests "${bindings_sources[@]}" "$driver_settings_source"
        compile_test SystemControlsTests "${bindings_sources[@]}" \
            "$root/Sources/ShuttleDriver/Output/DesktopSystemControls.swift"
        compile_test ShuttleCombinationTests "${bindings_sources[@]}" "$driver_settings_source" \
            "$root"/Sources/ShuttleDriver/Runtime/{ShuttleCombinationRecognizer,ShuttleCombinationCapture}.swift
        compile_test ShuttleMacroTests "${bindings_sources[@]}" \
            "$root/Sources/ShuttleDriver/Runtime/ShuttleMacroRunner.swift"
        compile_test SettingsHistoryTests "$history_source"
        compile_test ProfileSidebarTests "$root/Sources/ShuttleApp/Settings/ProfileSidebarSelection.swift"
        compile_test SettingsFilesTests "${bindings_sources[@]}" "$history_source" "$driver_settings_source" \
            "${settings_format_sources[@]}" "$root/Sources/ShuttleApp/Mappings/DiagramPreview.swift" \
            "$root"/Sources/ShuttleShared/{PresetCatalog,PresetEditProtocol}.swift "${shortcut_sources[@]}" \
            "$root/Sources/ShuttleApp/Settings/SettingsDriver.swift" "$root/Sources/ShuttleShared/DriverStatusUpdates.swift" \
            "$root"/Sources/ShuttleApp/SettingsFiles/{AppleIntelligenceDraft,AppleIntelligenceDraftContext,AppleIntelligenceDraftIntent,AppleIntelligenceDraftModel,AppleIntelligenceDraftPlanner,AppleIntelligenceDraftReview,AppleIntelligenceDraftRouting,AppleIntelligenceDraftShortcuts,AssistantRequestSyntax,ShuttleAssistantSpecialistModel,ShuttleAssistantSpecialistProfiles,ShuttleAssistantSpecialists,ShuttleRequestGrounding,PresetEditFocusPlanner,PresetEditPlanner,PresetEditTransaction}.swift
        compile_test ShuttleMCPTests "${bindings_sources[@]}" "$driver_settings_source" \
            "$root"/Sources/ShuttleShared/{PresetCatalog,PresetEditProtocol}.swift \
            "${shortcut_sources[@]}" "${settings_format_sources[@]}" "${mcp_sources[@]}"

        preset_sources=("${bindings_sources[@]}"
            "$root"/Sources/ShuttleApp/SettingsFiles/{UlanziPresetArchive,UlanziStudioPreset}.swift)
        compile_test StudioPresetTests "${preset_sources[@]}"
        compile_test StudioShuttleImportTests "${preset_sources[@]}" "$driver_settings_source" \
            "$root"/Sources/ShuttleApp/SettingsFiles/{SettingsFiles,LegacyV4,LegacyV5,StudioShuttleImport}.swift
        compile_test DriverSettingsTests "${bindings_sources[@]}" "$driver_settings_source" "$history_source" \
            "$root"/Sources/ShuttleShared/{AppIconChoice,AppShortcut,DriverIPC,DriverStatusUpdates}.swift \
            "$root/Sources/ShuttleDriver/Runtime/RuntimeMappings.swift" \
            "$root/Sources/ShuttleApp/DriverSetup/DriverInstaller.swift" "$root/Sources/ShuttleApp/Settings/AppPreferences.swift" \
            "$root/Sources/ShuttleApp/Mappings/DiagramPreview.swift"

        result=0
        for suite in "${suites[@]}"; do
            if [[ "$suite" == SettingsFilesTests ]]; then
                run_test_suite "$suite" "$@" || result=1
            else
                run_test_suite "$suite" || result=1
            fi
        done
        if "$coverage"; then write_test_coverage || result=1; fi
        exit "$result"
        ;;
    *)
        printf 'Usage: %s [app [universal|apple-silicon|intel]|probe|test [--coverage] [fixture ...]]\n' "$0" >&2
        exit 2
        ;;
esac
