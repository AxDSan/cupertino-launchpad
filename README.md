# Launchpad for KDE Plasma 6

An iOS-style, full-screen app launcher for KDE Plasma 6, with app folders, drag-to-group
and free arranging of the grid.

![Launchpad](docs/screenshot-home.png)

![A folder](docs/screenshot-folder.png)

## Features

- Full-screen launchpad on a global shortcut: search field, paged grid of every app in
  the launcher's own model, page dots, `←`/`→`/`PgUp`/`PgDn` and the mouse wheel.
- **Folders.** Drag one app onto another to make a folder, or onto a folder to file it.
  Folder tiles show a 3×3 preview with a member-count badge; click to open the folder
  in place, rename it from its text field, or ungroup it from the context menu.
- **Rearrange freely.** Long-press an app (icons start to jiggle), then drag: the other
  icons make room as you go, and the new order is remembered. Folders can be dragged the
  same way, and apps inside an open folder can be rearranged too.
- **Drag out of a folder.** Drag a member past the folder's edge: the folder collapses,
  and dropping on empty space, an app or another folder decides what happens next.
- **Auto-group.** The background menu can group apps by vendor prefix or shared name
  (`ai.storyteller.*` → *Storyteller*, `org.kde.*` → *KDE*) and undo it again.
- Keyboard: type to search, `Enter` launches the first hit, `Esc` closes the folder,
  then leaves jiggle mode, then closes the launchpad.

## Install

```sh
./install.sh              # copy into ~/.local/share/plasma/plasmoids/
./install.sh --link       # or symlink, so edits in this checkout apply directly
systemctl --user restart plasma-plasmashell.service
```

Then add the **Launchpad** widget (Add Widgets → Launchpad) and give it a shortcut in
*System Settings → Shortcuts → Plasma*: the applet registers a global activation
shortcut, so it can be opened from anywhere. A left click on the widget also opens it.

Requires Plasma 6.0+ (`X-Plasma-API-Minimum-Version` 6.0) and Qt 6.5+.

## How it stores its state

Per-applet KConfigXT entries in `contents/config/main.xml`:

| Key | Contents |
|---|---|
| `folders` | JSON list of `{ id, name, apps: [<desktop file url>, …] }` |
| `order` | JSON list of home-screen keys: `a:<desktop file url>` for apps, `f:<folder id>` for folders |

Both are written by the applet itself. Apps that are not in `order` yet are appended:
new folders in front, newly installed apps at the end, so a fresh install still shows
something sensible.

## Layout details

- The grid is laid out by hand (no `Grid`/`Flow`), so cells can glide to new slots.
  Cells carrying pointer handlers are enabled/disabled individually rather than by
  disabling their container: disabling the whole strip made every `Kirigami.Icon`
  re-render in its disabled state, which cost several hundred milliseconds per open.
- Each folder's page is created once and only shown/hidden, and the panel is scaled
  from the folder tile's size instead of fading. Both were done to remove the frames
  dropped when a folder opened or closed.
- While a folder is open only its own page exists visually, so opening is a matter of
  a scale and an opacity, not of building icons.

## Fork

This is a fork of the KDE Store plasmoid **org.cupertino.launchpad 2.1**
(author "Cupertino", GPL-2.0-or-later). Folder support, free arranging, drag handling,
the folder animation and the performance work above are changes on top of it; the
pristine upstream `main.qml` is kept in [`upstream/main.qml.orig`](upstream/main.qml.orig)
for diffing.

## Full desktop

The rest of the look this widget belongs to — Plasma and GTK themes, window
decorations, icons, cursors, Kvantum styles and the menubar + dock panel layout —
lives in **[AxDSan/cupertino-desktop](https://github.com/AxDSan/cupertino-desktop)**.

## Companion: `extras/leenx-icons`

A small utility that repairs the `.desktop` files written by the **Leenx Installer**,
which omits `Icon=`/`StartupWMClass=` and never installs the icon an AppImage carries,
leaving generic tiles in the launcher and in the task bar. It installs the image into
`~/.local/share/icons/hicolor` (≤512 px, the largest size the theme scans), sets both
keys, and a systemd path unit reruns it whenever `~/.local/share/applications` changes.

See [`extras/leenx-icons/README.md`](extras/leenx-icons/README.md).

## Licence

GPL-2.0-or-later, see [`LICENSE`](LICENSE).
