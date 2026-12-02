#!/bin/sh
# Static check for the QML; uses Qt 6's qmllint when present.
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
lint=/usr/lib64/qt6/bin/qmllint
[ -x "$lint" ] || lint=$(command -v qmllint || true)
[ -n "$lint" ] || { echo "qmllint not found" >&2; exit 1; }
exec "$lint" "$here/plasmoid/contents/ui/main.qml"
