# tray (macOS)

## Purpose

Everything the driver asks of macOS for its menu bar item and the look of its
menu. The rows themselves are built elsewhere, from the shared menu manifest.

Hammerspoon owns the status item: `hs.menubar.new()` returns a live item and
`setMenu()` takes a Lua table of rows. There is no protocol to host, unlike
Linux, whose icon is a D-Bus object (see `linux/tray/adapters/`). What stands
here is the port over that item, and what Hammerspoon does not offer.

## Files

| File              | What it does                                                  |
| ----------------- | ------------------------------------------------------------- |
| `menu.lua`        | The `TrayMenu` port over `hs.menubar`                         |
| `menu_font.lua`   | Draws the titles in the reading font, when the user chose one |
| `menu_window.lua` | Reads where the open menu stands, to center the header        |
