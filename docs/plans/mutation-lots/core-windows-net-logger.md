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

First pass over the list of the repaired lister, the listed equivalents not run again: one check of
all of them comes last. A mutant that runs out of time counts as killed.

| File                          | Mutants | Killed | Equivalent | Left                                                                                                      |
| ----------------------------- | ------- | ------ | ---------- | --------------------------------------------------------------------------------------------------------- |
| `crypto.ahk`                  | 993     | 968    | 25         | nothing                                                                                                   |
| `timer_scheduler.ahk`         | 606     | 574    | 30         | two mutants do not run                                                                                    |
| `boot_clock.ahk`              | 329     | 316    | 13         | nothing                                                                                                   |
| `i18n.ahk`                    | 206     | 197    | 9          | nothing                                                                                                   |
| `locale.ahk`                  | 427     | 407    | 19         | line 257: its new test is red on it by hand, to be run                                                    |
| `product_names.ahk`           | 17      | 14     | 3          | nothing                                                                                                   |
| `config.ahk`                  | 40      | 39     | 1          | nothing                                                                                                   |
| `reload_timing.ahk`           | 66      | 66     | 0          | nothing                                                                                                   |
| `failure_host.ahk`            | 504     | 478    | 26         | nothing                                                                                                   |
| `info.ahk`                    | 351     | 335    | 16         | nothing                                                                                                   |
| `adapters/proxy_override.ahk` | 298     | 279    | 18         | line 179: its new test is red on it by hand, to be run                                                    |
| `wifi_probe.ahk`              | 101     | 100    | 1          | nothing                                                                                                   |
| `external_url_policy.ahk`     | 22      | 21     | 1          | nothing                                                                                                   |
| `network/proxy_override.ahk`  | 184     | 179    | 4          | line 184: its new test is red on it by hand, to be run                                                    |
| `perf_budget.ahk`             | 28      | 28     | 0          | nothing                                                                                                   |
| `tick_count.ahk`              | 93      | 93     | 0          | nothing                                                                                                   |
| `wall_clock.ahk`              | 162     | 141    | 21         | nothing                                                                                                   |
| `file_read_activity.ahk`      | 79      | 73     | 5          | one mutant does not run                                                                                   |
| `boot_profiler.ahk`           | 320     | 300    | 20         | nothing                                                                                                   |
| `logger.ahk`                  | 1841    | 1716   | 116        | lines 51, 125, 146, 148, 171, 223 and 1895: their new tests are red on them by hand, to be run            |
| `http_client.ahk`             | 2519    | 2400   | 112        | three mutants do not run; lines 302, 303, 305 and 697: their new tests are red on them by hand, to be run |

## Under way on 30 December

Not proven yet, nothing here counts as done:

- The run of the new tests over their mutants, file by file.
- The check of every listed equivalent. For `http_client.ahk`, `logger.ahk` and `locale.ahk` it runs
  first over the tests of their own folder only.

## Seen, not repaired

- `logger.ahk`: a repeat streak that opens between the reading of the clock and the closing of the
  due streaks (a hotkey logging inside a flush or another line) has a start after that reading. Its
  age then wraps to 49 days, and it closes at once. At worst one repeated line is written once more.
  The wrap itself is the tested answer to the turn of the 32-bit counter.

## To try on a real machine

- A real request allowed during a pause, taken to its end with both options together: the tests here
  play the process runner.
