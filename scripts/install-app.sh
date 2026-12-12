#!/bin/zsh
set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
source_app="$project_dir/.build/app-bundle/Desktop Zones.app"
install_root="$HOME/Applications"
installed_app="$install_root/Desktop Zones.app"
state_helper="$script_dir/install-state.py"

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
        python3 "$state_helper" bundle-identity "$installed_app"
    fi
}
verify_destination >/dev/null
stage=$(mktemp -d "$install_root/.desktop-zones-install.XXXXXX")
staged_app="$stage/Desktop Zones.app"
backup_dir=""
previous_id=""
staged_id=""
transaction_started=0
cleanup() {
    local exit_code=$?
    trap - EXIT
    if [[ $exit_code -ne 0 && $transaction_started -eq 1 ]]; then
        local backup_app=""
        if [[ -n "$backup_dir" ]]; then backup_app="$backup_dir/Desktop Zones.app"; fi
        if python3 "$state_helper" rollback "$installed_app" "$staged_app" "$staged_id" "$backup_app" "$previous_id"; then
            if [[ -n "$previous_id" ]]; then
                if codesign --verify --deep --strict "$installed_app"; then
                    echo "Previous application restored and signature verified." >&2
                else
                    echo "Previous bundle restored by identity; its signature requires review." >&2
                fi
            fi
        else
            echo "Automatic rollback refused; inspect the retained paths before retrying." >&2
        fi
    fi
    if [[ -n "$backup_dir" ]]; then
        rmdir "$backup_dir" 2>/dev/null || echo "Rollback retained at: $backup_dir" >&2
    fi
    # Never recursively delete a replaced staging path or failed bundle.
    rmdir "$stage" 2>/dev/null || echo "Staging retained at: $stage" >&2
    exit "$exit_code"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
ditto "$source_app" "$staged_app"
staged_id=$(python3 "$state_helper" bundle-identity "$staged_app" signed)
if pgrep -u "$(id -u)" -x DesktopZones >/dev/null; then
    echo "Desktop Zones started during installation; quit and retry." >&2
    exit 1
fi
previous_id=$(verify_destination)
if [[ -n "$previous_id" ]]; then
    backup_dir=$(mktemp -d "$install_root/.desktop-zones-rollback.XXXXXX")
fi
transaction_started=1
if [[ -n "$previous_id" ]]; then
    python3 "$state_helper" move "$installed_app" "$backup_dir/Desktop Zones.app" "$previous_id"
fi
python3 "$state_helper" move "$staged_app" "$installed_app" "$staged_id"
[[ "$(python3 "$state_helper" bundle-identity "$installed_app" signed)" == "$staged_id" ]]
if [[ -n "$backup_dir" ]]; then
    echo "Rollback: $backup_dir/Desktop Zones.app" >&2
fi
echo "$installed_app"
