#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
output="${1:-$root/docs/images}"
if [[ $# -gt 1 ]]; then
    printf 'Usage: %s [output-directory]\n' "$0" >&2
    exit 2
fi

mkdir -p "$root/build"
work="$(mktemp -d "$root/build/.screenshots.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir "$work/images"
cp "$root/scripts/DocumentationScreenshots.swift" "$work/main.swift"

sdk="$(xcrun --sdk macosx --show-sdk-path)"
sdk_version="$(xcrun --sdk macosx --show-sdk-version)"
options=(-D DOCUMENTATION_SCREENSHOTS)
if [[ "${sdk_version%%.*}" -ge 26 ]]; then
    options+=(-D HAS_LIQUID_GLASS)
fi
sources=("$root"/Sources/ShuttleCore/ShuttleReport.swift)
for source in "$root"/Sources/ShuttleApp/*.swift; do
    case "${source##*/}" in
        ActionOutput.swift|DesktopSystemControls.swift|Driver.swift|EnergySystemControls.swift|SessionSystemControls.swift|SystemAudio.swift|main.swift) ;;
        *) sources+=("$source") ;;
    esac
done

xcrun swiftc -sdk "$sdk" -module-cache-path "$root/build/.module-cache" \
    -target "$(uname -m)-apple-macosx15.0" -whole-module-optimization \
    "${options[@]}" "${sources[@]}" "$work/main.swift" -o "$work/capture"
"$work/capture" "$work/images"

mkdir -p "$output"
cp "$work/images/"*.png "$output/"
printf 'Screenshots saved to %s\n' "$output"
