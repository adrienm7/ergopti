# Mutation lot metrics-windows-reader: handover

Branch `mutation/metrics-windows-reader-fin`. Scope:
`packages/services/metrics/src/windows/engine/reader`, cut out of
[metrics-windows](metrics-windows.md), whose decisions and pitfalls hold here too.
Lane `windows`, configuration
`tools/mutation/modules/metrics-windows-reader.mutation.json`.

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-reader.mutation.json \
	--file='**/engine/reader/<file>.ahk' --workers=4 --rejudge-unnamed --report=<outside the checkout>
```

The final run of a file adds `--check-equivalents` and takes no `--mutant-budget`.

## State

Measured on 29 December 2026 under Wine. « Open » counts what a short budget left
unjudged; the run without a budget is under way.

| File                 | Mutants | Score   | Open | Remaining                                     |
| -------------------- | ------- | ------- | ---- | --------------------------------------------- |
| `partial.ahk`        | 60      | 100 %   | 0    | the check of its equivalents                  |
| `frames.ahk`         | 272     | 100 %   | 0    | the same, one former equivalent is now killed |
| `manifest_json.ahk`  | 215     | 100 %   | 0    | the same                                      |
| `ledger_catalog.ahk` | 103     | 100 %   | 0    | the same                                      |
| `db.ahk`             | 2,987   | 100 %   | 41   | a run without a budget                        |
| `ngrams.ahk`         | 868     | 99.88 % | 0    | a new test kills the last one                 |
| `manifest.ahk`       | 989     | 98.28 % | 0    | new tests and equivalents cover the last 17   |
| `cache.ahk`          | 774     | 99.22 % | 0    | new tests and an equivalent cover the last 6  |
| `rebuild.ahk`        | 1,032   | 98.19 % | 39   | new tests and equivalents, to be measured     |

`reader.ahk` only includes the others and holds nothing to mutate. No bug was
found in the shipped files, and none of them changed.

## Pitfalls

- `Function.DefineProp("Call", …)` replaces a function for direct calls, and a
  built-in one such as `DllCall` or `Sleep` as well
  (`apps/ergoptia/src/windows/tests/support/metrics/stand_ins.ahk`). A native
  function named by a literal reaches a `DllCall` stand-in as an address: tell
  the calls apart by their number of arguments.
- `.=` on a variable that was never set starts from an empty text: removing
  `Text := ""` before it changes nothing.
- `StrGet` with a positive length stops at that many bytes, not characters. Only
  a NUL byte tells it from a negative length.
- A `static` value is set once a process: a test of it needs a child process
  (`fixtures/metrics/reader/first_state_body.ahk`).
- `Critical("")` turns the protection on, as `Critical("On")` does.

## To try on a real machine

Each is stated by a test that answers in place of Windows; none was tried on a
real Windows.

- An empty volume mounted as the `by_device` folder: the store is empty, without
  an error.
- A network folder lost while its ledgers are being listed: the listing is
  refused, and the last good dashboard stays.
- Two dashboards opened at once over a store larger than 32 MiB with no saved
  image: the second waits for the first, then shows its image.

## Seen, not changed

- `test_klr_ledger_listing_failure.ahk`: three tests are listed as impossible
  under Wine only because their fixture cannot put the access list back. Going
  through a handle opened beforehand works; `tools/test/ahk-wine-ledger.json`
  would then lose them.
