<!-- docs/plans/mutation-lots/core-windows-ui.md -->

# Mutation lot core-windows-ui

Branch `mutation/core-windows-ui-fin`. Scope: `{ergoptia.windows}/core/ui/**`, 37 files, 14,513 mutants. Lane
`windows` (Wine). Configuration `tools/mutation/modules/core-windows-ui.mutation.json`: the entries of these files,
copied from `core-windows.mutation.json`, which keeps them until the lots are joined.

## State on 29 December

The measures of 28 December (branch `mutation/windows-lots-2`) left 18 of the 37 files at 100 % and 661 mutants of
`terminal_output_custody.ahk` open. Their cache went with their machine: every file is judged again here.

## Command

One file at a time, the report outside the checkout:

    node tools/mutation/run.cjs tools/mutation/modules/core-windows-ui.mutation.json \
      --file='apps/ergoptia/src/windows/core/ui/<file>.ahk' \
      --check-equivalents --rejudge-unnamed --report=<outside the checkout>.json

## To try on a real machine

- `native_text.ahk`: the `lpDefaultChar` of the conversion.
- `page_background.ahk`: a Windows older than 19041.
- `test_notice_banner_window.ahk` and `test_choice_question.ahk` at 125 %: green under Wine at 96, 108, 120, 144,
  168 and 192 DPI, not tried on a real screen.
