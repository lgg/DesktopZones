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
verification_dir=$(mktemp -d "$project_dir/build/.verify.XXXXXX")
trap 'rm -f -- "$temporary_archive"; rm -rf -- "$verification_dir"' EXIT
archive_path="$project_dir/build/Desktop-Zones-$version.zip"
[[ ! -L "$archive_path" && ( ! -e "$archive_path" || -f "$archive_path" ) ]]
ditto -c -k --keepParent "$app_path" "$temporary_archive"
/usr/bin/unzip -tq "$temporary_archive" >/dev/null
ditto -x -k "$temporary_archive" "$verification_dir"
extracted_app="$verification_dir/Desktop Zones.app"
codesign --verify --deep --strict "$extracted_app"
cmp "$app_path/Contents/MacOS/DesktopZones" "$extracted_app/Contents/MacOS/DesktopZones"
cmp "$app_path/Contents/Info.plist" "$extracted_app/Contents/Info.plist"
cmp "$app_path/Contents/Resources/AppIcon.icns" "$extracted_app/Contents/Resources/AppIcon.icns"
archive_id=$(/usr/bin/stat -f '%d:%i' "$temporary_archive")
[[ ! -L "$archive_path" && ( ! -e "$archive_path" || -f "$archive_path" ) ]]
mv -fh "$temporary_archive" "$archive_path"
[[ -f "$archive_path" && ! -L "$archive_path" && "$(/usr/bin/stat -f '%d:%i' "$archive_path")" == "$archive_id" ]]

echo "Desktop Zones $version release verification passed"
echo "$archive_path"
