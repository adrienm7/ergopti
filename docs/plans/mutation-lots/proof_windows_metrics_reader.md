# Proof of the Windows metrics reader

Branch `mutation/proof_windows_metrics_reader`, from `mutation/integration-22` merged with
`mutation/tools-maintainer-mutation-fin` (`111fc556f4`). It measures the lot
[metrics-windows-reader](metrics-windows-reader.md) again from an empty cache, since the kills of that
lot were given before the tool confirmed each one in a fresh process.

## State on 31 December 2026, 22:50 (Paris)

Every listed equivalent of a finished file was run and none was killed; the reason of each of the 121
entries was also read again beside its code.

| File                 | Mutants | Killed | Time limit | Equivalent | Does not load | Open         |
| -------------------- | ------- | ------ | ---------- | ---------- | ------------- | ------------ |
| `rebuild.ahk`        | 1,037   | 1,014  | 3          | 19         | 1             | nothing      |
| `db.ahk`             | 3,066   | 2,963  | 30         | 65         | 5             | 3 survivors  |
| `cache.ahk`          | 799     | 783    | 0          | 10         | 5             | 1 survivor   |
| `manifest.ahk`       | 993     | 984    | 0          | 9          | 0             | nothing      |
| `frames.ahk`         | 274     | 253    | 8          | 13         | 0             | nothing      |
| `ledger_catalog.ahk` | 103     | 100    | 1          | 2          | 0             | nothing      |
| `partial.ahk`        | 60      | 60     | 0          | 0          | 0             | nothing      |
| `ngrams.ahk`         | 871     |        |            |            |               | under way    |
| `manifest_json.ahk`  | 216     |        |            |            |               | not measured |

## Open

- `db.ahk:822`, occurrence 1: `false` -> `true`, the answer read when the snapshot does not say « replaced ».
- `db.ahk:823`, occurrence 1: the line of the log on a ledger replaced while it was read, removed.
- `db.ahk:824`, occurrence 1: `SQLite_Close(db)` removed before that ledger is read again.
- `cache.ahk:615`, occurrence 2: `||` -> `&&` between the two comparisons of a size with the consumed offset.

No bug was found in the shipped files so far, and none of them changed.

## Resume

The verdicts are on the branch `coordination`, folder `replay/proof_windows_metrics_reader/`, renewed after
each file. Unpack its `*.jsonl.gz` into `.mutation-cache/` under the same name without `.gz`, then:

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-reader.mutation.json \
	--file='**/engine/reader/{ngrams,manifest_json}.ahk' --rejudge-unnamed --check-equivalents --workers=4 \
	--report=<outside the checkout>
```

After a test for each open point, the same command with `{db,cache}.ahk` judges the survivors again.
