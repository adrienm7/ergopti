# Mutation lot metrics-windows: handover

Branch `mutation/metrics-windows`. Scope: `packages/services/metrics/src/windows`
and `apps/ergoptia/src/windows/metrics/ui` (the rest of
`apps/ergoptia/src/windows/metrics` is a mounted copy). Lane `windows`,
configuration `tools/mutation/modules/metrics-windows.mutation.json`.

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows.mutation.json --workers=N --mutant-budget=10
```

The final run takes no `--mutant-budget` and adds `--check-equivalents`. Every
figure below comes from runs with the ten second budget and without that check.

## State

- 40051 mutants in 94 files: 29986 killed (184 of them by hand, against
  tests written after the run), 62 open survivors, 833 listed equivalents,
  20 invalid, 9150 not judged.
- 23 files have no open survivor and nothing left to judge. None has had the final
  run, so no file is finished in the campaign's sense.
- The last merge of `dev` moved the metrics tests to
  `packages/services/metrics/tests/windows/unit`. The configuration follows them
  and loads (`--list`), but **no mutant has been judged since that move**.
- A verdict is carried over when the mutated line, the change and its position
  among equal ones are the same as when it was judged. The last column of the
  table says how many verdicts were given on the file's present text; the others
  are to be judged again.
- `metrics-windows.survivors.tsv` lists every survivor with its state: `survived`
  (open), `equivalent-recorded` (reason in the configuration) and
  `killed-by-later-test` (applied by hand against the newer tests).

Mostly or wholly not judged:

- `{ergoptia.windows}/metrics/ui/wpm/display.ahk`: 776 of 797 mutants
- `{ergoptia.windows}/metrics/ui/wpm/tray_readout.ahk`: 265 of 265 mutants
- `{metrics}/src/windows/engine/constants.ahk`: 9 of 9 mutants
- `{metrics}/src/windows/engine/journal/purge_receipts.ahk`: 76 of 95 mutants
- `{metrics}/src/windows/engine/privacy/ledger_purge.ahk`: 470 of 470 mutants
- `{metrics}/src/windows/engine/reader/db.ahk`: 2297 of 2987 mutants
- `{metrics}/src/windows/engine/reader/frames.ahk`: 262 of 272 mutants
- `{metrics}/src/windows/engine/reader/ledger_catalog.ahk`: 98 of 103 mutants
- `{metrics}/src/windows/engine/reader/manifest.ahk`: 962 of 989 mutants
- `{metrics}/src/windows/engine/reader/manifest_json.ahk`: 206 of 215 mutants
- `{metrics}/src/windows/engine/reader/ngrams.ahk`: 835 of 868 mutants
- `{metrics}/src/windows/engine/reader/partial.ahk`: 59 of 60 mutants
- `{metrics}/src/windows/engine/reader/rebuild.ahk`: 995 of 1032 mutants

## Decisions taken

- No guard leaves `engine/capture`, `engine/filters`, `engine/privacy`,
  `engine/journal` or `engine/transfer` because no test reaches it.
- A purge erases what this computer holds: `data.sql` and the day's rows are
  rewritten, not only hidden behind a tombstone. The tombstone is written first,
  and `ledger_purge` in `state.json` says what is still to be done, so a stopped
  or refused rewrite is taken up again, after a restart too.
- A purge asked on another device of the same folder makes this one clean its
  own files. It works with metrics off as well.
- Only a purge row passes the filter that drops rows of excluded windows.
- Files the user exported and transfer files are never touched.

## Product work left

- `KLWV_IsCurrent` no longer throws for a window that closes during its look, but
  its callers read `KLWV.windows[which]` again after it: a window closed there
  still throws.
- A crash that cuts a write inside a text and also loses `state.json` leaves an
  open quote in `data.sql`: what follows cannot be told apart from that text, by
  the reader or by a purge. Nothing repairs it.
- Read, not reproduced: `PerfProcessState` (`core/events/boot_clock.ahk`) writes 0
  and not -1 for the GDI and USER counts when `GetGuiResources` fails, and
  `_HotPathNestingOwner` divides by the clock frequency without a check.

## To try on a real Windows computer

Nothing of this lot ran on a real Windows computer: the tests run under Wine, and the ones Wine cannot run
are listed as impossible. Use a
copy of the configuration folder, since a purge cannot be undone. Type a rare
word first (for example `zyxomatic`), then look for it in the files.

1. **Plain purge.** Type the word, purge from the statistics page. Expected:
   « Métriques purgées sur chaque appareil. », empty charts without a reload,
   and the word absent from `data.sql`, from the cache and from every temporary
   copy (with the vault off, so that the text is readable).
2. **Typing during the purge.** Type without a pause while it runs, on a
   large history (several months). Expected: no lost or late key, and what was
   typed after the purge is counted.
3. **Stop during the purge.** Kill the driver just after the confirmation, then
   start it. Expected: the purge finishes at the start, and no old row returns.
4. **Day change.** Purge just before midnight, type just after. Expected: the
   rows of the new day stay.
5. **Safety copy.** With a copy folder chosen, purge. Expected: the `data.sql` of
   the copy is rewritten without the word.
6. **Copy folder away.** Unplug the drive of the copy folder, purge, plug it back.
   Expected: one warning that does not hold the keyboard, still due after a
   restart, then the copy is rewritten.
7. **Vault closed at the start.** Restart with a purge still due for the copy and
   the vault not opened yet. Expected: no warning before the vault had its
   chance to open. Known doubt: the warning may come too early.
8. **Metrics off.** Purge, turn the metrics off, restart. Expected: the erasure
   still happens, once.
9. **Two computers.** Purge on one of two computers that share the folder.
   Expected: the other one erases its own files after the synchronization.
10. **File in use.** Purge while the antivirus, OneDrive or an editor holds
    `data.sql` or the cache. Expected: the message says what is left, and it is
    erased as soon as the file is free.
11. **Page closed.** Close the statistics page during the purge, then during
    « Réinitialiser ». Expected: no error window, right figures when reopened.
12. **Copy folder changed during a copy.** Expected: the new folder is kept.

## Pitfalls

- `engine/` and `adapters/` are mounted byte for byte into the driver: edit the
  package, then run `node tools/build/build-module-mounts.cjs`.
- `module_tests.ahk` is generated from the git index: `git add` a new test before
  `npm run gen`. The site counts tracked files too.
- `engine/journal` is at its limit of files; the purge of the ledger is in
  `engine/privacy` for that reason.
- Several tests compile a function taken out of its file. A new class read by
  such a function must be added to that test's list, or the native build fails.
- Do not edit a test in the tree where a suite runs, and do not measure while a
  push or `record:check-scans` runs: timed tests then fail by load.
- A purge test left a real three second timer armed; it fired in a later test and
  ended the process, which the runner hid by replaying. `Dashboard_MetricsOn`
  disarms it now.
- `test_page_receivers` (page-receiver-reopened) races a 1 ms timer and fails now
  and then on a loaded host.
- `test_wpm_empty_source_hold_owner` fails now and then on a shared desktop (mouse
  activity) and passes alone.
- A random salt made a transfer test fail once in about 256 runs. A test that
  needs a wrong key sets its own salt.
- Timing values belong in `constants.toml`; a literal copied into a test is
  refused by the shared literal check.
- A run can leave `.digit_producer*.tmp` files in the tree of a push; the next
  push then fails.
- `windows-proxy-override-e2e` did not pass in this container when its reads were
  recorded. It covers the updater, which this lot does not touch.

## Verdict cache

The `.mutation-cache` of this session is not pushed and goes with its container.
The table and the TSV file are what is left of it.

## Scores

Killed over killed plus open, without equivalents and invalid mutants.

| File                                                            | Score                     | Open survivors | Listed equivalents | Not judged | Judged on the current source |
| --------------------------------------------------------------- | ------------------------- | -------------- | ------------------ | ---------- | ---------------------------- |
| `{ergoptia.windows}/metrics/ui/menu/actions.ahk`                | 100.00 % of 309           | 0              | 39                 | 36         | 309 of 348                   |
| `{ergoptia.windows}/metrics/ui/menu/metrics.ahk`                | 100.00 % of 32            | 0              | 0                  | 9          | yes                          |
| `{ergoptia.windows}/metrics/ui/menu/vault.ahk`                  | 100.00 % of 321           | 0              | 0                  | 24         | yes                          |
| `{ergoptia.windows}/metrics/ui/wpm/category_color.ahk`          | 100.00 % of 67            | 0              | 5                  | 7          | 67 of 72                     |
| `{ergoptia.windows}/metrics/ui/wpm/config.ahk`                  | 100.00 % of 695           | 0              | 50                 | 108        | 695 of 745                   |
| `{ergoptia.windows}/metrics/ui/wpm/display.ahk`                 | -                         | 0              | 21                 | 776        | 0 of 21                      |
| `{ergoptia.windows}/metrics/ui/wpm/edit.ahk`                    | 100.00 % of 211           | 0              | 0                  | 7          | yes                          |
| `{ergoptia.windows}/metrics/ui/wpm/gdiplus_ownership.ahk`       | 100.00 % of 414           | 0              | 3                  | 47         | 414 of 417                   |
| `{ergoptia.windows}/metrics/ui/wpm/produced_text.ahk`           | 100.00 % of 49            | 0              | 1                  | 0          | 49 of 50                     |
| `{ergoptia.windows}/metrics/ui/wpm/tray_readout.ahk`            | -                         | 0              | 0                  | all        | -                            |
| `{ergoptia.windows}/metrics/ui/wpm/widget.ahk`                  | 100.00 % of 628           | 0              | 18                 | 44         | 628 of 646                   |
| `{metrics}/src/windows/adapters/left_files.ahk`                 | 100.00 % of 75            | 0              | 0                  | 22         | yes                          |
| `{metrics}/src/windows/adapters/transfer_files.ahk`             | 100.00 % of 71            | 0              | 5                  | 24         | 71 of 76                     |
| `{metrics}/src/windows/engine/apps/categories.ahk`              | 100.00 % of 521           | 0              | 15                 | 20         | 533 of 536                   |
| `{metrics}/src/windows/engine/apps/category_edits.ahk`          | 100.00 % of 330           | 0              | 1                  | 7          | 330 of 331                   |
| `{metrics}/src/windows/engine/apps/category_store.ahk`          | 100.00 % of 279           | 0              | 0                  | 3          | yes                          |
| `{metrics}/src/windows/engine/apps/editor.ahk`                  | 99.81 % of 532            | 1              | 21                 | 0          | yes                          |
| `{metrics}/src/windows/engine/capture/av_state.ahk`             | 100.00 % of 311           | 0              | 11                 | 0          | 321 of 322                   |
| `{metrics}/src/windows/engine/capture/clipboard.ahk`            | 99.65 % of 288            | 1              | 8                  | 0          | 292 of 296                   |
| `{metrics}/src/windows/engine/capture/collection.ahk`           | 100.00 % of 4             | 0              | 0                  | 0          | yes                          |
| `{metrics}/src/windows/engine/capture/device.ahk`               | 100.00 % of 171           | 0              | 0                  | 1          | yes                          |
| `{metrics}/src/windows/engine/capture/hook.ahk`                 | 99.75 % of 1199           | 3              | 29                 | 86         | 1207 of 1228                 |
| `{metrics}/src/windows/engine/capture/mouse.ahk`                | 99.85 % of 660            | 1              | 9                  | 0          | yes                          |
| `{metrics}/src/windows/engine/capture/password.ahk`             | 99.57 % of 468            | 2              | 21                 | 5          | 484 of 489                   |
| `{metrics}/src/windows/engine/capture/sensors.ahk`              | 100.00 % of 187           | 0              | 0                  | 5          | yes                          |
| `{metrics}/src/windows/engine/constants.ahk`                    | -                         | 0              | 0                  | all        | -                            |
| `{metrics}/src/windows/engine/context_owner.ahk`                | 100.00 % of 443           | 0              | 12                 | 30         | 0 of 455                     |
| `{metrics}/src/windows/engine/ergonomics.ahk`                   | 100.00 % of 260           | 0              | 4                  | 8          | yes                          |
| `{metrics}/src/windows/engine/filters.ahk`                      | 100.00 % of 695           | 0              | 29                 | 23         | 722 of 724                   |
| `{metrics}/src/windows/engine/journal/buffer_snapshot.ahk`      | 100.00 % of 49            | 0              | 1                  | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/event_id.ahk`             | 100.00 % of 218           | 0              | 12                 | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/hotstring_log.ahk`        | 100.00 % of 83            | 0              | 1                  | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/hotstring_units.ahk`      | 100.00 % of 151           | 0              | 8                  | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/ingest.ahk`               | 98.46 % of 521            | 8              | 2                  | 46         | 0 of 523                     |
| `{metrics}/src/windows/engine/journal/io.ahk`                   | 100.00 % of 73            | 0              | 5                  | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/journal.ahk`              | 99.67 % of 603            | 2              | 35                 | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/ledger_version.ahk`       | 81.48 % of 27             | 5              | 1                  | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/llm_journal.ahk`          | 100.00 % of 181           | 0              | 14                 | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/maintenance.ahk`          | 86.93 % of 176            | 23             | 4                  | 13         | 0 of 180                     |
| `{metrics}/src/windows/engine/journal/next_driver.ahk`          | 100.00 % of 15            | 0              | 0                  | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/owner.ahk`                | 100.00 % of 93            | 0              | 6                  | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/prefetch.ahk`             | 100.00 % of 2059          | 0              | 13                 | 732        | 0 of 2072                    |
| `{metrics}/src/windows/engine/journal/prefetch_seed.ahk`        | 100.00 % of 229           | 0              | 0                  | 23         | yes                          |
| `{metrics}/src/windows/engine/journal/purge_receipts.ahk`       | 88.24 % of 17 (partial)   | 2              | 2                  | 76         | 0 of 19                      |
| `{metrics}/src/windows/engine/journal/rollover.ahk`             | 99.19 % of 369            | 3              | 19                 | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/row_format.ahk`           | 100.00 % of 87            | 0              | 2                  | 0          | yes                          |
| `{metrics}/src/windows/engine/journal/set_aside.ahk`            | 95.12 % of 82             | 4              | 7                  | 31         | 0 of 89                      |
| `{metrics}/src/windows/engine/journal/sql.ahk`                  | 99.76 % of 423            | 1              | 13                 | 1          | yes                          |
| `{metrics}/src/windows/engine/journal/sql_append.ahk`           | 99.50 % of 200            | 1              | 26                 | 0          | yes                          |
| `{metrics}/src/windows/engine/json.ahk`                         | 100.00 % of 50            | 0              | 0                  | 3          | yes                          |
| `{metrics}/src/windows/engine/keystats.ahk`                     | 99.61 % of 1027           | 4              | 31                 | 104        | 0 of 1058                    |
| `{metrics}/src/windows/engine/local_time.ahk`                   | 100.00 % of 121           | 0              | 0                  | 2          | yes                          |
| `{metrics}/src/windows/engine/perf/hotpath_profiler.ahk`        | 99.86 % of 732            | 1              | 16                 | 49         | 746 of 748                   |
| `{metrics}/src/windows/engine/perf/phase_stats.ahk`             | 100.00 % of 188           | 0              | 6                  | 2          | 193 of 194                   |
| `{metrics}/src/windows/engine/privacy/hotstring_family.ahk`     | 100.00 % of 15            | 0              | 1                  | 0          | yes                          |
| `{metrics}/src/windows/engine/privacy/ledger_purge.ahk`         | -                         | 0              | 0                  | all        | -                            |
| `{metrics}/src/windows/engine/privacy/roi_prune.ahk`            | 100.00 % of 103           | 0              | 10                 | 0          | yes                          |
| `{metrics}/src/windows/engine/privacy/text_cipher.ahk`          | 100.00 % of 228           | 0              | 13                 | 0          | yes                          |
| `{metrics}/src/windows/engine/privacy/text_migration.ahk`       | 100.00 % of 964           | 0              | 11                 | 29         | 0 of 975                     |
| `{metrics}/src/windows/engine/privacy/text_migration_check.ahk` | 100.00 % of 88            | 0              | 1                  | 13         | 88 of 89                     |
| `{metrics}/src/windows/engine/privacy/text_migration_sql.ahk`   | 100.00 % of 315           | 0              | 6                  | 12         | 0 of 321                     |
| `{metrics}/src/windows/engine/privacy/trigger_roi.ahk`          | 100.00 % of 274           | 0              | 14                 | 8          | 277 of 288                   |
| `{metrics}/src/windows/engine/privacy/vault.ahk`                | 100.00 % of 1126          | 0              | 34                 | 16         | 1141 of 1160                 |
| `{metrics}/src/windows/engine/privacy/vault_keeper.ahk`         | 100.00 % of 105           | 0              | 0                  | 5          | yes                          |
| `{metrics}/src/windows/engine/reader/cache.ahk`                 | 100.00 % of 625           | 0              | 0                  | 149        | yes                          |
| `{metrics}/src/windows/engine/reader/db.ahk`                    | 100.00 % of 688 (partial) | 0              | 2                  | 2297       | 638 of 690                   |
| `{metrics}/src/windows/engine/reader/frames.ahk`                | 100.00 % of 10 (partial)  | 0              | 0                  | 262        | 0 of 10                      |
| `{metrics}/src/windows/engine/reader/ledger_catalog.ahk`        | 100.00 % of 5 (partial)   | 0              | 0                  | 98         | 0 of 5                       |
| `{metrics}/src/windows/engine/reader/manifest.ahk`              | 100.00 % of 27 (partial)  | 0              | 0                  | 962        | 0 of 27                      |
| `{metrics}/src/windows/engine/reader/manifest_json.ahk`         | 100.00 % of 9 (partial)   | 0              | 0                  | 206        | 0 of 9                       |
| `{metrics}/src/windows/engine/reader/ngrams.ahk`                | 100.00 % of 33 (partial)  | 0              | 0                  | 835        | 0 of 33                      |
| `{metrics}/src/windows/engine/reader/partial.ahk`               | 100.00 % of 1 (partial)   | 0              | 0                  | 59         | yes                          |
| `{metrics}/src/windows/engine/reader/rebuild.ahk`               | 100.00 % of 37 (partial)  | 0              | 0                  | 995        | yes                          |
| `{metrics}/src/windows/engine/shortcuts.ahk`                    | 100.00 % of 24            | 0              | 4                  | 1          | yes                          |
| `{metrics}/src/windows/engine/system/event_owner.ahk`           | 100.00 % of 248           | 0              | 7                  | 3          | 250 of 255                   |
| `{metrics}/src/windows/engine/system/events.ahk`                | 100.00 % of 110           | 0              | 0                  | 0          | yes                          |
| `{metrics}/src/windows/engine/system/health.ahk`                | 100.00 % of 30            | 0              | 3                  | 0          | yes                          |
| `{metrics}/src/windows/engine/system/intervals.ahk`             | 100.00 % of 93            | 0              | 0                  | 0          | yes                          |
| `{metrics}/src/windows/engine/system/network.ahk`               | 100.00 % of 368           | 0              | 4                  | 1          | yes                          |
| `{metrics}/src/windows/engine/system/session_events.ahk`        | 100.00 % of 287           | 0              | 4                  | 4          | yes                          |
| `{metrics}/src/windows/engine/system/shutdown.ahk`              | 100.00 % of 202           | 0              | 6                  | 4          | 206 of 208                   |
| `{metrics}/src/windows/engine/system/virtual_desktop.ahk`       | 100.00 % of 27            | 0              | 0                  | 0          | yes                          |
| `{metrics}/src/windows/engine/system/watchers.ahk`              | 100.00 % of 686           | 0              | 25                 | 39         | 704 of 711                   |
| `{metrics}/src/windows/engine/system/window_topology.ahk`       | 100.00 % of 411           | 0              | 5                  | 0          | yes                          |
| `{metrics}/src/windows/engine/transfer/backup.ahk`              | 100.00 % of 190           | 0              | 5                  | 1          | 190 of 195                   |
| `{metrics}/src/windows/engine/transfer/transfer.ahk`            | 100.00 % of 381           | 0              | 17                 | 2          | 390 of 398                   |
| `{metrics}/src/windows/engine/view/hotstring_usage.ahk`         | 100.00 % of 111           | 0              | 1                  | 0          | yes                          |
| `{metrics}/src/windows/engine/view/ui.ahk`                      | 100.00 % of 284           | 0              | 15                 | 1          | yes                          |
| `{metrics}/src/windows/engine/view/webview.ahk`                 | 100.00 % of 2761          | 0              | 117                | 7          | 2877 of 2878                 |
| `{metrics}/src/windows/engine/view/webview_range_mount.ahk`     | 100.00 % of 40            | 0              | 1                  | 0          | yes                          |
| `{metrics}/src/windows/engine/view/webview_range_script.ahk`    | 100.00 % of 7             | 0              | 0                  | 0          | yes                          |
| `{metrics}/src/windows/engine/walker/events.ahk`                | 100.00 % of 1266          | 0              | 1                  | 4          | yes                          |
| `{metrics}/src/windows/engine/walker/sql.ahk`                   | 100.00 % of 305           | 0              | 0                  | 2          | 0 of 305                     |
| `{metrics}/src/windows/engine/walker/walker_core.ahk`           | 100.00 % of 570           | 0              | 0                  | 17         | 0 of 570                     |

## What the open survivors need

- `engine/journal/maintenance.ahk`: older than the present purge. Judge the file
  again first; then cover the refused export (no Downloads folder, `VACUUM INTO`
  refused, no reader image) and the text the user reads in each case.
- `engine/journal/ledger_version.ahk`: a ledger of a newer version is reported
  once per path, and again for another path.
- `engine/journal/ingest.ahk`, `set_aside.ahk`, `rollover.ahk`, `journal.ahk`: the
  idle limits at their exact value, the count of rows taken back, and the reason
  given by a refused step.
- `engine/capture`: the refusal of a callback and of a separator that Windows does
  not give (`password.ahk`), paste keys (`clipboard.ahk`), a parked pointer
  (`mouse.ahk`), the live push timer (`hook.ahk`).
- Others are one or two a file: see the TSV file.
