# Proof of the Windows metrics reader

Branch `mutation/proof_windows_metrics_reader`, from `mutation/integration-22` merged with
`mutation/tools-maintainer-mutation-fin` (`111fc556f4`). It measures the lot
[metrics-windows-reader](metrics-windows-reader.md) again from an empty cache, since the kills of that
lot were given before the tool confirmed each one in a fresh process.

## State on 1 January 2027, 04:50 (Paris)

Every listed equivalent was run and none was killed; the reason of each of the 121 entries was also read
again beside its code. Each kill and each time limit was confirmed alone.

| File                 | Mutants | Killed | Time limit | Equivalent | Does not load |
| -------------------- | ------- | ------ | ---------- | ---------- | ------------- |
| `rebuild.ahk`        | 1,037   | 1,014  | 3          | 19         | 1             |
| `db.ahk`             | 3,066   | 2,968  | 30         | 65         | 3             |
| `cache.ahk`          | 799     | 785    | 0          | 10         | 4             |
| `manifest.ahk`       | 993     | 984    | 0          | 9          | 0             |
| `frames.ahk`         | 274     | 253    | 8          | 13         | 0             |
| `ledger_catalog.ahk` | 103     | 100    | 1          | 2          | 0             |
| `partial.ahk`        | 60      | 60     | 0          | 0          | 0             |
| `ngrams.ahk`         | 871     | 868    | 0          | 3          | 0             |
| `manifest_json.ahk`  | 216     | 216    | 0          | 0          | 0             |

No survivor. `rebuild.ahk` and `db.ahk` are to measure once more: two kills of the first were false, and
a branch of the second was removed since (both below).

## What the proof found

- Four survivors, in code written since the lot was closed: the second read of a history replaced while it
  was read, and a reader image whose offset is past what was read. Each has a test.
- Two false kills the tool had confirmed, `rebuild.ahk:62` and `:65`, the fifteen seconds between two
  rounds and the minute between two checkpoints. The tests that carry these durations in their names were
  not found under the changed name, and the script then stopped: that was taken for a kill. They also
  compared with the constant itself. A test now writes the two durations out.
- The eight mutants that do not load remove the only statement of a `try`, an `if` or an `else`. Played by
  hand with a statement that does nothing in its place, seven fail a named test. Nothing could see the
  eighth, in `KLR_UpgradeMediaCache`: the branch was dead, and is removed.

No bug was found in the shipped files.

## Resume

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-reader.mutation.json \
	--file='**/engine/reader/{rebuild,db}.ahk' --rejudge-unnamed --check-equivalents --workers=4 \
	--report=<outside the checkout>
```
