#!/bin/sh
# Install the leenx icon repair for the current user.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
bindir="$HOME/.local/bin"
unitdir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
enable=1
for arg in "$@"; do
    case "$arg" in
        --no-enable) enable=0 ;;
        -h|--help) echo "usage: $0 [--no-enable]"; exit 0 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

mkdir -p "$bindir" "$unitdir"
install -m 755 "$here/leenx" "$here/leenx-fix-icons" "$bindir/"
install -m 644 "$here/systemd/leenx-icons.path" "$here/systemd/leenx-icons.service" "$unitdir/"

echo "installed $bindir/leenx and $bindir/leenx-fix-icons"
if [ "$enable" -eq 1 ]; then
    systemctl --user daemon-reload
    systemctl --user enable --now leenx-icons.path
    echo "enabled leenx-icons.path"
fi
"$bindir/leenx-fix-icons" --apply
