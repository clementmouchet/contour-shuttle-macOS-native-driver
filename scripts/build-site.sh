#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
output="${1:-$root/build/site}"
distribution="${2:-$root/build/distribution}"

if [[ "$#" -gt 2 ]]; then
    printf 'Usage: %s [output-directory] [distribution-directory]\n' "$0" >&2
    exit 2
fi
if ! command -v pandoc >/dev/null; then
    printf 'The site build requires Pandoc. Install it with brew install pandoc.\n' >&2
    exit 1
fi

for screenshot in pro-v2-mapping xpress-shortcuts shuttle-transitions import-profiles; do
    if [[ ! -s "$root/docs/images/$screenshot.png" ]]; then
        printf 'Missing guide screenshot %s.png. Run ./scripts/capture-screenshots.sh.\n' "$screenshot" >&2
        exit 1
    fi
done

mkdir -p "$output/assets" "$output/images" "$output/downloads"
cp "$root/site/site.css" "$output/assets/site.css"
cp "$root/Resources/AppIcon.svg" "$output/assets/icon.svg"
cp "$root"/docs/images/*.png "$output/images/"

has_dmg=false
has_pdf=false
if [[ -s "$distribution/Shuttle OSS.dmg" ]]; then
    cp "$distribution/Shuttle OSS.dmg" "$output/downloads/shuttle-oss.dmg"
    has_dmg=true
fi
if [[ -s "$distribution/Shuttle OSS User Guide.pdf" ]]; then
    cp "$distribution/Shuttle OSS User Guide.pdf" "$output/downloads/user-guide.pdf"
    has_pdf=true
fi

pandoc /dev/null --from=markdown --to=html5 --standalone \
    --metadata='title:Shuttle OSS for macOS' --metadata="has-dmg:$has_dmg" --metadata="has-pdf:$has_pdf" \
    --template="$root/site/index.html" --output="$output/index.html"

pandoc "$root/docs/UserGuide.md" --from=markdown --to=html5 --standalone \
    --metadata='title:Shuttle OSS User Guide' --metadata="has-pdf:$has_pdf" \
    --template="$root/site/guide.html" --toc --toc-depth=2 \
    --output="$output/guide.html"

printf '%s\n' "$output"
