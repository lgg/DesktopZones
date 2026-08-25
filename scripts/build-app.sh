#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
output_dir="$project_dir/.build/app-bundle"
app_dir="$output_dir/Desktop Zones.app"

cd "$project_dir"
swift build -c release
"$script_dir/build-icon.sh" >/dev/null

mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp "$project_dir/.build/release/DesktopZones" "$app_dir/Contents/MacOS/DesktopZones"
cp "$project_dir/Resources/Info.plist" "$app_dir/Contents/Info.plist"
cp "$output_dir/AppIcon.icns" "$app_dir/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$app_dir"
echo "$app_dir"
