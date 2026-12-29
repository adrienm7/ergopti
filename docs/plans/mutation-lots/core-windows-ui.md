<!-- docs/plans/mutation-lots/core-windows-ui.md -->

# Mutation lot core-windows-ui

Branch `mutation/core-windows-ui-fin`. Scope: `{ergoptia.windows}/core/ui/**`, 37 files, 14,513 mutants. Lane
`windows` (Wine). Configuration `tools/mutation/modules/core-windows-ui.mutation.json`: the entries of these files,
copied from `core-windows.mutation.json`, which keeps them until the lots are joined.

## State on 29 December

First pass, listed equivalents left out: nothing is left alive in any of the 36 files that have mutants
(`ui/tooltip/init.ahk` has none). The 661 open mutants of `terminal_output_custody.ahk` had never been judged: the
tests beside it kill them. Two toggles of `editors.ahk` had no test of their steps; they have one now.

Under way: the closing run, with `--check-equivalents` and without a time limit. There is no final score yet.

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
