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
state_helper="$script_dir/install-state.py"
previous_id=""
staged_id=""
transaction_started=0
cleanup() {
    local exit_code=$?
    trap - EXIT
    if [[ $exit_code -ne 0 && $transaction_started -eq 1 ]]; then
        if ! python3 "$state_helper" rollback "$app_dir" "$staged_app" "$staged_id" "$stage/previous.app" "$previous_id"; then
            echo "Rollback refused; inspect retained build paths." >&2
        fi
    fi
    # Never recursively delete an unknown or independently replaced bundle.
    rmdir "$stage" 2>/dev/null || echo "Build evidence retained at: $stage" >&2
    exit "$exit_code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
mkdir -p "$staged_app/Contents/MacOS" "$staged_app/Contents/Resources"
cp "$bin_dir/DesktopZones" "$staged_app/Contents/MacOS/DesktopZones"
cp "$project_dir/Resources/Info.plist" "$staged_app/Contents/Info.plist"
cp "$output_dir/AppIcon.icns" "$staged_app/Contents/Resources/AppIcon.icns"
staged_id=$(python3 "$state_helper" bundle-identity "$staged_app")
codesign --force --deep --sign - "$staged_app"
[[ "$(python3 "$state_helper" bundle-identity "$staged_app" signed)" == "$staged_id" ]]
if [[ -L "$app_dir" || ( -e "$app_dir" && ! -d "$app_dir" ) ]]; then
    echo "Unexpected bundle output path: $app_dir" >&2
    exit 1
fi
if [[ -d "$app_dir" ]]; then
    previous_id=$(python3 "$state_helper" bundle-identity "$app_dir")
fi
transaction_started=1
if [[ -n "$previous_id" ]]; then
    python3 "$state_helper" move "$app_dir" "$stage/previous.app" "$previous_id"
fi
python3 "$state_helper" move "$staged_app" "$app_dir" "$staged_id"
[[ "$(python3 "$state_helper" bundle-identity "$app_dir" signed)" == "$staged_id" ]]
echo "$app_dir"
