#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
output="${1:-$root/build/Shuttle OSS User Guide.pdf}"

if [[ "$#" -gt 1 || "$output" != *.pdf ]]; then
    printf 'Usage: %s [output.pdf]\n' "$0" >&2
    exit 2
fi

for tool in pandoc typst; do
    if ! command -v "$tool" >/dev/null; then
        printf 'The PDF guide requires Pandoc 3.6 or later and Typst. Install both with brew install pandoc typst.\n' >&2
        exit 1
    fi
done

system_font='SF NS'
if ! typst fonts | grep -Fx "$system_font" >/dev/null; then
    printf 'The PDF guide requires the macOS system font (%s).\n' "$system_font" >&2
    exit 1
fi

mkdir -p "$(dirname "$output")"
pandoc "$root/docs/UserGuide.md" \
    --from=markdown --to=typst --pdf-engine=typst \
    --resource-path="$root/docs" \
    --shift-heading-level-by=-1 \
    --toc --toc-depth=2 \
    --metadata=lang:en \
    --variable=papersize:a4 \
    --variable="mainfont:$system_font" \
    --variable=fontsize:11pt \
    --variable='page-numbering:1 / 1' \
    --variable=linkcolor:285c80 \
    --metadata-file=/dev/stdin \
    --output="$output" <<'YAML'
margin:
  x: 22mm
  y: 21mm
YAML
printf '%s\n' "$output"
