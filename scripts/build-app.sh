#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
output_dir="$project_dir/.build/app-bundle"
app_dir="$output_dir/Desktop Zones.app"

cd "$project_dir"
swift build -c release
"$script_dir/build-icon.sh" >/dev/null

# Sign and verify a clean staged bundle before replacing the output.
stage=$(mktemp -d "$output_dir/.bundle.XXXXXX")
staged_app="$stage/Desktop Zones.app"
cleanup() {
    local exit_code=$?
    trap - EXIT
    if [[ $exit_code -ne 0 && -d "$stage/previous.app" ]]; then
        if [[ ! -e "$app_dir" && ! -L "$app_dir" ]] &&
            mv "$stage/previous.app" "$app_dir"; then
            :
        else
            echo "Previous build retained at: $stage/previous.app" >&2
            exit "$exit_code"
        fi
    fi
    rm -rf -- "$stage"
    exit "$exit_code"
}
trap cleanup EXIT
mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"
cp "$project_dir/.build/release/DesktopZones" "$staged_app/Contents/MacOS/DesktopZones"
cp "$project_dir/Resources/Info.plist" "$staged_app/Contents/Info.plist"
cp "$output_dir/AppIcon.icns" "$staged_app/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$staged_app"
codesign --verify --deep --strict "$staged_app"
if [[ -L "$app_dir" || ( -e "$app_dir" && ! -d "$app_dir" ) ]]; then
    echo "Unexpected bundle output path: $app_dir" >&2
    exit 1
fi
if [[ -d "$app_dir" ]]; then
    mv "$app_dir" "$stage/previous.app"
fi
[[ ! -e "$app_dir" && ! -L "$app_dir" ]]
mv "$staged_app" "$app_dir"
echo "$app_dir"
