#!/bin/zsh

set -euo pipefail

script_dir="${0:A:h}"
project_dir="${script_dir:h}"
source_app="$project_dir/.build/app-bundle/Desktop Zones.app"
install_root="$HOME/Applications"
installed_app="$install_root/Desktop Zones.app"
rollback_app="$install_root/Desktop Zones.previous.app"

"$script_dir/build-app.sh" >/dev/null
mkdir -p "$install_root"

pkill -TERM -x DesktopZones 2>/dev/null || true
for attempt in {1..10}; do
    if ! pgrep -x DesktopZones >/dev/null; then
        break
    fi
    sleep 0.2
done
if pgrep -x DesktopZones >/dev/null; then
    echo "Desktop Zones is still running; quit it and run the installer again." >&2
    exit 1
fi

if [[ -d "$installed_app" ]]; then
    if [[ -d "$rollback_app" ]]; then
        timestamp=$(date +%Y%m%d-%H%M%S)
        trash_dir="$HOME/.Trash"
        mkdir -p "$trash_dir"
        mv "$rollback_app" "$trash_dir/Desktop Zones.previous-replaced-$timestamp.app"
    fi
    mv "$installed_app" "$rollback_app"
fi

ditto "$source_app" "$installed_app"
echo "$installed_app"
