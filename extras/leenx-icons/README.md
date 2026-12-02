# leenx-icons

`leenx` (here) is a dispatcher for the Leenx Installer's CLI/GUI: bare invocation opens
the GUI, anything else goes to the CLI, and after a successful `install` it runs the
icon repair below.

`leenx-fix-icons` repairs the launchers Leenx writes. Leenx emits
`Name`/`Exec`/`Comment`/`Categories` but no `Icon=` and no `StartupWMClass=`, and it
never installs the icon the AppImage carries as `.DirIcon` — so installed apps show up
as generic tiles in the launcher, task manager and the Launchpad.

What it does, for each launcher that points at an AppImage under `~/.local/bin`:

1. unpacks the icon next to the AppImage (squashfs `.DirIcon`, or the largest icon in
   the AppImage's own icon theme) and copies it into
   `~/.local/share/icons/hicolor/<size>/apps/<name>.png` at every standard size, capped
   at 512 px — the largest size a hicolor theme scans;
2. sets `Icon=` to the installed icon name and `StartupWMClass=` to a class that matches
   the window (so the task manager and the launcher agree);
3. is idempotent: `--check` exits 1 while work is owed, `--apply` writes, the default is
   a dry run.

`systemd/leenx-icons.path` watches `~/.local/share/applications` and `~/.local/bin` and
runs the repair 3 s later (Leenx unpacks the icon after writing the launcher).

## Install

```sh
./install.sh
```

copies both scripts into `~/.local/bin`, installs the units into
`~/.config/systemd/user`, enables and starts the path unit, and runs `--apply` once.
Use `./install.sh --no-enable` to skip the unit.
