#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
capture_mode=automatic
capture_sets=(guide)
while [[ $# -gt 0 ]]; do
    case "$1" in
        --native) capture_mode=native ;;
        --site) capture_sets=(site) ;;
        --all) capture_sets=(guide site) ;;
        *) break ;;
    esac
    shift
done
if [[ $# -gt 1 ]]; then
    printf 'Usage: %s [--native] [--site | --all] [output-directory]\n' "$0" >&2
    exit 2
fi

mkdir -p "$root/build"
work="$(mktemp -d "$root/build/.screenshots.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
for capture_set in "${capture_sets[@]}"; do
    mkdir -p "$work/images/$capture_set"
done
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
"$work/capture" "$work/images" "$capture_mode" "${capture_sets[@]}"

for capture_set in "${capture_sets[@]}"; do
    case "$capture_set" in
        guide) output="${1:-$root/docs/images}" ;;
        site) output="${1:-$root/site/images}" ;;
    esac
    mkdir -p "$output"
    cp "$work/images/$capture_set/"*.png "$output/"
    printf 'Screenshots saved to %s\n' "$output"
done
