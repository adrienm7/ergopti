# tray (Windows)

## Purpose

Everything the driver asks of Windows for its notification-area icons and the
look of its menus. The rows themselves are built elsewhere, from the shared menu
manifest.

AutoHotkey ships the icon and the menu: `A_TrayMenu` is a live `Menu` object from
the moment the script starts and `TraySetIcon()` sets the icon. There is no
protocol to host, unlike Linux, whose icon is a D-Bus object (see
`linux/tray/adapters/`). What stands here is the port over that menu, and what
AutoHotkey does not offer.

## Files

| File                   | What it does                                                        |
| ---------------------- | ------------------------------------------------------------------- |
| `menu.ahk`             | The `TrayMenu` port over `A_TrayMenu` and `TraySetIcon()`           |
| `menu_font.ahk`        | Draws the rows in the reading font, when the user chose one         |
| `menu_style.ahk`       | The rounded corners, the border and the dark theme of the menus     |
| `notify_icon.ahk`      | One more icon beside AutoHotkey's, which shows a short number       |
| `startup_click.ahk`    | Whether a click made while the application starts may open the menu |
| `startup_commands.ahk` | Keeps a command chosen from the first menu until its owner is ready |
