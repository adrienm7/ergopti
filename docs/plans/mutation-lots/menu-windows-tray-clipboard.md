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

**Done, 100 %** over the list that has the statements the tool used to leave out
([statement-hole](statement-hole.md)): 5,526 mutants, all judged, 5,323 killed (26 by timeout),
203 equivalents confirmed, no survivor, no stale entry. The command above gave it as it stands,
without a budget, on 30 December; the verdicts had been gathered before by slices with
`--budget`, which add up in `.mutation-cache`. Of the 39 new mutants, 37 are killed and 2 are
equivalents.

| File                   | Score | Killed               | Equivalents confirmed |
| ---------------------- | ----- | -------------------- | --------------------- |
| `menu.ahk`             | 100 % | 593                  | 21                    |
| `menu_font.ahk`        | 100 % | 977                  | 40                    |
| `menu_style.ahk`       | 100 % | 254 (1 by timeout)   | 6                     |
| `notify_icon.ahk`      | 100 % | 508                  | 13                    |
| `startup_click.ahk`    | 100 % | 212 (1 by timeout)   | 14                    |
| `startup_commands.ahk` | 100 % | 144                  | 4                     |
| `bootstrap.ahk`        | 100 % | 163                  | 15                    |
| `state_tip.ahk`        | 100 % | 93                   | 7                     |
| `clipboard.ahk`        | 100 % | 1968 (24 by timeout) | 71                    |
| `editor_replace.ahk`   | 100 % | 411                  | 12                    |

`menu_style.ahk` was measured again on 31 December, from an empty cache with the repaired tool
(`111fc556f4`), after `ca405c183b`: 100 % over 261 of 261 mutants, 255 killed (3 by timeout), 6
equivalents. The three by timeout keep an event from coming, which a test waits for: run without
the limit of the tool, each ends on a failed assertion.

A change of a value computed while the script loads is judged by the whole suite, which takes
half an hour or more for each. To see the others first, add `--mutant-budget=120`: it leaves only
those, « not judged ». A run with `--budget` says nothing of an entry a test now kills: end with a
run without it.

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
refuted, three were doubtful, and two of those were replaced by tests. The two entries of the
statement hole were read the same way: both hold, and their reasons were made exact.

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
- With a wrong offset of `_TrayMenuFont_InfoLayout`, Windows writes through a wild pointer and the
  process ends anywhere: the kill is not confirmed and the mutant stays « not judged ». The first
  test of `test_menu_font.ahk` puts the offsets right before it judges them. A layout that never
  exists (line 268) raises in every test; two runs may then name two tests, and a new run settles it.

## Seen, not repaired, in files of the menu lot

- `menu/engine/reload_replay.ahk` and `item_ref.ahk`: their entries « 0xFFFFFFFF -> 4294967296 »
  say « both spellings are the same number ». They are not: 0xFFFFFFFF is 4294967295. The
  mutants may be equivalent, but for another reason, or a test can kill them.
