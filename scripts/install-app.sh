#!/bin/zsh
set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
source_app="$project_dir/.build/app-bundle/Desktop Zones.app"
install_root="$HOME/Applications"
installed_app="$install_root/Desktop Zones.app"

# Never terminate arbitrary processes based only on executable name.
if pgrep -u "$(id -u)" -x DesktopZones >/dev/null; then
    echo "Quit Desktop Zones before installing." >&2
    exit 1
fi
"$script_dir/build-app.sh" >/dev/null
mkdir -p "$install_root"

verify_destination() {
    if [[ -L "$installed_app" || ( -e "$installed_app" && ! -d "$installed_app" ) ]]; then
        echo "Unexpected install path: $installed_app" >&2
        return 1
    fi
    if [[ -d "$installed_app" ]]; then
        local bundle_id
        bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$installed_app/Contents/Info.plist") || return 1
        [[ "$bundle_id" == "com.steven.DesktopZones" ]] || {
            echo "Refusing to replace a different application: $installed_app" >&2
            return 1
        }
    fi
}
verify_destination
stage=$(mktemp -d "$install_root/.desktop-zones-install.XXXXXX")
staged_app="$stage/Desktop Zones.app"
backup_dir=""
cleanup() {
    local exit_code=$?
    trap - EXIT
    if [[ $exit_code -ne 0 && -n "$backup_dir" && -d "$backup_dir/Desktop Zones.app" ]]; then
        if [[ ! -e "$installed_app" && ! -L "$installed_app" ]] &&
            mv "$backup_dir/Desktop Zones.app" "$installed_app"; then
            rmdir "$backup_dir" 2>/dev/null || true
        else
            echo "Rollback retained at: $backup_dir/Desktop Zones.app" >&2
        fi
    fi
    rm -rf -- "$stage"
    exit "$exit_code"
}
trap cleanup EXIT
ditto "$source_app" "$staged_app"
codesign --verify --deep --strict "$staged_app"
if pgrep -u "$(id -u)" -x DesktopZones >/dev/null; then
    echo "Desktop Zones started during installation; quit and retry." >&2
    exit 1
fi
verify_destination
if [[ -d "$installed_app" ]]; then
    backup_dir=$(mktemp -d "$install_root/.desktop-zones-rollback.XXXXXX")
    mv "$installed_app" "$backup_dir/Desktop Zones.app"
fi
[[ ! -e "$installed_app" && ! -L "$installed_app" ]]
mv "$staged_app" "$installed_app"
if [[ -n "$backup_dir" ]]; then
    echo "Rollback: $backup_dir/Desktop Zones.app" >&2
fi
echo "$installed_app"
