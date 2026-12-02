#!/bin/sh
# Install the Launchpad plasmoid for the current user.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
dest="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/org.cupertino.launchpad"
link=0
for arg in "$@"; do
    case "$arg" in
        --link) link=1 ;;
        -h|--help)
            echo "usage: $0 [--link]"
            echo "  --link  symlink the checkout instead of copying (for development)"
            exit 0 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

rm -rf "$dest"
mkdir -p "$(dirname "$dest")"
if [ "$link" -eq 1 ]; then
    ln -s "$here/plasmoid" "$dest"
    echo "linked $dest -> $here/plasmoid"
else
    cp -R "$here/plasmoid" "$dest"
    echo "installed to $dest"
fi
echo "restart the shell to load it: systemctl --user restart plasma-plasmashell.service"
