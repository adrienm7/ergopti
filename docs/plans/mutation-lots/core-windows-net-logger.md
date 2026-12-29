<!-- docs/plans/mutation-lots/core-windows-net-logger.md -->

# Mutation lot core-windows-net-logger

Branch `mutation/core-windows-net-logger-fin`. Scope: `{ergoptia.windows}/core/` in the folders
`crypto`, `events`, `i18n`, `timing`, `logger` and `network`, with the package sources they are
mounted from. Lane `windows` (Wine), configuration
`tools/mutation/modules/core-windows-net-logger.mutation.json`, cut from
`core-windows.mutation.json`: the entries of these files leave that one when the branches are joined.

The history of these files before 29 December is on the page [core-windows-b](core-windows-b.md).

## Command

One file at a time, reports outside the checkout:

    node tools/mutation/run.cjs tools/mutation/modules/core-windows-net-logger.mutation.json \
      --file='apps/ergoptia/src/windows/core/<folder>/**/<file>.ahk' \
      --check-equivalents --rejudge-unnamed --workers=4 --report=<report>.json

## Bugs repaired

- `crypto.ahk`: `CryptoAesCbc` ignored a refused `BCryptGetProperty(ObjectLength)` and went on with
  a key object of zero bytes. It now refuses, names the step and answers no bytes.
- `i18n.ahk`: a text asked for before the configuration was read marked both fallback tables as
  loaded, and `I18nInit` then changed the language without loading them again: a key missing from
  the chosen language showed the raw key. `I18nInit` now loads them anew.
