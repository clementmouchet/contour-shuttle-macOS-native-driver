#!/bin/bash
set -euo pipefail

if [[ $# != 2 || ! -d "$1" || "$2" != *.dmg ]]; then
    printf 'Usage: %s "path/to/Shuttle OSS.app" path/to/installer.dmg\n' "$0" >&2
    exit 2
fi
if [[ -d "$2" ]]; then
    printf 'Output path is a directory: %s\n' "$2" >&2
    exit 2
fi
if ! command -v dmgbuild >/dev/null; then
    printf 'Install dmgbuild==1.6.7 and add it to PATH before packaging.\n' >&2
    exit 1
fi

scripts="$(cd "$(dirname "$0")" && pwd -P)"
app="$(cd "$1" && pwd -P)"
app_name="$(basename "$app")"
app_architectures="$(xcrun lipo -archs "$app/Contents/MacOS/ContourShuttle")"
driver_architectures="$(xcrun lipo -archs "$app/Contents/Library/LoginItems/Shuttle OSS Driver.app/Contents/MacOS/ShuttleDriver")"
if [[ "$app_architectures" != "$driver_architectures" ]]; then
    printf 'Settings and the bundled driver must support the same architectures.\n' >&2
    exit 1
fi
case "$app_architectures" in
    arm64) volume_name='Shuttle OSS (Apple silicon)' ;;
    x86_64) volume_name='Shuttle OSS (Intel)' ;;
    *) volume_name='Shuttle OSS' ;;
esac
mkdir -p "$(dirname "$2")"
output="$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")"

work="$(mktemp -d "$(dirname "$output")/.package-dmg.XXXXXXXX")"
mount_point="$work/mount"
mounted=false
cleanup() {
    if "$mounted"; then
        hdiutil detach -quiet "$mount_point" || hdiutil detach -force -quiet "$mount_point" || return
    fi
    rm -rf "$work"
}
trap cleanup EXIT

codesign --verify --deep --strict --all-architectures "$app"
xcrun swift -module-cache-path "$work/module-cache" "$scripts/dmg-background.swift" "$work"
tiffutil -cathidpicheck "$work/background.png" "$work/background@2x.png" -out "$work/background.tiff"

image="$work/Shuttle OSS.dmg"
dmgbuild -s "$scripts/dmg-layout.py" -D "app=$app" -D "background=$work/background.tiff" "$volume_name" "$image"
hdiutil verify "$image"

mkdir "$mount_point"
hdiutil attach -quiet -readonly -nobrowse -noverify -mountpoint "$mount_point" "$image"
mounted=true
if [[ "$(readlink "$mount_point/Applications")" != /Applications ||
      ! -s "$mount_point/.DS_Store" || ! -s "$mount_point/.background.tiff" ]]; then
    printf 'Disk image is missing its Applications shortcut or Finder layout.\n' >&2
    exit 1
fi
codesign --verify --deep --strict --all-architectures "$mount_point/$app_name"
hdiutil detach -quiet "$mount_point"
mounted=false

mv -f "$image" "$output"
printf '%s\n' "$output"
