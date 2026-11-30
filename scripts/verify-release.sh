#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
app_path="$project_dir/.build/app-bundle/Desktop Zones.app"

"$script_dir/run-tests.sh"
"$script_dir/build-app.sh" >/dev/null
codesign --verify --deep --strict "$app_path"

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
    "$app_path/Contents/Info.plist")
icon_name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' \
    "$app_path/Contents/Info.plist")
test "$icon_name" = "AppIcon"
test -s "$app_path/Contents/Resources/AppIcon.icns"

# Keep the final archive rename on the destination filesystem.
mkdir -p "$project_dir/build"
temporary_archive=$(mktemp "$project_dir/build/.Desktop-Zones-$version.XXXXXX")
trap 'rm -f -- "$temporary_archive"' EXIT
archive_path="$project_dir/build/Desktop-Zones-$version.zip"
ditto -c -k --keepParent "$app_path" "$temporary_archive"
mv -f "$temporary_archive" "$archive_path"

echo "Desktop Zones $version release verification passed"
echo "$archive_path"
