# gestures (AHK)

## Purpose

Maps user-configurable gesture slots (3-finger tap, 4-finger tap, left/right/up/down swipe) to actions. Each slot holds one action key read from the features manifest; a user-facing picker (`shortcuts/ui/action_picker/`) lets the user reassign slots without reloading. Also provides three always-available gestures: screenshot (GDI+ region capture), paste-plain (strips rich formatting), and left-button click-lock for drag gestures.

## Ports used (`_shared/core/ports/`)

| Port              | Usage                                                                 |
| ----------------- | --------------------------------------------------------------------- |
| `KeyboardHook`    | `#HotIf`-gated hotkeys that fire on gesture-synthesised key sequences |
| `ClipboardAccess` | Read clipboard on paste-plain; write screenshot data path             |
| `FileSystem`      | Temp file for screenshot capture via Snipping Tool / GDI+             |
| `TimerScheduler`  | Debounce timer for window-cycle focus events                          |
| `WindowInfo`      | `WinGetList` / `WinActivate` for the window-cycle action              |

## Shared data (`_shared/shortcuts/data/actions/`)

`actions.toml` — catalogue of all assignable action identifiers. The driver never parses it: it loads `_generated/action_catalogue.ahk`, generated from it by `npm run codegen:action-catalogue`.

## Public API

| File                               | Description                                             |
| ---------------------------------- | ------------------------------------------------------- |
| `init.ahk`                         | Module entry: reads slot assignments, registers hotkeys |
| `config.ahk`                       | `GestureGetAction(slot)` accessor; slot-name constants  |
| `click.ahk`                        | Left-button click-lock (long-press drag simulation)     |
| `../adapters/screenshots.ahk`      | GDI+ region capture and clipboard copy                  |
| `../adapters/window_cycle.ahk`     | Alt-Tab-style window cycle guarded by HWND fence        |
| `../adapters/virtual_desktops.ahk` | Wrapping previous/next desktop from Explorer's registry |

## Init pattern

```ahk
; Included by ErgoptiPlus.ahk
#Include gestures/engine/init.ahk
```

Slot assignments are read from `Features["gestures"][slot]` at startup. Changing a slot or the Gestures switch in the menu applies live: `GestureRunSlotAction` reads both at each gesture.
