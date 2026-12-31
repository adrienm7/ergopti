# Mutation lot: shortcuts-windows

Shortcuts, key sequences, automatic clicks and their windows. Branch `mutation/gestures-keyboard-windows-fin`. Tests: windows, under Wine. Rules: [README.md](README.md).

**Finished on 30 December, then judged again from nothing: that second judgment is not finished (next section).** The whole configuration was judged on 29 and 30 December.

## Judged again from nothing (31 December)

The scores further down predate the confirmation of each kill in a fresh process. Branch `mutation/proof_windows_gestures` judges every mutant again without any kept verdict. **Not finished: see « Open ».**

| File                                     |  Mutants |   Killed | Timeout | Invalid | Equivalent |  Open | Load-time equivalents to judge |
| ---------------------------------------- | -------: | -------: | ------: | ------: | ---------: | ----: | -----------------------------: |
| `engine/auto_click.ahk`                  |      316 |      297 |       6 |       1 |          7 |     0 |                              5 |
| `engine/auto_click_matcher.ahk`          |      867 |      845 |       9 |       0 |         13 |     0 |                              0 |
| `engine/auto_click_policy.ahk`           |      153 |      152 |       0 |       0 |          1 |     0 |                              0 |
| `engine/auto_click_session.ahk`          |      215 |      215 |       0 |       0 |          0 |     0 |                              0 |
| `engine/keep_awake_library_window.ahk`   |      510 |      493 |       1 |       0 |         14 |     0 |                              2 |
| `engine/keep_awake_presets.ahk`          |      575 |      560 |       0 |       0 |         15 |     0 |                              0 |
| `engine/physical_delivery.ahk`           |      611 |      590 |       0 |       0 |         21 |     0 |                              0 |
| `engine/physical_slots.ahk`              |      260 |      243 |       0 |       0 |          8 |     0 |                              9 |
| `engine/sequences/engine.ahk`            |     1068 |     1046 |       0 |       0 |         22 |     0 |                              0 |
| `engine/sequences/layout_switch.ahk`     |       45 |       43 |       0 |       0 |          2 |     0 |                              0 |
| `engine/sequences/listing.ahk`           |      115 |      115 |       0 |       0 |          0 |     0 |                              0 |
| `engine/sequences/release_chord.ahk`     |       61 |       58 |       0 |       0 |          3 |     0 |                              0 |
| `engine/sequences/release_runtime.ahk`   |       99 |       98 |       0 |       0 |          1 |     0 |                              0 |
| `engine/sequences/runtime.ahk`           |      872 |      847 |       0 |       3 |         22 |     0 |                              0 |
| `engine/text_target.ahk`                 |      311 |      288 |       2 |       0 |         21 |     0 |                              0 |
| `engine/timed_pause.ahk`                 |       78 |       67 |       0 |       0 |          8 |     0 |                              3 |
| `engine/utils.ahk`                       |       14 |       14 |       0 |       0 |          0 |     0 |                              0 |
| `shared/star_slot.ahk`                   |      301 |      283 |       0 |       0 |         18 |     0 |                              0 |
| `shortcuts/ui/action_picker/init.ahk`    |      123 |      115 |       3 |       0 |          5 |     0 |                              0 |
| `shortcuts/ui/action_picker_webview.ahk` |     1319 |     1257 |      17 |       0 |         38 |     0 |                              7 |
| `shortcuts/ui/menu/shortcuts.ahk`        |      762 |      725 |       5 |       1 |         31 |     0 |                              0 |
| `shortcuts/ui/sequences_editor.ahk`      |      744 |      722 |       2 |       0 |         19 |     0 |                              1 |
| **Total**                                | **9419** | **9073** |  **45** |   **5** |    **269** | **0** |                         **27** |

Every kill counted as « killed » names its test and was confirmed. An equivalent counted here was tried again and survived.

### Open

- The load-time equivalents of the last column: code that runs as the script loads, so each meets the whole suite (6,112 tests, 27 minutes). None was judged to its end yet. The command below judges them.
- `engine/auto_click_matcher.ahk` and `shortcuts/ui/action_picker_webview.ahk` differ on `integration-23`: judge them again once this branch is joined to it.

### Resume

`docs/plans/mutation-lots/proof_windows_gestures.verdicts.jsonl.gz` holds the verdicts, on the last commit of the branch only. From the root of that checkout:

```bash
mkdir -p .mutation-cache
name=$(node -p 'require("node:crypto").createHash("sha256").update("tools/mutation/modules/shortcuts-windows.mutation.json").digest("hex").slice(0, 16)')
gzip -dc docs/plans/mutation-lots/proof_windows_gestures.verdicts.jsonl.gz > .mutation-cache/$name.jsonl
node tools/mutation/run.cjs tools/mutation/modules/shortcuts-windows.mutation.json --rejudge-unnamed --check-equivalents --workers=4 --report=<outside the checkout>
```

## Scores

`node tools/mutation/run.cjs <configuration> --file=<file> --quick --mutant-budget=60 --check-equivalents --rejudge-unnamed`. The configurations of the three Windows lots (gestures, keyboard, shortcuts) were put together outside the checkout, so one coverage pass serves the three. The list of mutants is the one of the tool repaired on 29 December ([statement-hole.md](statement-hole.md)), and the total is the number the tool lists for the configuration. The listed equivalents were tried again on the same days and none was killed.

Paths are below `packages/features/shortcuts/src/windows/`, or below `apps/ergoptia/src/windows/` when they start with `shortcuts/ui/`.

| File                                     |  Mutants |   Killed | Timeout | Invalid | Equivalent |        Score | Judged      |
| ---------------------------------------- | -------: | -------: | ------: | ------: | ---------: | -----------: | ----------- |
| `shortcuts/ui/action_picker/init.ahk`    |      123 |      115 |       3 |       0 |          5 |     100.00 % | 30 December |
| `shortcuts/ui/action_picker_webview.ahk` |     1319 |     1258 |      16 |       0 |         45 |     100.00 % | 29 December |
| `shortcuts/ui/menu/shortcuts.ahk`        |      762 |      725 |       5 |       1 |         31 |     100.00 % | 30 December |
| `shortcuts/ui/sequences_editor.ahk`      |      744 |      722 |       2 |       0 |         20 |     100.00 % | 30 December |
| `engine/auto_click.ahk`                  |      316 |      297 |       6 |       1 |         12 |     100.00 % | 30 December |
| `engine/auto_click_matcher.ahk`          |      867 |      845 |       9 |       0 |         13 |     100.00 % | 30 December |
| `engine/auto_click_policy.ahk`           |      153 |      152 |       0 |       0 |          1 |     100.00 % | 30 December |
| `engine/auto_click_session.ahk`          |      215 |      215 |       0 |       0 |          0 |     100.00 % | 30 December |
| `engine/keep_awake_library_window.ahk`   |      510 |      493 |       1 |       0 |         16 |     100.00 % | 30 December |
| `engine/keep_awake_presets.ahk`          |      575 |      560 |       0 |       0 |         15 |     100.00 % | 30 December |
| `engine/physical_delivery.ahk`           |      611 |      590 |       0 |       0 |         21 |     100.00 % | 30 December |
| `engine/physical_slots.ahk`              |      260 |      243 |       0 |       0 |         17 |     100.00 % | 30 December |
| `engine/sequences/engine.ahk`            |     1068 |     1046 |       0 |       0 |         22 |     100.00 % | 30 December |
| `engine/sequences/layout_switch.ahk`     |       45 |       43 |       0 |       0 |          2 |     100.00 % | 30 December |
| `engine/sequences/listing.ahk`           |      115 |      115 |       0 |       0 |          0 |     100.00 % | 30 December |
| `engine/sequences/release_chord.ahk`     |       61 |       58 |       0 |       0 |          3 |     100.00 % | 30 December |
| `engine/sequences/release_runtime.ahk`   |       99 |       98 |       0 |       0 |          1 |     100.00 % | 30 December |
| `engine/sequences/runtime.ahk`           |      872 |      847 |       0 |       3 |         22 |     100.00 % | 29 December |
| `engine/text_target.ahk`                 |      311 |      288 |       2 |       0 |         21 |     100.00 % | 30 December |
| `engine/timed_pause.ahk`                 |       78 |       67 |       0 |       0 |         11 |     100.00 % | 30 December |
| `engine/utils.ahk`                       |       14 |       14 |       0 |       0 |          0 |     100.00 % | 30 December |
| `shared/star_slot.ahk`                   |      301 |      283 |       0 |       0 |         18 |     100.00 % | 30 December |
| **Total**                                | **9419** | **9074** |  **44** |   **5** |    **296** | **100.00 %** |             |

`shortcuts.ahk` (includes) and `engine/tap_keys.ahk` (hotkeys without a function) hold nothing the tool changes.

## Bug fixed on the way

A pause that came while a sequence waited for its next key left the keyboard captured: every key went through the driver, was swallowed and typed again, and a first tap held back was typed after the resume. The pause now ends the wait and gives the keyboard back (`engine/sequences/runtime.ahk`, tests in `test_sequences_watch_pause.ahk`). macOS and Linux do not share it: by reading, their first key while inactive cancels the wait, and their timers still expire.

The sequences kept their own flag for a subscription to the clicks that the shared dispatcher already keeps single. No start could hear the clicks again once they were taken away, which nothing in the driver does today. The flag is gone, with the three mutants only it explained (`engine/sequences/release_runtime.ahk`, test in `test_sequences_runtime_lifecycle.ahk`).

A modifier let go while the driver is paused stayed held in an older report. It was already fixed when this lot was judged again, with its tests in the same file.
