#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
output_dir="$project_dir/.build/app-bundle"
app_dir="$output_dir/Desktop Zones.app"

cd "$project_dir"
swift build -c release
bin_dir=$(swift build -c release --show-bin-path)
"$script_dir/build-icon.sh" >/dev/null

# Sign and verify a clean staged bundle before replacing the output.
stage=$(mktemp -d "$output_dir/.bundle.XXXXXX")
staged_app="$stage/Desktop Zones.app"
cleanup() {
    local exit_code=$?
    trap - EXIT
    if [[ $exit_code -ne 0 && -d "$stage/previous.app" ]]; then
        if [[ ! -e "$app_dir" && ! -L "$app_dir" ]] &&
            mv -h "$stage/previous.app" "$app_dir" &&
            [[ ! -L "$app_dir" && ! -e "$stage/previous.app" ]]; then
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
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"
cp "$bin_dir/DesktopZones" "$staged_app/Contents/MacOS/DesktopZones"
cp "$project_dir/Resources/Info.plist" "$staged_app/Contents/Info.plist"
cp "$output_dir/AppIcon.icns" "$staged_app/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$staged_app"
codesign --verify --deep --strict "$staged_app"
if [[ -L "$app_dir" || ( -e "$app_dir" && ! -d "$app_dir" ) ]]; then
    echo "Unexpected bundle output path: $app_dir" >&2
    exit 1
fi
if [[ -d "$app_dir" ]]; then
    previous_id=$(/usr/bin/stat -f '%d:%i' "$app_dir")
    mv -h "$app_dir" "$stage/previous.app"
    [[ ! -L "$stage/previous.app" && "$(/usr/bin/stat -f '%d:%i' "$stage/previous.app")" == "$previous_id" ]]
fi
staged_id=$(/usr/bin/stat -f '%d:%i' "$staged_app")
[[ ! -e "$app_dir" && ! -L "$app_dir" ]]
mv -h "$staged_app" "$app_dir"
# mv can treat an unexpectedly existing directory as a container.
# Verify the published directory itself, not just the command exit status.
[[ ! -L "$app_dir" && "$(/usr/bin/stat -f '%d:%i' "$app_dir")" == "$staged_id" ]]
codesign --verify --deep --strict "$app_dir"
echo "$app_dir"
