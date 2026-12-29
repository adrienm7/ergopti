<!-- docs/plans/mutation-lots/core-windows-ui.md -->

# Mutation lot core-windows-ui

Branch `mutation/core-windows-ui-fin`. Scope: `{ergoptia.windows}/core/ui/**`, 37 files, 14,513 mutants. Lane
`windows` (Wine). Configuration `tools/mutation/modules/core-windows-ui.mutation.json`: the entries of these files,
copied from `core-windows.mutation.json`, which keeps them until the lots are joined.

## State on 29 December

First pass, listed equivalents left out and at most two minutes of tests for a mutant: nothing is left alive in 24 of
the 36 files that have mutants (`ui/tooltip/init.ahk` has none). The nine other files of `ui/tooltip/` and the three
`terminal_output_*.ahk` remain. The closing run, with `--check-equivalents` and without a time limit, is not done:
there is no final score yet.

## Command

One file at a time, the report outside the checkout:

    node tools/mutation/run.cjs tools/mutation/modules/core-windows-ui.mutation.json \
      --file='apps/ergoptia/src/windows/core/ui/<file>.ahk' \
      --check-equivalents --rejudge-unnamed --report=<outside the checkout>.json

## To try on a real machine

- `native_text.ahk`: Windows refuses an `lpDefaultChar` with UTF-8, Wine does not. The arguments sent are tested, the
  refusal is not.
- `page_background.ahk`: a Windows older than 19041.
- `test_notice_banner_window.ahk` and `test_choice_question.ahk` at 125 %: green under Wine at 96, 108, 120, 144,
  168 and 192 DPI, not tried on a real screen.
