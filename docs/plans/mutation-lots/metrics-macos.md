# Mutation lot metrics-macos: handover

Branch `mutation/metrics-macos-end`. Scope: `packages/services/metrics/src/macos`
(except `adapters/clipboard_telemetry.lua`, measured elsewhere) and
`apps/ergoptia/src/macos/metrics/ui`. Lane `macos`, configuration
`tools/mutation/modules/metrics-macos.mutation.json`.

Run one file at a time, so that each report is kept:

```bash
node tools/mutation/run.cjs tools/mutation/modules/metrics-macos.mutation.json \
  --workers=4 --file=<source> --report=<json outside the checkout>
```

`nearest-killers.cjs` of the `coordination` branch, loaded with `node -r`, plays the
likeliest tests first; it changes no verdict and makes a file many times faster.

## State

The 100 % goal is not reached. 28,183 mutants in 67 files. 36 files were measured in
full on 27 December, before most of the tests written for them; the others were never
measured in full. Equivalents found since are not in the configuration yet.

`metrics-macos.survivors.tsv` lists the survivors of each file's last run, with
the configuration's placeholders. States: `survived` (open),
`survived-reason-noted` (an agent judged it equivalent or unreachable, not
entered in the configuration), `equivalent-recorded` (proof in the
configuration), `killed-by-later-test` (applied by hand against newer tests, not
re-run through the tool), `survived-at-sample` (seen on a sample, many are
killed by tests added since).

## Decisions taken

- No guard of capture, filtering, purge, journal or history leaves the code
  because no test reaches it.
- A purge erases the typed text from the cache (`secure_delete`), from this
  device's `data.sql` and from every file that could bring it back; the rule of
  which rows stay is the shared `metrics.engine.maintenance.ledger_survivors`.
- The saved walking context holds no typed character; a word cut by a restart is
  not counted.
- With the metrics off, a recorded purge still erases this device's history file.

## Traps

- `src/macos` is mounted byte for byte into
  `apps/ergoptia/src/macos/metrics`: edit the package, then
  `node tools/build/build-module-mounts.cjs`.
- `log_manager.lua` is at its file-length ratchet: put new logic in a module.
- OS calls belong under `adapters/` (purity ledger).
- A run of the ledger files takes hours (their tests are slow); a background
  command stops at two, and the verdict cache lets a rerun carry on.
- Timed Windows tests under Wine can fail while a measure runs: do not measure
  while a push runs.
- The push checks need the site counts regenerated after new test files and
  `npm run record:check-scans` after a new module (about half an hour).
- `dev` moved the driver tests of nine modules (metrics among them) to
  `packages/<group>/<module>/tests/<os>/unit` (80fe7b4890). Merge it with
  `git -c merge.directoryRenames=true -c merge.renameLimit=0 merge origin/dev`,
  keep the newest version of this lot's tests, then `npm run gen`.

## Product work left

1. Purge limits known: nothing ran on a real Mac; large ledgers are unmeasured
   and the shared rule runs in one call over all rows; a day rollover interrupted
   mid-write delays the erasure while the metrics stay off.
2. Test gap: the saved context stays in clear (times and counts only); n-gram
   aggregates stay in clear by design.

## Ledgers whose ids restarted: not repaired

Decision wanted from the maintainer; nothing below is done.

**Facts.** Until `7c1baaf16d` a cache left empty or unfinished by a start that was
stopped was taken for a full one, and the ids of its rows started again at 1. Older
versions did the same when the temporary folder was emptied (`_scan_ledger` in
`engine/reader/export.lua`). New cases no longer happen. A `data.sql` written
meanwhile keeps two generations of rows under the same ids. Reproduced with real files
and SQLite: 3 old rows, 2 of the day, the cache emptied, then 4 new rows.

- `data.sql` holds every row; those of `today.log` are there twice, the second time
  under new ids.
- As long as the damaged cache lives, the old days are missing from the statistics.
- Once the cache is rebuilt, the old days are back and 3 of the 4 new rows are gone:
  their ids are taken, and `INSERT OR IGNORE` drops them. Nothing is lost in the file.
- An id is unique in one table only. By reading: a second copy whose id is free in its
  table is counted twice, and another device that imports the file drops the same rows.

**Recognizing one.** An id at or below one already seen, in a later batch of the same
table. The rebuild already logs « Typing ids restart at ledger byte… », but only for
typing rows, and only past a day rollover.

**Do not** just replay the ledger at a start: it hides the recent rows that the damaged
cache still shows.

**How to repair.**

1. At the replay, open a new generation where the ids restart, and give its rows ids
   above the highest one seen so far, in every table.
2. Drop a row of the new generation only when the old one holds the same row in all
   but its id: same instant, same values. Two equal rows of one generation are two rows.
3. The replay runs in slices and resumes: its saved state must hold the generation and
   its shift. The next id must follow the highest one given.
4. Either write `data.sql` again once with the new ids, through the owner of the purge's
   rewrite, or do the same shift in the importers of the three systems. The first is
   one place, but the other devices then see a replaced file: check that each of them
   reads it again from the start.
5. A purge and the vault pass rewrite `data.sql` too: neither may run at that time.

**Tests to write.** The scenario above; two restarts in one file; a restart before the
first rollover; ids free in one table and taken in another; a stop at each step; a
healthy ledger left byte for byte as it is; the import by the two other systems.

## To try on a real Mac

Nothing of this lot ran on a real Mac: the tests use a simulated Hammerspoon. Use a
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
10. **File in use.** Purge while Spotlight, Time Machine or the synchronization
    client reads the files. Expected: the message says a temporary copy is still
    in use, and that copy is gone soon after.
11. **Signs.** Type `×` and `÷`. Expected: counted as signs, not as letters.

## Scores

| File                                                              | Score at its last run | Open survivors | Measure                                                 |
| ----------------------------------------------------------------- | --------------------- | -------------- | ------------------------------------------------------- |
| `{ergoptia.macos}/metrics/ui/menu/metrics.lua`                    | 100.00 % of 37        | 0              | 1/16 sample, older than most tests                      |
| `{ergoptia.macos}/metrics/ui/menu/scope.lua`                      | 100.00 % of 8         | 0              | 1/16 sample, older than most tests                      |
| `{ergoptia.macos}/metrics/ui/metrics_apps/init.lua`               | 84.52 % of 84         | 13             | 1/16 sample, older than most tests                      |
| `{ergoptia.macos}/metrics/ui/metrics_typing/init.lua`             | 72.37 % of 76         | 21             | 1/16 sample, older than most tests                      |
| `{ergoptia.macos}/metrics/ui/metrics_typing/projection.lua`       | 80.00 % of 15         | 3              | 1/16 sample, older than most tests                      |
| `{ergoptia.macos}/metrics/ui/metrics_typing/snapshot.lua`         | 75.00 % of 12         | 3              | 1/16 sample, older than most tests                      |
| `{ergoptia.macos}/metrics/ui/wpm/menubar.lua`                     | 90.48 % of 21         | 2              | 1/16 sample, older than most tests                      |
| `{ergoptia.macos}/metrics/ui/wpm/shared.lua`                      | 100.00 % of 3         | 0              | 1/16 sample, older than most tests                      |
| `{ergoptia.macos}/metrics/ui/wpm/widget.lua`                      | 93.33 % of 60         | 4              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/adapters/dock_frame.lua`                     | 100.00 % of 7         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/adapters/kc_bridge.lua`                      | 93.94 % of 33         | 2              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/adapters/network_watcher.lua`                | 100.00 % of 4         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/adapters/topology_watcher.lua`               | 100.00 % of 5         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/adapters/transfer_host.lua`                  | 77.78 % of 9          | 2              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/aggregator/aggregator.lua`            | 100.00 % of 2         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/aggregator/core.lua`                  | 90.48 % of 21         | 2              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/aggregator/events.lua`                | 100.00 % of 17        | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/aggregator/physical.lua`              | 80.00 % of 5          | 1              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/aggregator/sql.lua`                   | 83.33 % of 12         | 2              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/host_signature.lua`           | 77.78 % of 9          | 2              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_accounting_mode.lua` | 90.91 % of 11         | 1              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_baseline.lua`        | 95.24 % of 21         | 1              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_capture.lua`         | 93.75 % of 96         | 6              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_clock.lua`           | 100.00 % of 7         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_context.lua`         | 100.00 % of 10        | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_delivery.lua`        | 95.35 % of 43         | 2              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_history_session.lua` | 91.67 % of 96         | 8              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_key_identity.lua`    | 100.00 % of 2         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_media_metrics.lua`   | 100.00 % of 2         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_protocol.lua`        | 100.00 % of 4         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_transport.lua`       | 95.00 % of 20         | 1              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/capture/physical_wire.lua`            | 100.00 % of 7         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/context_tracker.lua`                  | 90.91 % of 99         | 9              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/init.lua`                             | 79.47 % of 151        | 31             | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/journal/ingest_trace.lua`             | 97.25 % of 109        | 3              | full run of the file                                    |
| `{metrics}/src/macos/engine/journal/log_manager.lua`              | 81.54 % of 3640       | 199            | full run, older than the later tests and the purge work |
| `{metrics}/src/macos/engine/journal/purge_rows.lua`               | 96.55 % of 29         | 0              | full run, before the later purge changes                |
| `{metrics}/src/macos/engine/journal/rotation.lua`                 | 98.35 % of 665        | 0              | full run, before the later purge changes                |
| `{metrics}/src/macos/engine/journal/set_aside.lua`                | 100.00 % of 99        | 0              | full run, before the later purge changes                |
| `{metrics}/src/macos/engine/journal/sqlite_writer.lua`            | 98.37 % of 983        | 0              | full run, before the later purge changes                |
| `{metrics}/src/macos/engine/journal/timestamp.lua`                | 100.00 % of 20        | 0              | full run, before the later purge changes                |
| `{metrics}/src/macos/engine/perf/hotpath_profiler.lua`            | 75.00 % of 4          | 1              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/perf/phase_stats.lua`                 | 33.33 % of 3          | 2              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/privacy/context.lua`                  | 100.00 % of 3         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/privacy/network_name_cleanup.lua`     | 100.00 % of 7         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/privacy/text_cipher.lua`              | 100.00 % of 4         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/privacy/text_migration.lua`           | 85.71 % of 7          | 1              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/privacy/vault.lua`                    | 83.33 % of 12         | 2              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/reader/export.lua`                    | 91.67 % of 60         | 5              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/reader/ledger_replay.lua`             | 91.30 % of 23         | 2              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/reader/rebuild_snapshot.lua`          | 75.00 % of 24         | 6              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/reader/sqlite_reader.lua`             | 78.49 % of 93         | 20             | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/session_machine.lua`                  | 80.00 % of 5          | 1              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/state_keys.lua`                       | 100.00 % of 1         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/studio_snapshot.lua`                  | 100.00 % of 1         | 0              | 1/16 sample, older than most tests                      |
| `{metrics}/src/macos/engine/system/watchers.lua`                  | 69.70 % of 66         | 20             | 1/16 sample, older than most tests                      |

## Files never measured

- `{metrics}/src/macos/adapters/private_copies.lua`
- `{metrics}/src/macos/adapters/saved_context.lua`
- `{metrics}/src/macos/engine/aggregator/state.lua`
- `{metrics}/src/macos/engine/journal/ledger_cursor.lua`
- `{metrics}/src/macos/engine/journal/purge_entries.lua`
- `{metrics}/src/macos/engine/journal/purge_ledger.lua`
- `{metrics}/src/macos/engine/journal/purge_offline.lua`
- `{metrics}/src/macos/engine/journal/purge_rewrite.lua`
- `{metrics}/src/macos/engine/journal/purge_sources.lua`
- `{metrics}/src/macos/engine/save_admission.lua`
