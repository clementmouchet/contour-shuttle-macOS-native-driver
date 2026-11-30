#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
capture_mode=automatic
capture_set=guide
while [[ $# -gt 0 ]]; do
    case "$1" in
        --native) capture_mode=native ;;
        --site) capture_set=site ;;
        *) break ;;
    esac
    shift
done
if [[ $# -gt 1 ]]; then
    printf 'Usage: %s [--native] [--site] [output-directory]\n' "$0" >&2
    exit 2
fi
default_output="$root/docs/images"
if [[ "$capture_set" == site ]]; then
    default_output="$root/site/images"
fi
output="${1:-$default_output}"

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
source "$root/scripts/source-files.sh"

xcrun swiftc -sdk "$sdk" -module-cache-path "$root/build/.module-cache" \
    -target "$(uname -m)-apple-macosx15.0" -whole-module-optimization \
    "${options[@]}" "${settings_sources[@]}" "$work/main.swift" -o "$work/capture"
"$work/capture" "$work/images" "$capture_mode" "$capture_set"

mkdir -p "$output"
cp "$work/images/"*.png "$output/"
printf 'Screenshots saved to %s\n' "$output"
