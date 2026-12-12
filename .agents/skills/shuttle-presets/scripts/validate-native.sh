#!/bin/bash
set -euo pipefail

if [[ $# -eq 0 ]]; then
    printf 'Usage: %s FILE.contourshuttle [FILE.contourshuttle ...]\n' "$0" >&2
    exit 2
fi
if [[ "$(uname -s)" != Darwin ]] || ! xcrun --find swiftc >/dev/null 2>&1; then
    printf 'Native codec validation requires macOS and the Swift command-line tools.\n' >&2
    exit 2
fi

root="$(git rev-parse --show-toplevel 2>/dev/null)" || {
    printf 'Run this validator from a Shuttle OSS checkout.\n' >&2
    exit 2
}
if [[ ! -f "$root/Sources/ShuttleApp/SettingsFiles/SettingsFiles.swift" ]]; then
    printf 'Run this validator from a Shuttle OSS checkout.\n' >&2
    exit 2
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/shuttle-preset-validation.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation

var failed = false
for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    do {
        guard try SettingsFormat(url: url) == .native else {
            throw SettingsFileError.invalidFormat
        }
        let settings = try SettingsFormat.native.decode(Data(contentsOf: url)).settings
        let encoded = try SettingsFormat.native.encode(settings)
        let roundTrip = try SettingsFormat.native.decode(encoded.data).settings
        guard settings == roundTrip else { throw SettingsFileError.invalidFormat }

        let macroCount = settings.macros?.count ?? 0
        print("\(path) — \(settings.profiles.count) profiles, \(settings.defaults.count) default device maps, \(macroCount) macros")
    } catch {
        fputs("\(path) — \(error.localizedDescription)\n", stderr)
        failed = true
    }
}
exit(failed ? EXIT_FAILURE : EXIT_SUCCESS)
SWIFT

xcrun swiftc -module-cache-path "$work/module-cache" -target "$(uname -m)-apple-macosx15.0" \
    -whole-module-optimization \
    "$root/Sources/ShuttleCore/ShuttleReport.swift" \
    "$root"/Sources/ShuttleShared/{Bindings,ShuttleCombinations}.swift \
    "$root"/Sources/ShuttleApp/SettingsFiles/{SettingsFiles,LegacyV4,LegacyV5}.swift \
    "$work/main.swift" -o "$work/validate-native"
"$work/validate-native" "$@"
