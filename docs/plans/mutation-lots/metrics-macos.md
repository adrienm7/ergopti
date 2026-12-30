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

The 100 % goal is not reached. The lot stopped on 27 December for lack of quota.

- 56 of 69 files have a full run: 86.92 % of 10,937 mutants, 1,431 survivors, before a
  part of the tests. 1,219 are left once the equivalents are taken out, and many of
  these are killed since. The 13 other files, the biggest ones among them, have none.
- The equivalents added on 27 December were proposed from reading and from single runs.
  No run with `--check-equivalents` has judged them.
- Nothing ran on a real Mac.
- `test_text_migration_owner.lua` kills 24 of the 29 survivors of `text_migration.lua`,
  each applied by hand. Left there: lines 77, 160 (three) and 228.
- On 27 December the listed survivors were applied again to the newer tests: 302 are left
  open. Nothing is left in `purge_copy.lua`, `purge_entries.lua`, `purge_sources.lua`,
  `sql.lua`, `wpm/menubar.lua` and `physical_accounting_mode.lua`, and one row in `transfer_host.lua`. The
  scores and counts of the table below are older: trust the TSV.
- Lines have shifted since the list was made, and some tests load a module only through a
  support fixture. A mutant that looks alive or gone must be looked for near its line and
  played against all the tests of its folder.
- The 10 rows left in `rebuild_snapshot.lua` and about half of those of `kc_bridge.lua`
  look equivalent or only change a log: none is entered in the configuration yet.
- Three bugs were fixed that day: two device keys stored by overlapping vault requests or
  after a late Keychain answer, a refused history lease answered as started, and the cause
  of an unreadable Karabiner ledger missing from the log.
- To run one test file, list it by its driver path
  (`tests/unit/metrics/engine/…`) and pass `--files=<list>` to `tests/run.lua`, from
  `apps/ergoptia/src/macos`, with `lua5.4`, `lua-luv` and `lua-filesystem` installed.

To go on: run the files of the TSV again one by one (fast with `nearest-killers.cjs`),
then the 13 files without a run; kill what is left; end with one run of the whole lot
with `--check-equivalents`. `dev` was merged for the last time at `a8492b5ee3`.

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

The maintainer decided on 29 December: repair them. Nothing below is done.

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

Full runs of 27 December, made before a part of the tests: many of the open survivors below are killed since.
The equivalents recorded are taken out of the open ones, not of the score.

| File                                                              | Score           | Open survivors |
| ----------------------------------------------------------------- | --------------- | -------------- |
| `{ergoptia.macos}/metrics/ui/menu/metrics.lua`                    | 80.44 % of 588  | 115            |
| `{ergoptia.macos}/metrics/ui/menu/scope.lua`                      | 99.16 % of 119  | 1              |
| `{ergoptia.macos}/metrics/ui/metrics_typing/projection.lua`       | 87.93 % of 232  | 24             |
| `{ergoptia.macos}/metrics/ui/metrics_typing/snapshot.lua`         | 81.38 % of 188  | 34             |
| `{ergoptia.macos}/metrics/ui/wpm/menubar.lua`                     | 76.49 % of 336  | 57             |
| `{ergoptia.macos}/metrics/ui/wpm/shared.lua`                      | 100.00 % of 51  | 0              |
| `{metrics}/src/macos/adapters/dock_frame.lua`                     | 100.00 % of 111 | 0              |
| `{metrics}/src/macos/adapters/kc_bridge.lua`                      | 72.64 % of 530  | 145            |
| `{metrics}/src/macos/adapters/network_watcher.lua`                | 98.46 % of 65   | 0              |
| `{metrics}/src/macos/adapters/private_copies.lua`                 | 99.25 % of 133  | 0              |
| `{metrics}/src/macos/adapters/saved_context.lua`                  | 94.48 % of 145  | 1              |
| `{metrics}/src/macos/adapters/topology_watcher.lua`               | 96.51 % of 86   | 0              |
| `{metrics}/src/macos/adapters/transfer_host.lua`                  | 84.05 % of 163  | 26             |
| `{metrics}/src/macos/engine/aggregator/aggregator.lua`            | 83.87 % of 31   | 5              |
| `{metrics}/src/macos/engine/aggregator/core.lua`                  | 82.44 % of 336  | 58             |
| `{metrics}/src/macos/engine/aggregator/events.lua`                | 93.92 % of 263  | 15             |
| `{metrics}/src/macos/engine/aggregator/physical.lua`              | 82.93 % of 82   | 13             |
| `{metrics}/src/macos/engine/aggregator/sql.lua`                   | 74.74 % of 194  | 45             |
| `{metrics}/src/macos/engine/aggregator/state.lua`                 | 100.00 % of 2   | 0              |
| `{metrics}/src/macos/engine/capture/host_signature.lua`           | 91.28 % of 149  | 0              |
| `{metrics}/src/macos/engine/capture/physical_accounting_mode.lua` | 82.68 % of 179  | 25             |
| `{metrics}/src/macos/engine/capture/physical_baseline.lua`        | 100.00 % of 329 | 0              |
| `{metrics}/src/macos/engine/capture/physical_clock.lua`           | 90.52 % of 116  | 10             |
| `{metrics}/src/macos/engine/capture/physical_context.lua`         | 90.45 % of 157  | 12             |
| `{metrics}/src/macos/engine/capture/physical_delivery.lua`        | 85.03 % of 688  | 52             |
| `{metrics}/src/macos/engine/capture/physical_history_session.lua` | 79.66 % of 1544 | 314            |
| `{metrics}/src/macos/engine/capture/physical_key_identity.lua`    | 100.00 % of 30  | 0              |
| `{metrics}/src/macos/engine/capture/physical_media_metrics.lua`   | 95.83 % of 24   | 1              |
| `{metrics}/src/macos/engine/capture/physical_protocol.lua`        | 91.04 % of 67   | 3              |
| `{metrics}/src/macos/engine/capture/physical_transport.lua`       | 98.40 % of 312  | 0              |
| `{metrics}/src/macos/engine/capture/physical_wire.lua`            | 94.64 % of 112  | 6              |
| `{metrics}/src/macos/engine/journal/ingest_trace.lua`             | 97.25 % of 109  | 3              |
| `{metrics}/src/macos/engine/journal/ledger_cursor.lua`            | 87.14 % of 70   | 3              |
| `{metrics}/src/macos/engine/journal/purge_copy.lua`               | 56.82 % of 44   | 18             |
| `{metrics}/src/macos/engine/journal/purge_entries.lua`            | 75.36 % of 69   | 16             |
| `{metrics}/src/macos/engine/journal/purge_ledger.lua`             | 97.84 % of 232  | 2              |
| `{metrics}/src/macos/engine/journal/purge_offline.lua`            | 95.19 % of 187  | 0              |
| `{metrics}/src/macos/engine/journal/purge_rewrite.lua`            | 94.62 % of 446  | 0              |
| `{metrics}/src/macos/engine/journal/purge_rows.lua`               | 100.00 % of 32  | 0              |
| `{metrics}/src/macos/engine/journal/purge_sources.lua`            | 62.50 % of 72   | 26             |
| `{metrics}/src/macos/engine/journal/rotation.lua`                 | 100.00 % of 654 | 0              |
| `{metrics}/src/macos/engine/journal/set_aside.lua`                | 100.00 % of 99  | 0              |
| `{metrics}/src/macos/engine/journal/timestamp.lua`                | 100.00 % of 20  | 0              |
| `{metrics}/src/macos/engine/perf/hotpath_profiler.lua`            | 96.88 % of 64   | 0              |
| `{metrics}/src/macos/engine/perf/phase_stats.lua`                 | 70.59 % of 51   | 15             |
| `{metrics}/src/macos/engine/privacy/context.lua`                  | 97.22 % of 36   | 0              |
| `{metrics}/src/macos/engine/privacy/network_name_cleanup.lua`     | 95.08 % of 122  | 1              |
| `{metrics}/src/macos/engine/privacy/text_cipher.lua`              | 98.36 % of 61   | 1              |
| `{metrics}/src/macos/engine/privacy/text_migration.lua`           | 78.68 % of 136  | 5              |
| `{metrics}/src/macos/engine/privacy/vault.lua`                    | 83.42 % of 199  | 33             |
| `{metrics}/src/macos/engine/reader/ledger_replay.lua`             | 92.18 % of 358  | 0              |
| `{metrics}/src/macos/engine/reader/rebuild_snapshot.lua`          | 73.85 % of 390  | 102            |
| `{metrics}/src/macos/engine/save_admission.lua`                   | 78.57 % of 14   | 0              |
| `{metrics}/src/macos/engine/session_machine.lua`                  | 94.67 % of 75   | 4              |
| `{metrics}/src/macos/engine/state_keys.lua`                       | 81.82 % of 22   | 4              |
| `{metrics}/src/macos/engine/studio_snapshot.lua`                  | 100.00 % of 13  | 0              |

## Files without a full run

Eleven older files and two written since. The TSV keeps the older verdicts it has of them.

- `{ergoptia.macos}/metrics/ui/metrics_apps/init.lua`
- `{ergoptia.macos}/metrics/ui/metrics_typing/init.lua`
- `{ergoptia.macos}/metrics/ui/wpm/widget.lua`
- `{metrics}/src/macos/adapters/cache_meta.lua`
- `{metrics}/src/macos/engine/capture/physical_capture.lua`
- `{metrics}/src/macos/engine/context_tracker.lua`
- `{metrics}/src/macos/engine/init.lua`
- `{metrics}/src/macos/engine/journal/log_manager.lua`
- `{metrics}/src/macos/engine/journal/sqlite_writer.lua`
- `{metrics}/src/macos/engine/privacy/ledger_seal.lua`
- `{metrics}/src/macos/engine/reader/export.lua`
- `{metrics}/src/macos/engine/reader/sqlite_reader.lua`
- `{metrics}/src/macos/engine/system/watchers.lua`
