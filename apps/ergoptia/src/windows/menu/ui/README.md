# menu/ui (AHK)

## Purpose

Builds the Windows tray icon's menu. The rows, their order and their texts are declared once for the three systems in `catalog/common/menu/menu.toml`; the code here supplies what only Windows knows (native handles, live state, actions) to the renderer in `../engine/manifest_menu.ahk`.

The menu is not rebuilt when the icon is clicked. A whole root is built off screen at startup and after a change that alters it, then published in one step, so a click always meets a complete menu. The heaviest submenus publish a placeholder and build their rows the first time they open (`MenuDeferOrBuild`).

## Key files

| File                             | Description                                                                                         |
| -------------------------------- | --------------------------------------------------------------------------------------------------- |
| `tray_menu.ahk`                  | Module index: the shared menu globals, and the includes of the builders and of each category's menu |
| `builder/menu_init.ahk`          | `initMenu`: assembles a root from the category builders; personal shortcuts and language rows       |
| `builder/rebuild.ahk`            | Live rebuild and publication of the root; the log-level submenu                                     |
| `builder/submenus.ahk`           | `InitSubMenus`, the dynamic hotstrings submenu, the counters shown in the titles                    |
| `builder/engine.ahk`             | Generic item builders, letter pickers and the toggle dispatcher every category shares               |
| `builder/actions.ahk`            | Standalone actions: open the personal shortcuts, the logs folder, today's log, the error log        |
| `builder/hotstring_app_rows.ahk` | The hotstring rows that list applications                                                           |
| `builder/language_rows.ahk`      | The hotstring rows for the languages typed and the words never corrected                            |
| `builder/tray_shortcut_hint.ahk` | The chord shown beside « Suspend », « Reload » and « Quit »                                         |

The menu of a category lives with its feature (`ai/ui/menu/`, `gestures/ui/menu/`, `metrics/ui/menu/`, `layouts/ui/menu/`…), and `../engine/` holds the renderer, the dispatcher and the replay of a click made during a reload.

## Key invariant

An action row goes through `RegisterMenuItem` (`../engine/dispatcher.ahk`), never through `Menu.Add` alone: AutoHotkey 2.0 can drop the callback of a native item without a word, and the dispatcher is what runs it then.
