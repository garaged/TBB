#!/usr/bin/env bash
set -euo pipefail

source_path="Assets.xcassets/AppIcon.appiconset/IconSource.svg"
output_path="Assets.xcassets/AppIcon.appiconset/Icon-1024.png"

test -f "$source_path"
sips -s format png -z 1024 1024 "$source_path" --out "$output_path" >/dev/null

watch_source="Apps/TBBWatch/Assets.xcassets/AppIcon.appiconset/IconSource.svg"
watch_output="Apps/TBBWatch/Assets.xcassets/AppIcon.appiconset/Icon-1024.png"
test -f "$watch_source"
sips -s format png -z 1024 1024 "$watch_source" --out "$watch_output" >/dev/null

