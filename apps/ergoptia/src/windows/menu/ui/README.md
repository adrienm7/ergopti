# menu/ui (AutoHotkey)

## Purpose

Assembles the tray menu of the Windows driver. What the menu holds and in which order is data
(`common/menu/data/`, compiled into `menu_manifest.json`); `menu/engine/manifest_menu.ahk` draws it. The files here
supply what only the running driver knows: the submenus, the counters, the rows drawn once per entry.

The submenu of a feature lives with that feature (`<feature>/ui/menu/`), not here.

## Files

| File                             | What it holds                                                              |
| -------------------------------- | -------------------------------------------------------------------------- |
| `tray_menu.ahk`                  | The index: the globals of the menu, then an `#Include` of every builder    |
| `builder/menu_init.ahk`          | `initMenu`: the whole tray from the builders of the categories             |
| `builder/submenus.ahk`           | `InitSubMenus`, and the counters shown in the titles                       |
| `builder/engine.ahk`             | The rows shared by every category, and the switch of a setting by its path |
| `builder/rebuild.ahk`            | `RebuildTrayMenu`, `RebuildHotstringsLive` and the log level submenu       |
| `builder/hotstring_app_rows.ahk` | The applications without hotstrings, or with the personal ones only        |
| `builder/language_rows.ahk`      | The languages typed and the hotstrings never applied                       |
| `builder/tray_shortcut_hint.ahk` | The shortcut shown beside « Suspend », « Reload » and « Quit »             |
| `builder/actions.ahk`            | The rows that open a file: personal shortcuts, log folder, logs            |

## When the menu is built

Never on a click: the menu is ready before it opens. `BuildTrayMenuDeferred` (`core/lifecycle/engine/lifecycle.ahk`)
builds it once at start, and `RebuildTrayMenu` builds it again when something it shows has changed. The code that
changes such a state asks for the rebuild. The new menu is built beside the one in use, then replaces it in one step,
so a click never meets an empty menu; when a rebuild fails, the previous menu stays and the rebuild is tried again.

Long lists are published with their first row, then filled in small batches, or at once when the user opens them
(`menu/engine/population.ahk`).

## Rule

A row that does something is registered through `RegisterMenuItem` (`menu/engine/dispatcher.ahk`), never through
`Menu.Add` alone: AutoHotkey 2.0 loses 30 to 50 % of the clicks of a tray menu without a word, and the dispatcher
runs what was lost. Separators, titles and rows that only open a submenu do not need it.
