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

Measured on 29 and 30 December 2026 under Wine, without a budget, over the list of
the repaired tool ([statement-hole.md](statement-hole.md)). Every listed
equivalent was run and none was refuted, except where the last column says so.

| File                 | Mutants | Killed | Timeout | Equivalent | Score   | Remaining                                                                 |
| -------------------- | ------- | ------ | ------- | ---------- | ------- | ------------------------------------------------------------------------- |
| `partial.ahk`        | 60      | 60     | 0       | 0          | 100 %   | nothing                                                                   |
| `frames.ahk`         | 274     | 254    | 7       | 13         | 100 %   | nothing                                                                   |
| `manifest_json.ahk`  | 216     | 216    | 0       | 0          | 100 %   | nothing                                                                   |
| `ledger_catalog.ahk` | 103     | 100    | 1       | 2          | 100 %   | nothing                                                                   |
| `ngrams.ahk`         | 871     | 868    | 0       | 3          | 100 %   | nothing                                                                   |
| `manifest.ahk`       | 993     | 984    | 0       | 9          | 100 %   | nothing                                                                   |
| `cache.ahk`          | 777     | 766    | 1       | 10         | 100 %   | nothing                                                                   |
| `db.ahk`             | 2,987   | 2,894  | 24      | 65         | 99.93 % | its two survivors have a test; 6 new mutants to judge, equivalents to run |
| `rebuild.ahk`        | 1,032   | 1,006  | 3       | 19         | 100 %   | 1 new mutant and 4 constants to judge, equivalents to run                 |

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
  a NUL byte tells it from a negative length. A length far too large reads the same
  text or not according to the address of the buffer: a test states the length
  asked for, or the verdict changes from one run to the next.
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
