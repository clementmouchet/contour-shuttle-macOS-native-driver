#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
output="$root/Resources/ShuttleOSS.help/Contents/Resources/en.lproj/index.html"

if ! command -v pandoc >/dev/null; then
    printf 'Updating the Help book requires Pandoc. Install it with brew install pandoc.\n' >&2
    exit 1
fi

mkdir -p "$(dirname "$output")"
pandoc "$root/docs/UserGuide.md" --from=markdown --to=html5 --standalone \
    --template="$root/docs/help/template.html" --toc --toc-depth=2 --wrap=none \
    --output="$output"
