# Mutation lot metrics-windows-walker: handover

Branch `mutation/metrics-windows-walker-fin`. Five files taken over from the lot
[metrics-windows-rest](metrics-windows-rest.md), under `packages/services/metrics/src/windows/engine`:
`journal/prefetch.ahk`, `journal/prefetch_seed.ahk`, `walker/events.ahk`, `walker/walker_core.ahk` and
`walker/sql.ahk`. Lane `windows`, configuration of the parent lot. The two files of the purge, `journal/purge_receipts.ahk` and
`privacy/ledger_purge.ahk`, belong to the parent lot: a repair changed them here, so they are measured here too.

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-rest.mutation.json --file="packages/services/metrics/src/windows/engine/{journal/prefetch*,journal/purge_receipts,privacy/ledger_purge,walker/*}.ahk" --check-equivalents --rejudge-unnamed --prove-kept --workers=4 --report=<json outside the checkout>
```

## State

- **31 December, at `9ad1dcf265`: 100 % over the 6013 mutants**, with the equivalents judged again.
  Nothing survives, nothing is left not judged, no entry stands for several mutants.

  | File                         | Killed | Time limit | Equivalent | Does not load |
  | ---------------------------- | ------ | ---------- | ---------- | ------------- |
  | `journal/prefetch.ahk`       | 2727   | 8          | 89         | 1             |
  | `journal/prefetch_seed.ahk`  | 244    | 0          | 16         | 0             |
  | `walker/events.ahk`          | 1273   | 0          | 3          | 0             |
  | `walker/walker_core.ahk`     | 586    | 1          | 3          | 0             |
  | `walker/sql.ahk`             | 307    | 0          | 0          | 0             |
  | `journal/purge_receipts.ahk` | 99     | 0          | 1          | 0             |
  | `privacy/ledger_purge.ahk`   | 614    | 12         | 29         | 0             |

- `--prove-kept`: 5032 kept kills were played again, each alone with its test. 5023 held and 9
  fell; the 9 were judged again.
- A second reader read each new or split entry with the task of refuting it. What they refuted has
  a test now.
- One bug of the Windows driver was fixed, with tests seen red before. The time of a purge asked on another
  computer was not checked: a damaged one (`zzz`) sorts after every date, and this computer then removed its whole
  `data.sql`. Metadata cut short stopped the list of purges, hence the save of the reader image. The rule that
  read this computer's own purge rows now serves both, the pending request of `state.json` included. Files:
  `privacy/ledger_purge.ahk`, `journal/purge_receipts.ahk`; tests: `test_purge_foreign_damaged.ahk`. A purge whose local time alone is damaged is remembered after a stop too. The other two
  systems got the same check in `063e10d3f1`, on the branch of the lot `metrics-linux`.

## Two unstable tests, repaired

Both were red now and then without any mutant and gave false kills, some even after `--prove-kept`. The
cause is in the tests, not in the shipped code. Each fixture has a test now, seen red with the former one.

- `test_klr_rebuild_publication.ahk`, three tests: `_KLRDC_WriteLedger` deleted the ledger, then created it. The
  file system can give the number of the deleted file to the new one, which the reader then takes for the same
  file. The new ledger is written beside the old one and moved over it. `test_replaced_ledger.ahk` writes
  twenty in a row.
- « empty shutdown repairs SQL compensation » (`test_sql_write_compensation.ahk`): `JournalHome_Run`, which 36
  files use, gave back its lists but not what they held. A release of the mouse asks for a look at the window in
  front, which could close the session during `test_mouse_buttons.ahk` and queue a row. That row stayed, and an
  exit then had something to save. The home works on copies (`test_home_lists.ahk`), the drag test is
  not interrupted any more, and the shutdown test sets all it asserts about.
- Found on the way: `test_system_watcher_intervals.ahk` left the computer « locked », which turned 13 tests of
  `test_manifest_contract.ahk` red in some orders.

With every metrics test in one process, as the mutation tool runs them, the shutdown test was red in 6 runs of
12 before and in none of 10 after. The kills these two tests alone named are judged again with the repaired fixtures: no
kill of the final run rests on either test: the two that rested on the
shutdown test were removed and judged again; one is an equivalent, the other is killed by `walker-finger-map`.

## Changes in the shipped code

Besides that repair, `prefetch.ahk` only, without a change of behavior: the arguments of the worker are built by a function of
their own, and `KLPF_SystemKeycodeLayout` takes the Windows function it calls, so that a test can give
another keyboard layout.

## Lines no test can run

The list of the Windows lines no test ran held 39 lines of the metrics outside the capture lot. 20 run now, 14 of
them by new tests, each seen red with the line broken. The 19 others cannot run here:

| Line                                                             | Why                                                                                                                    |
| ---------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| `journal/prefetch.ahk`: a search path that ends with a backslash | Such a search finds nothing.                                                                                           |
| `journal/prefetch.ahk`: the two refusals of a new id             | The call throws by itself, and the buffer is always large enough.                                                      |
| `journal/prefetch.ahk`: the guard around the end of a job        | Nothing in the guarded call throws.                                                                                    |
| `journal/prefetch.ahk`: a key label of code 0, an empty label    | Windows answers neither.                                                                                               |
| `view/webview.ahk`: the failure of the last warm-up step         | Nothing after that step can throw.                                                                                     |
| `filters.ahk`: more than one event at once                       | The caller asks for one event before any hook is placed.                                                               |
| `journal/event_id.ahk`: the two read refusals                    | Only a range locked by another program gives them, and Wine locks none. `event-id-read-refusal` plays them on Windows. |
| `journal/io.ahk`: a refused write                                | Only a failing disk gives it.                                                                                          |
| `journal/journal.ahk`: a recovery that throws                    | The recovery catches its own refusals.                                                                                 |
| `journal/ledger_version.ahk`: an operating system error          | No call there raises one.                                                                                              |
| `journal/llm_journal.ahk`: a failed encoding                     | Nothing throws for a Map.                                                                                              |
| `journal/sql.ahk`: an empty encoded value                        | An encoded value is never empty.                                                                                       |
| `perf/phase_stats.ahk`: an empty family                          | No family is empty.                                                                                                    |
| `reader/ledger_catalog.ahk`: a search that does not close        | A valid search handle always closes.                                                                                   |
| `transfer/transfer.ahk`: a file cut between two calls            | It takes another program between the two.                                                                              |

## Seen, not repaired

- `test_released_files_update.ahk` and `test_text_migration.ahk` leave `Keystats.initialized` on for the tests after
  them. No test is known to fail from it.
- A stored typing row that holds a number in place of a character makes the SQL of its batch throw: it is
  refused and not counted. Whether one such row stops a whole rebuild was read in the code, not reproduced. The
  Linux rebuild refuses such a row too.
- `tools/mutation/ahk-process.cjs` reads the plan of a test process while it is written. A line read before it is
  whole stops the run with « Cannot read properties of undefined » in `windowsTestName`, seen once here. The same
  command goes on from the kept verdicts.
- `page-receiver-reopened` failed under three mutants and passed when each was played again. No kill rests on it; its cause
  was not looked for.
- A mutation run that is stopped leaves its Wine folder. When a test had removed the right to read a folder
  there, the next run stops with `EACCES` until that folder is removed by hand.

## To try on a real Windows computer

Nothing of this lot ran on a real Windows computer.

1. Compiled driver: open both statistics pages, then change the range. Expected: each request fills the page. The
   command line of the worker names no script in a compiled driver, and Wine only ran the other form.
2. A keyboard layout other than the first one of the system: the labels of the keys in the statistics are those of
   the layout in use.
3. Run `event-id-read-refusal` and the tests with a linked folder: Wine cannot play a locked range.
4. Two computers that share the folder, on a copy: in the `data.sql` of the first, replace the time in a
   `metrics_purge` row by `zzz`, then open the statistics on the second. Expected: the `data.sql` of the second keeps
   its rows.
