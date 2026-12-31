<!-- docs/plans/mutation-lots/core-windows-ui.md -->

# Mutation lot core-windows-ui

Branch `mutation/core-windows-ui-fin`. Scope: `{ergoptia.windows}/core/ui/**`, 37 files, 14,635 mutants. Lane
`windows` (Wine). Configuration `tools/mutation/modules/core-windows-ui.mutation.json`: the entries of these files,
copied from `core-windows.mutation.json`, which keeps them until the lots are joined.

## State on 30 December

First pass, listed equivalents left out: nothing was left alive in any of the 36 files that have mutants
(`ui/tooltip/init.ahk` has none). The 661 open mutants of `terminal_output_custody.ahk` had never been judged: the
tests beside it kill them. Two toggles of `editors.ahk` had no test of their steps; they have one now.

The repaired lister ([statement-hole.md](statement-hole.md)) adds 122 mutants to these files. Tried one by one with the
tests near them, outside the tool: 120 are killed by tests that were there, one by a new test (a message sent to the
folder picker before it opens), one does not parse.

Closing run over the new list, 10 minutes of tests at most for one mutant: nothing alive in the 14,635 mutants, 14,206
killed, 37 stopped by the time limit of their test, 8 that do not parse, 384 listed equivalents. The whole suite confirmed
374 of them; the other ten are below. The run with `--check-equivalents` and no limit was not done, so this is not the
full score of the tool.

The run also removed three entries a test does kill: the start values of `position_refinement.ahk` and
`border_gdi_ownership.ahk`, and the flag bytes of `Blend` in `graphics_renderer.ahk`.

## Equivalent by reason, not by the whole suite

These change a value set at load, which most of the suite reaches: hours of tests for each. Each passed 10 minutes of the
suite (the last line excepted), then every test of its file and those that name what the value feeds; a second
reader looked for a read that could tell the two values apart and found none in the driver.

| Mutant                                             | Why nothing differs                                                       |
| -------------------------------------------------- | ------------------------------------------------------------------------- |
| `reading_preferences.ahk:34`, `0 -> 1`             | only asked whether it is a Map                                            |
| `webview/utils.ahk:254`, `0 -> 1`                  | every read first asks whether it is an object                             |
| `editors.ahk:20`, `false -> true`                  | read only while a capture is held, whose start clears it                  |
| `editors.ahk:22`, `"" -> "mutated"`                | only asked whether it is an object or the window at hand                  |
| `helpers.ahk:444`, `0 -> 1`                        | read only for the text said last, which sets it                           |
| `helpers.ahk:1354`, `0 -> 1`                       | only asked whether it is an object                                        |
| `terminal_output_custody.ahk:15`, `0 -> 1`         | only asked whether it is an object                                        |
| `helpers.ahk:45`, `0x0002 -> 3` and `0x0010 -> 17` | the bit added is already set: same value                                  |
| `helpers.ahk:45`, `0x0040 -> 65`                   | same value; its one kill came from an unstable test of the keyboard input |

One thing can tell some of them apart: « List variables », the raw list of AutoHotkey opened from the debug menu, prints
the start value of a global until its first use. It is not counted as something the driver says.

## Command

One file at a time, the report outside the checkout:

    node tools/mutation/run.cjs tools/mutation/modules/core-windows-ui.mutation.json \
      --file='apps/ergoptia/src/windows/core/ui/<file>.ahk' \
      --check-equivalents --rejudge-unnamed --report=<outside the checkout>.json

For `terminal_output_*.ahk`, `--workers=2`: `test_terminal_output_custody.ahk` keeps memory at each run, a process that
judges many mutants passes 3.5 GB, and four of them end by the memory limit of a machine of 16 GB. A first run whose
`tests` only name the folder of the file (not to be committed) finds the kills in minutes; they stay valid for the full
list, and a survivor is judged again by all of it.

## To try on a real machine

- `native_text.ahk`: Windows refuses an `lpDefaultChar` with UTF-8, Wine does not. The arguments sent are tested, the
  refusal is not.
- `page_background.ahk`: a Windows older than 19041.
- `test_notice_banner_window.ahk` and `test_choice_question.ahk` at 125 %: green under Wine at 96, 108, 120, 144,
  168 and 192 DPI, not tried on a real screen.
