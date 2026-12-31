# Open points of proof_windows_metrics_reader

| File | Mutants | States | Open |
| --- | --- | --- | --- |
| rebuild.ahk | 1037 | `{"killed":1014,"timeout":3,"equivalent":19,"invalid":1}` | 0 |
| db.ahk | 3066 | `{"killed":2963,"equivalent":65,"timeout":30,"invalid":5,"survived":3}` | 3 |
| cache.ahk | not finished | | |
| manifest.ahk | not finished | | |
| frames.ahk | not finished | | |
| ledger_catalog.ahk | not finished | | |
| partial.ahk | not finished | | |
| ngrams.ahk | not finished | | |
| manifest_json.ahk | not finished | | |

Total of the finished files: `{"killed":3977,"timeout":33,"equivalent":84,"invalid":6,"survived":3}`

- db.ahk:822, occurrence 1, boolean: `false` -> `true` in `if !Restarted && IsSet(loaded_snapshot) && loaded_snapshot.Get("replaced", false) {`: survived
- db.ahk:823, occurrence 1, statement: `LoggerInfo("KLReader", "A device ledger was replaced while it was read; it is read again.")` -> `(removed)` in `LoggerInfo("KLReader", "A device ledger was replaced while it was read; it is read again.")`: survived
- db.ahk:824, occurrence 1, statement: `SQLite_Close(db)` -> `(removed)` in `SQLite_Close(db)`: survived
