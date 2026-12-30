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

30 December, 100 % of the mutants that run, every file over the list of the repaired lister. A mutant
that runs out of time counts as killed.

| File                          | Mutants | Killed | Equivalent | Left                     |
| ----------------------------- | ------- | ------ | ---------- | ------------------------ |
| `crypto.ahk`                  | 993     | 968    | 25         | nothing                  |
| `timer_scheduler.ahk`         | 606     | 574    | 30         | two mutants do not run   |
| `boot_clock.ahk`              | 329     | 316    | 13         | nothing                  |
| `i18n.ahk`                    | 206     | 197    | 9          | nothing                  |
| `locale.ahk`                  | 427     | 410    | 17         | nothing                  |
| `product_names.ahk`           | 17      | 14     | 3          | nothing                  |
| `config.ahk`                  | 40      | 39     | 1          | nothing                  |
| `reload_timing.ahk`           | 66      | 66     | 0          | nothing                  |
| `failure_host.ahk`            | 504     | 478    | 26         | nothing                  |
| `info.ahk`                    | 351     | 336    | 15         | nothing                  |
| `adapters/proxy_override.ahk` | 298     | 280    | 18         | nothing                  |
| `wifi_probe.ahk`              | 101     | 100    | 1          | nothing                  |
| `external_url_policy.ahk`     | 22      | 21     | 1          | nothing                  |
| `network/proxy_override.ahk`  | 184     | 180    | 4          | nothing                  |
| `perf_budget.ahk`             | 28      | 28     | 0          | nothing                  |
| `tick_count.ahk`              | 93      | 93     | 0          | nothing                  |
| `wall_clock.ahk`              | 162     | 141    | 21         | nothing                  |
| `file_read_activity.ahk`      | 79      | 73     | 5          | one mutant does not run  |
| `boot_profiler.ahk`           | 320     | 302    | 18         | nothing                  |
| `logger.ahk`                  | 1841    | 1727   | 114        | nothing                  |
| `http_client.ahk`             | 2519    | 2404   | 112        | three mutants do not run |
| All                           | 9186    | 8747   | 433        | six mutants do not run   |

Each mutant met the full list of tests, or for `http_client.ahk` and part of `logger.ahk` a list
narrowed to the tests of its folder: a kill there is a kill. The listed equivalents were judged
again: those of `i18n.ahk` over the full list, those of every other file **only over the tests of
its own folder** (for `wall_clock.ahk`, `file_read_activity.ahk` and `boot_profiler.ahk`, also the
tests elsewhere that kill their mutants). Over the full list the three equivalents of
`product_names.ahk` alone did not end in 77 minutes. This check withdrew seven equivalents that a
test kills.

`wall_clock.ahk` still ends with one stale equivalent, `CachedSecondKey := SecondKey` removed. It
stays listed: see the next section.

## Seen, not repaired

- `tools/mutation/ahk-batch.cjs` can believe a false kill. It holds that no value left in memory can
  make a test fail with a mutant, pass without it and fail again. A remembered value seems to do
  so here (read in the code, not traced): each run without the mutant leaves the key of the last minute, and the mutant, which no longer writes the
  key, then takes that minute for the one it kept. Alone in its process this mutant passes the 291
  tests of `core/logger`, three times out of three. Other kills of mutants that stop writing a
  remembered value may be false in the same way; none was looked for.
- `logger.ahk`: a repeat streak that opens between the reading of the clock and the closing of the
  due streaks (a hotkey logging inside a flush or another line) has a start after that reading. Its
  age then wraps to 49 days, and it closes at once. At worst one repeated line is written once more.
  The wrap itself is the tested answer to the turn of the 32-bit counter.

## To try on a real machine

- A real request allowed during a pause, taken to its end with both options together: the tests here
  play the process runner.
