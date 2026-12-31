# Mutation lot menu-windows-frame

Branch `mutation/menu-windows-frame-fin`, started from the end of
[menu-windows-engine](menu-windows-engine.md) (`816949760a`). Three changes of
`{ergoptia.windows}/menu/engine`, then its changed files judged again with
`tools/mutation/modules/menu-windows-engine.mutation.json`.

## What changed

1. **The declared data frame is gone**: `MenuRenderer_AppendFrameData`, the `DeclaredFrames`
   argument of `MenuRenderer_Build`, their helpers and tests, and what served them alone in
   `population.ahk` (the stamp of the sealed rows, the recorded `Fill`). None of the 31 calls of
   `MenuRenderer_Build` passed that argument, on this branch or on `dev` (nine arguments at most).
   - Kept, since live menus use them: `_MR_FrameReceiptCallablesCurrent` (the numbered commands)
     and `_MR_FrameNativeConstructorCurrent` (the extension menus).
   - Moved beside live code: the tests of the receipts and of the capability logs.
   - The startup smoke lost its probe `menu.frame_pending_open_rows`, which no build could move
     any more, and still requires one boot to build the Shortcuts menu.
2. **A click on a row that shares its caption runs its command.** `Menu.Add` updates the first row
   whose name `lstrcmpi` calls equal, so case counts for nothing. `RegisterMenuItem` looked for a
   caption carried once, found none, and its wrapper then refused the click: it ran nothing, or
   60 ms later the command the row had before. The updated row is now bound; a row that still
   cannot be found runs from AutoHotkey's own delivery.
   - macOS and Linux have no such case: `hs.menubar` rows carry their function, and each GTK row
     has an action number of its own (`tray/adapters/appindicator.lua`, `connect`).
3. **`RegisterMenuItemInsert` is gone**, with the parser of its positions and the search for a
   caption carried once.
4. **A caption check that could never refuse is gone** from `_MR_TemplateRows`: a titled row without
   a slot is refused earlier, and a declared layout sets its own.
5. **A click while a row is registered again is no longer lost.** `RegisterMenuItem` wrote the
   row's tables one by one, so a click landing between two writes was dropped with its retry. It
   now writes them in one uninterruptible piece (test « no click lands inside a registration »).
6. **What only tests still called is gone** (branch `mutation/menu_windows_frame_b`):
   `MenuRenderer_AppendCommand`, `MenuRenderer_AppendToggle`, `MenuRenderer_AppendGroup`; the
   `GroupDisabled` argument of `MenuRenderer_Build` and the `Disabled` one of `_MR_RenderGroup`,
   since the AI menu's rows state their own graying; and the captures, lists, counts and releases
   of `TrayMenuFrameNative`. The one question the start of the driver asks of it is now
   `TrayMenuIntrinsicsCurrent`.

## The score

Per part: `node tools/mutation/run.cjs tools/mutation/modules/menu-windows-engine.mutation.json
--workers=4 --check-equivalents --rejudge-unnamed --prove-kept --file=<file> --shard=<i>/8`.

| File                               | Mutants | Killed | Equivalent | Timeout | Invalid | Score |
| ---------------------------------- | ------: | -----: | ---------: | ------: | ------: | ----: |
| `dispatcher.ahk`, `population.ahk` |    1465 |   1417 |         38 |       9 |       1 | 100 % |
| `manifest_menu.ahk`, eight parts   |    6067 |   5838 |        213 |      14 |       2 | 100 % |
| the ten other files                |    3138 |   3063 |         68 |       6 |       1 | 100 % |
| `tray/adapters/menu.ahk`           |     423 |    409 |         14 |       0 |       0 | 100 % |

- The first line was measured on `d67d3b4225`, whose two sources have not changed since. The others were
  measured on `04ccd9ab3a`, after the removals of point 6, each part in one container; the last with
  `menu-windows-tray-clipboard.mutation.json`.
- Four mutants of `manifest_menu.ahk` lived there: the checks that killed them had left with the dead
  code. `test_manifest_menu_refused_rows_behaviour.ahk` kills them, each judged again alone by the tool.
- No entry is stale: each was compared with the verdict of its own mutant, since a part never names them.
- Lines 2639 and 3277 (equivalents) do not end within two hours: their tests were dealt over four
  workers. Both survived, once; three tests of the keyboard layout matrix gave no result there, with or
  without the mutant.
- `--prove-kept`: 691 kept kills of the first two files to prove, 2 did not hold and were judged again,
  both killed. The other files had none to prove: all were judged afresh.
- The verdicts are on the branch `coordination`, in `replay/menu_windows_frame_b/`.

## The lines no test ran

`coverage_windows_missed.tsv` (branch `coordination`) named 75 lines of `menu/engine`:

- 68 belonged to the removed frame path, 2 to the removed caption check.
- 4 are now run by `test_menu_engine_failures_behaviour.ahk`: a timer that can be neither armed nor
  withdrawn (two places), an owner ledger that cannot be read, the command of a file row.
- 1 cannot be run: the empty callback of the « loading » row (`_MenuDeferred_AddPlaceholder`).
  `Menu.Add` requires one, and the row is disabled at once, so no click reaches it.
- `menu/ui/builder/rebuild.ahk` 466, named later by `windows_uncovered_lines.json`, is run by
  `test_menu_rebuild_failures.ahk`: a newer request replaces a build to retry.

## Seen, not changed

- `MenuCapability_Register` has no caller in the shipped code. Its comment says why: no engine can be
  missing on Windows today, and the table mirrors the one of the shared Lua menus.

## To try on a real machine

Under Wine only: a click on each of two rows that bear one caption.
