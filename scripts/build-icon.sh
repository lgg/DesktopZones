#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
source_svg="$project_dir/Resources/AppIcon.svg"
output_icns="$project_dir/.build/app-bundle/AppIcon.icns"
temporary_dir=$(mktemp -d)
trap 'rm -rf "$temporary_dir"' EXIT
iconset_dir="$temporary_dir/AppIcon.iconset"
master_png="$temporary_dir/AppIcon-1024.png"

mkdir -p "$project_dir/.build/app-bundle" "$iconset_dir"
sips -s format png "$source_svg" --out "$master_png" >/dev/null

for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$master_png" \
        --out "$iconset_dir/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    sips -z "$retina" "$retina" "$master_png" \
        --out "$iconset_dir/icon_${size}x${size}@2x.png" >/dev/null
done

# Stage the icon on the output filesystem, then verify the published file.
icon_stage=$(mktemp -d "$project_dir/.build/app-bundle/.icon.XXXXXX")
trap 'rm -rf -- "$temporary_dir" "$icon_stage"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
staged_icns="$icon_stage/AppIcon.icns"
iconutil -c icns "$iconset_dir" -o "$staged_icns"
[[ -s "$staged_icns" && ! -L "$output_icns" && ( ! -e "$output_icns" || -f "$output_icns" ) ]]
icon_id=$(/usr/bin/stat -f '%d:%i' "$staged_icns")
mv -fh "$staged_icns" "$output_icns"
[[ -f "$output_icns" && ! -L "$output_icns" && "$(/usr/bin/stat -f '%d:%i' "$output_icns")" == "$icon_id" ]]
echo "$output_icns"
