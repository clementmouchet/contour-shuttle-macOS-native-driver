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

guide_screenshots=("$root/docs/images/"{pro-v2-mapping,xpress-shortcuts,shuttle-transitions,import-profiles}.png)
feature_screenshots=("$root/site/images/"{app-profiles,macro-editor,shuttle-combinations}.png)
image_dimensions=()
for png in "${guide_screenshots[@]}" "${feature_screenshots[@]}"; do
    screenshot="${png##*/}"
    screenshot="${screenshot%.png}"
    if [[ ! -s "$png" ]]; then
        printf 'Missing screenshot %s. See ./scripts/capture-screenshots.sh.\n' "$png" >&2
        exit 1
    fi
    # PNG stores its pixel dimensions as two big-endian 32-bit integers here.
    read -r w1 w2 w3 w4 h1 h2 h3 h4 <<< "$(od -An -j 16 -N 8 -tu1 "$png")"
    width=$(( (w1 << 24) + (w2 << 16) + (w3 << 8) + w4 ))
    height=$(( (h1 << 24) + (h2 << 16) + (h3 << 8) + h4 ))
    if [[ "$width" -le 0 || "$height" -le 0 ]]; then
        printf 'Invalid screenshot dimensions in %s.\n' "$png" >&2
        exit 1
    fi
    image_dimensions+=(--metadata="$screenshot-width:$width" --metadata="$screenshot-height:$height")
done

mkdir -p "$output/assets" "$output/images" "$output/downloads"
cp "$root/site/site.css" "$root/site/feature-carousel.js" "$output/assets/"
cp "$root/Resources/AppIcon.svg" "$output/assets/icon.svg"
cp "$root"/docs/images/*.png "${feature_screenshots[@]}" "$output/images/"
for device in ShuttleXpress ShuttleProV2 ShuttleProV1; do
    # CSS must live inside each SVG when the browser loads it through an img element.
    awk -v styling="$root/site/device-preview.css" '
        NR == 1 {
            print
            print "  <style>"
            while ((getline rule < styling) > 0) print rule
            close(styling)
            print "  </style>"
            next
        }
        /<path id="(body|cable|button-[0-9]+)"/ { sub(/<path /, "<path pathLength=\"1\" ") }
        { print }
    ' "$root/Resources/$device.svg" > "$output/assets/$device.svg"
done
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
    "${image_dimensions[@]}" \
    --template="$root/site/index.html" --output="$output/index.html"

pandoc "$root/docs/UserGuide.md" --from=markdown --to=html5 --standalone \
    --metadata='title:Shuttle OSS User Guide' --metadata="has-pdf:$has_pdf" \
    --template="$root/site/guide.html" --toc --toc-depth=2 \
    --lua-filter="$root/site/link-screenshots.lua" \
    --output="$output/guide.html"

printf '%s\n' "$output"
