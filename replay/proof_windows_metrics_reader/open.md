# Open points of proof_windows_metrics_reader

| File | Mutants | States | Open |
| --- | --- | --- | --- |
| rebuild.ahk | 1037 | `{"killed":1014,"timeout":3,"equivalent":19,"invalid":1}` | 0 |
| db.ahk | 3066 | `{"killed":2963,"equivalent":65,"timeout":30,"invalid":5,"survived":3}` | 3 |
| cache.ahk | 799 | `{"killed":783,"equivalent":10,"invalid":5,"survived":1}` | 1 |
| manifest.ahk | 993 | `{"killed":984,"equivalent":9}` | 0 |
| frames.ahk | 274 | `{"killed":253,"equivalent":13,"timeout":8}` | 0 |
| ledger_catalog.ahk | 103 | `{"killed":100,"equivalent":2,"timeout":1}` | 0 |
| partial.ahk | 60 | `{"killed":60}` | 0 |
| ngrams.ahk | not finished | | |
| manifest_json.ahk | not finished | | |

Total of the finished files: `{"killed":6157,"timeout":42,"equivalent":118,"invalid":11,"survived":4}`

- db.ahk:822, occurrence 1, boolean: `false` -> `true` in `if !Restarted && IsSet(loaded_snapshot) && loaded_snapshot.Get("replaced", false) {`: survived
- db.ahk:823, occurrence 1, statement: `LoggerInfo("KLReader", "A device ledger was replaced while it was read; it is read again.")` -> `(removed)` in `LoggerInfo("KLReader", "A device ledger was replaced while it was read; it is read again.")`: survived
- db.ahk:824, occurrence 1, statement: `SQLite_Close(db)` -> `(removed)` in `SQLite_Close(db)`: survived
- cache.ahk:615, occurrence 2, comparison: `||` -> `&&` in `|| Consumed["size"] < EndOffset || Current["size"] < EndOffset`: survived
