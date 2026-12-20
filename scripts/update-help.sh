#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
locale="${1:-en}"
source_file="$root/docs/UserGuide.md"
if [[ "$locale" != en ]]; then
    source_file="$root/docs/UserGuide.$locale.md"
fi
if [[ $# -gt 1 || ! "$locale" =~ ^[a-zA-Z0-9_-]+$ || ! -f "$source_file" ]]; then
    printf 'Usage: %s [language-code] (requires a matching guide in docs/)\n' "$0" >&2
    exit 2
fi
output="$root/Resources/ShuttleOSS.help/Contents/Resources/$locale.lproj/index.html"

if ! command -v pandoc >/dev/null; then
    printf 'Updating the Help book requires Pandoc. Install it with brew install pandoc.\n' >&2
    exit 1
fi

mkdir -p "$(dirname "$output")"
pandoc "$source_file" --from=markdown --to=html5 --standalone \
    --template="$root/docs/help/template.html" --toc --toc-depth=2 --wrap=none \
    --output="$output"
