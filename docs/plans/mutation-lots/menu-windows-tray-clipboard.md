# Mutation lot menu-windows-tray-clipboard: handover

Branch `mutation/menu-windows-tray-clipboard-fin`. Scope: `{ergoptia.windows}/tray` and
`{clipboard.package}/src/windows`. Lane `windows` (Wine), configuration
`tools/mutation/modules/menu-windows-tray-clipboard.mutation.json`, cut out of
`menu-windows.mutation.json` on 29 December. The menu itself stays in
[menu-windows](menu-windows.md).

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/menu-windows-tray-clipboard.mutation.json \
  --rejudge-unnamed --check-equivalents --report=<json>
```

For one file, add `--file=<repository path>`. `--mutant-budget=30` serves the work in
progress: a change of a global constant is otherwise judged by the whole suite.

## State

Measured file by file on 29 December with `--mutant-budget=30`, so without judging the listed
equivalents. The run of the whole lot with `--check-equivalents` is **not finished**: a first one
was stopped at its two-hour limit with 11 of the last 238 mutants run (mostly the equivalents, each
of which every test near it has to pass). Its verdicts stay in `.mutation-cache`.

| File                   | Score               | Killed             | Equivalents |
| ---------------------- | ------------------- | ------------------ | ----------- |
| `notify_icon.ahk`      | 100 %               | 508                | 13          |
| `menu.ahk`             | 100 %               | 591                | 21          |
| `menu_font.ahk`        | 100 % of the judged | 958                | 41          |
| `menu_style.ahk`       | 100 %               | 248 + 3 timeouts   | 7           |
| `startup_click.ahk`    | 100 %               | 209 + 1 timeout    | 14          |
| `startup_commands.ahk` | 100 %               | 144                | 4           |
| `bootstrap.ahk`        | 100 %               | 163                | 15          |
| `state_tip.ahk`        | 100 %               | 93                 | 7           |
| `clipboard.ahk`        | 99.85 %             | 1945 + 11 timeouts | 71          |
| `editor_replace.ahk`   | 100 %               | 403                | 12          |

- `clipboard.ahk`: three mutants survived that measure (lines 737 and 1468). Tests were written
  for them afterwards and the file has not been measured whole since.
- `menu_font.ahk`: one mutant (line 273, `+` -> `-`) was not judged, for want of time only.

## How the tests reach Windows

- **Stand-ins for `DllCall`** (`_MSC_Recorded`, `_CRF_With`, `_CNL_Run`): every native call is
  recorded with its types, and one of them can be refused or raise. The clipboard ledger
  (`test_clipboard_native_ledger.ahk`) balances blocks, locks and leases, and refuses each
  step of a publication, a clear, a paste, a picture and a search in turn.
- **A GDI+ stand-in** (`test_notify_icon_gdi_calls.ahk`) draws the readout without the font
  Segoe UI, which Wine lacks.
- **Child processes** (`fixtures/platform_child_*.ahk`) for what is decided once per process:
  the worker's entry points, the kept built-ins of the tray menu, the first state of the
  clipboard and its private formats.
- The frame receipt refuses a `DllCall` that carries a recorder. `_TMN_Recorded(…, true)`
  records through `Func.Prototype` instead.

## Equivalents

Each of the 203 entries names one mutant with its own reason. Second readers, told to refute
them, read the first 198: 40 were removed, because a test killed them already or could tell them
apart, and the missing tests were written. They then read the 46 entries added since: none was
refuted, three were doubtful, and two of those were replaced by tests.

## To try on a real Windows

Not tried here: Wine cannot tell.

- The readout icon near the clock: digits sharp, centered and readable at 100 %, 150 % and
  200 %, on a light and on a dark taskbar.
- Leaving the driver (`TrayMenuDestroy`): the tray icon goes back to AutoHotkey's own, then
  disappears; no icon stays behind.
- A plain paste while the Windows clipboard history (Win+V) is open: the text arrives, the
  previous copy is back afterwards, and the pasted text is not in the history.

## Traps

- `test_menu_style.ahk`, « a real popup menu is rounded by the popup hook », never ends under
  Wine, which sends no second idle message. It is in the Wine ledger. The coverage of the
  files measured beside it waits ten minutes for it, once.
- A test that enters no function of a file is not near its load-time mutants: the port maps
  are tested by calling the port, not only by reading the map.

## Seen, not repaired, in files of the menu lot

- `menu/engine/reload_replay.ahk` and `item_ref.ahk`: their entries « 0xFFFFFFFF -> 4294967296 »
  say « both spellings are the same number ». They are not: 0xFFFFFFFF is 4294967295. The
  mutants may be equivalent, but for another reason, or a test can kill them.
