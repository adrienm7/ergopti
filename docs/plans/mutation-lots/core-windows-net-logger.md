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

## Added at the request of another lot

- `http_client.ahk`: `Req.SetAllowWhileSuspended()` lets one request run while the driver is
  suspended; every other request still stops. It needs the option of the same meaning in the process
  runner (`Handle.allowWhileSuspended()`, branch `mutation/updater-windows-fin`).

## Measured

| File                  | Mutants | Killed | Survivors | Left                                                                                                                                                    |
| --------------------- | ------- | ------ | --------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `crypto.ahk`          | 993     | 968    | 1         | the survivor is now named as equivalent, confirmed by a second reader                                                                                   |
| `timer_scheduler.ahk` | 602     | 570    | 1         | the survivor is named as equivalent, confirmed by a second reader; line 530 (`"cancel"`) has no verdict, two tests were red in turn: to be judged again |
| `boot_clock.ahk`      | 328     | 315    | 0         | nothing                                                                                                                                                 |
| `i18n.ahk`            | 205     | 196    | 0         | nothing                                                                                                                                                 |

## Under way on 29 December

Not proven yet, nothing here counts as done:

- One at a time: `locale.ahk`, `product_names.ahk`, then the files of `timing`, `network` and the
  small ones of `logger`.
- Last, cut with `--shard`: `logger.ahk` and `http_client.ahk`, the two largest, with the mutants of
  the new request option.

## To try on a real machine

- A real request allowed during a pause, taken to its end with both options together: the tests here
  play the process runner.
