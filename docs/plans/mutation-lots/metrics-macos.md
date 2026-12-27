# Mutation lot metrics-macos: handover

Branch `mutation/metrics-macos`. Scope: `packages/services/metrics/src/macos`
(except `adapters/clipboard_telemetry.lua`, measured elsewhere) and
`apps/ergoptia/src/macos/metrics/ui`. Lane `macos`, configuration
`tools/mutation/modules/metrics-macos.mutation.json`.

The mutation tool is not committed here. Take it from its branch, then run one
file at a time:

```bash
git fetch origin mutation/tool-ahk && git restore --source=aab26f7b tools/mutation
node tools/mutation/run.cjs tools/mutation/modules/metrics-macos.mutation.json \
  --workers=3 --file=<source> --report=<json>
```

`git restore` also removes files of `tools/mutation` that this branch has and the
tool branch does not: restore them, and never commit `tools/mutation/*.cjs`.

## State

The 100 % goal is not reached. About 26,500 mutants; only the files below have a
verdict, and most of them only on a 1/16 sample (last sample: 84.86 % of 1664).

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
