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
rm -f "$output"/downloads/{shuttle-oss.dmg,shuttle-oss-apple-silicon.dmg,shuttle-oss-intel.dmg,user-guide.pdf}

show_actions_link=true
has_apple_silicon=false
has_intel=false
has_pdf=false
if [[ -s "$distribution/Shuttle OSS (Apple silicon).dmg" ]]; then
    cp "$distribution/Shuttle OSS (Apple silicon).dmg" "$output/downloads/shuttle-oss-apple-silicon.dmg"
    has_apple_silicon=true
    show_actions_link=false
fi
if [[ -s "$distribution/Shuttle OSS (Intel).dmg" ]]; then
    cp "$distribution/Shuttle OSS (Intel).dmg" "$output/downloads/shuttle-oss-intel.dmg"
    has_intel=true
    show_actions_link=false
fi
if [[ -s "$distribution/Shuttle OSS User Guide.pdf" ]]; then
    cp "$distribution/Shuttle OSS User Guide.pdf" "$output/downloads/user-guide.pdf"
    has_pdf=true
fi

pandoc /dev/null --from=markdown --to=html5 --standalone \
    --metadata='title:Shuttle OSS for macOS' --metadata="show-actions-link:$show_actions_link" \
    --metadata="has-apple-silicon:$has_apple_silicon" --metadata="has-intel:$has_intel" --metadata="has-pdf:$has_pdf" \
    --template="$root/site/index.html" --output="$output/index.html"

pandoc "$root/docs/UserGuide.md" --from=markdown --to=html5 --standalone \
    --metadata='title:Shuttle OSS User Guide' --metadata="has-pdf:$has_pdf" \
    --template="$root/site/guide.html" --toc --toc-depth=2 \
    --output="$output/guide.html"

printf '%s\n' "$output"
