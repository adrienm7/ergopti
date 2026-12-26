<!-- docs/plans/mutation-lots/metrics-linux.md -->

# Mutation lot metrics-linux: handover

Branch `mutation/metrics-linux`. Scope: `packages/services/metrics/src/linux` and
what `apps/ergoptia/src/linux/metrics` holds that is not a mounted copy
(`metrics/ui`). Lane `linux`, configuration
`tools/mutation/modules/metrics-linux.mutation.json`.

## Command

The campaign measured with the tool of commit `aab26f7b`
(`origin/mutation/tool-ahk`). Restoring `tools/mutation` from it also removes the
lot's configuration from the worktree, so take that file back:

```bash
git fetch origin mutation/tool-ahk
git restore --source=aab26f7b tools/mutation
git checkout HEAD -- tools/mutation/modules/metrics-linux.mutation.json
node tools/mutation/run.cjs tools/mutation/modules/metrics-linux.mutation.json --workers=3 --file=<source> --report=<json>
```

Never commit `tools/mutation/*.cjs`. The configuration names every metrics test,
which is too slow for this lot: each file of the last run was measured with a
copy of the configuration whose `tests` lists only the unit tests that require
the module (directly or through a support file). A full test list can only kill
more.

## State

- 37 of 43 sources have a figure: 1142 survivors left of 15794 mutants (92.8 % killed).
  This is not one run: each row says where its figure comes from.
- No file has a final run of the whole configuration. "Hand harness" figures
  apply the tool's mutants one by one against a chosen test list; "upper bound"
  means tests added since were not all re-run.
- `metrics-linux.survivors.tsv` lists the survivors of each file's last recorded
  run: `survived` (open), `equivalent-listed` (reason below, not yet in the
  configuration), `new-test-not-rerun`.
- The configuration's `equivalents` list is empty: the reasons below still have
  to be checked against a real input and recorded there.
- The last passes on `focus_guard.lua` (84 left) and `aggregate_walker.lua`
  (12 left) lost their survivor files; the table and the TSV hold the lists those
  passes started from.

| File                                                                        | Score           | Open survivors | Measure                     |
| --------------------------------------------------------------------------- | --------------- | -------------- | --------------------------- |
| `packages/services/metrics/src/linux/engine/keystats.lua`                   | 90.36 % of 3412 | 329            | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/journal/sqlite_writer.lua`      | 94.75 % of 2877 | 151            | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/focus_guard.lua`                | 90.79 % of 1292 | 119            | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/journal/sqlite_child.lua`       | 82.89 % of 602  | 103            | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/apps/category_file.lua`         | 68.72 % of 227  | 71             | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/system/topology_metrics.lua`    | 51.15 % of 131  | 64             | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/ledger_import.lua`              | 92.08 % of 783  | 62             | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/aggregate_walker.lua`           | 91.88 % of 308  | 25             | hand harness, upper bound   |
| `packages/services/metrics/src/linux/adapters/wpm_surface.lua`              | 95.82 % of 550  | 23             | hand harness, upper bound   |
| `apps/ergoptia/src/linux/metrics/ui/metrics_typing/bridge.lua`              | 94.71 % of 397  | 21             | hand harness, upper bound   |
| `apps/ergoptia/src/linux/metrics/ui/flush_bridge.lua`                       | 94.02 % of 301  | 18             | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/ledger_rebuild.lua`             | 95.69 % of 418  | 18             | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/journal/sqlite_command.lua`     | 88.44 % of 147  | 17             | older tool run, upper bound |
| `apps/ergoptia/src/linux/metrics/ui/wpm/widget.lua`                         | 97.47 % of 632  | 16             | hand harness, upper bound   |
| `apps/ergoptia/src/linux/metrics/ui/menu/metrics.lua`                       | 96.77 % of 402  | 13             | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/collector.lua`                  | 87.85 % of 107  | 13             | older tool run, upper bound |
| `packages/services/metrics/src/linux/engine/ledger.lua`                     | 98.32 % of 715  | 12             | hand harness, upper bound   |
| `apps/ergoptia/src/linux/metrics/ui/wpm/tray_readout.lua`                   | 97.63 % of 464  | 11             | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/left_files.lua`                 | 89.55 % of 67   | 7              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/wpm/constants.lua`              | 63.16 % of 19   | 7              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/calendar.lua`                   | 96.24 % of 133  | 5              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/journal/device_ledger.lua`      | 97.85 % of 233  | 5              | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/typed_input_withheld.lua`       | 93.98 % of 83   | 5              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/journal/ledger_publication.lua` | 97.08 % of 137  | 4              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/perf/phase_stats.lua`           | 88.24 % of 34   | 4              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/privacy/text_migration.lua`     | 89.47 % of 38   | 4              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/scope.lua`                      | 96.58 % of 117  | 4              | tool run, narrow test list  |
| `apps/ergoptia/src/linux/metrics/ui/metrics_apps/bridge.lua`                | 98.85 % of 260  | 3              | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/privacy/vault.lua`              | 98.66 % of 224  | 3              | hand harness, upper bound   |
| `packages/services/metrics/src/linux/engine/system/network_metrics.lua`     | 97.12 % of 104  | 3              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/preferences.lua`                | 99.52 % of 209  | 1              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/studio_snapshot.lua`            | 96.55 % of 29   | 1              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/journal/open_rows.lua`          | 100.00 % of 30  | 0              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/privacy/text_cipher.lua`        | 100.00 % of 91  | 0              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/privacy/vault_pass.lua`         | 100.00 % of 65  | 0              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/tap_click_sources.lua`          | 100.00 % of 34  | 0              | tool run, narrow test list  |
| `packages/services/metrics/src/linux/engine/transfer/host.lua`              | 100.00 % of 122 | 0              | tool run, narrow test list  |

## Files never measured

`pointer_metrics.lua`, `sqlite_reader.lua` and `system/metrics.lua` only had a
small sample; the other three have no test that requires them directly, so give
them the tests of the module that loads them.

- `packages/services/metrics/src/linux/engine/journal/ledger_ports.lua`
- `packages/services/metrics/src/linux/engine/journal/open_probe.lua`
- `packages/services/metrics/src/linux/engine/pointer_metrics.lua`
- `packages/services/metrics/src/linux/engine/reader/sqlite_reader.lua`
- `packages/services/metrics/src/linux/engine/system/metrics.lua`
- `packages/services/metrics/src/linux/engine/system/proc_load.lua`

## Where to start

1. `focus_guard.lua`, `keystats.lua`, `sqlite_writer.lua`, `sqlite_child.lua`:
   most of what is left was judged equivalent or useless code by reading only.
2. `apps/category_file.lua` (71) and `system/topology_metrics.lua` (64): real
   gaps, no triage yet. They hold what the user saved and what is recorded.
3. `aggregate_walker.lua`, `adapters/wpm_surface.lua`, `ledger_import.lua`.

## Useless code still to remove (separate `refactor` commits)

- `journal/sqlite_writer.lua`: `M.insert_*_events`, `M.upsert_*`,
  `M.rebuild_media` and `M.bump_rev` have no production caller; the `derived`
  argument of `_raw_sql.typing` is never passed; `_media_terminal_debt` fields are
  never read; the trigger-name dedupe and the `array(payload.raw.roi)` repeat.
- `journal/sqlite_child.lua`: the unused signal return and the unreachable
  `count == 0` exit.
- `keystats.lua`: `_password_apps` (only a log count), `wpm_ring` and
  `char_window` (never read), the live `_app_stats` title-ms and n-gram copies,
  `state.constructing`, the shadow locals `dispatch_flush` resets anyway,
  `_stop_fallback_attempted`, fallbacks for a collector that always loads,
  unreachable serializer branches, `M.record_app_key`.
- `ledger_import.lua`: the unused third return value and the unreachable mtime
  fallback. `ledger_rebuild.lua`: key-type and hex checks that cannot fail.
- `aggregate_walker.lua`: `or 0` after a value never nil, an always-true test.
- `privacy/text_migration.lua` line 95 and 131, `privacy/vault.lua` line 117,
  `ledger.lua` `table.sort(keys)`.

## Equivalents already reasoned

- `calendar.lua`: assert and log strings; absent ffi makes `cdef` fail anyway;
  the real `clock_gettime` refuses a non-buffer.
- `collector.lua`: log strings; `prune_wpm_ring` ignores a non-number;
  `session_timeout_ms` is stored and never read.
- `scope.lua` 60 and 65: both modes write every widget and panel path.
- `typed_input_withheld.lua` 53: a nil observer under `pcall` changes nothing.
- `perf/phase_stats.lua` 68 and 69: inside the reset hook only tests call.
- `journal/ledger_publication.lua` 63, 74, 85: any other status reads as done.
- Newline joins between statements that each end with `;` (writer, ledger).

A removed check must never be one that protects privacy, history, capture or
purge behavior just because no test reaches it (parent's rule).

## Decisions taken

- Purge also erases typed text from `data.sql`: the store is the authority, the
  exporter regenerates the file (temporary, fsync, read back, rename); only the
  newest own tombstone is kept; a refused replacement answers "not finished" and
  is retried at the next start. The shared rule is `M.ledger_survivors` in
  `common/maintenance.lua`, with its vectors in
  `_shared/tests/corpus/keystats/purge_rewrite_vectors.json`. Linux regenerates
  from the store and does not call the rule.
- The F24 release mask is excluded from statistics by its origin, not by its code.
- Each shipped bug has its own `fix` commit with its test seen red.

## Safety copy: contract for the three systems

The maintainer's decision, word for word:

> « Purger » also replaces the safety copy made by « Garder une copie de mes
> statistiques dans… ». Contract for the three systems: after the purge of
> data.sql is durable, the configured copy is rewritten from the purged file at
> once, through the existing backup job (temporary file, then rename; this
> device's file only); if its folder cannot be reached (drive unplugged), the
> refresh stays due, is recorded, and runs the first time the folder is back, also
> after a restart; the user is told the copy still holds the old history until
> then (i18n skill, 21 locales, one shared text: you write it, the two others
> reuse it). Files the user exported by hand are never touched. With no copy
> configured nothing changes.

Done (commit `fix(metrics): rewrite the safety copy's ledger after a purge`):

- Shared job `common/transfer/backup_job.lua`: `purged(device_id)` records the
  refresh, then tries it; `daily()` retries it every `purge_retry_seconds` (60);
  the warning is given once per purge; a purge made during a copy or a refresh
  keeps it due.
- A refresh only replaces a file the copy already holds, so an empty folder left
  at an unplugged drive's mount point is not taken for the copy.
- Shared text `dialog.metrics.backup_purge_pending` (21 locales), shown by
  `transfer_service.lua`.
- Shared cases `_shared/tests/lua/metrics/backup_refresh_contract.lua`, run by
  the Linux and macOS suites.
- Linux: `ledger.lua` calls `after_purge` once its regenerated `data.sql` covers
  a new purge, before recording it.

Left:

- macOS: call `service.backup.purged(device_id)` once its `data.sql` rewrite is
  durable (and keep the purge unfinished if it answers false). The shared job,
  text and warning are already wired; without that call nothing is refreshed.
- Windows: the same contract in `metrics/engine/transfer/backup.ahk`, with the
  same locale key and the same cases.
- Linux: the retry runs from the ledger pump, so it waits while the export is
  pending or the vault is not settled; not tried on a real unplugged drive.

## Product work left (not checked further)

- Linux: if the ledger's first `prepare()` is refused at start (share not
  mounted, full disk), there is no export until the next restart.
- Linux: `.gitignore` of the metrics folder is published once; not checked after
  a full disk.
- `ledger_rebuild` writes back no key-hold or shortcut n-gram rows for another
  device; not checked whether the raw rows carry them, or what the other drivers
  do.
- `_shared/layouts/data/keycodes/azerty.json` gives `a` the right little finger:
  the hands look mirrored.
- macOS and Windows: no start-up cleanup of `transfer-*` work folders was found
  (read only). Purge reset of word counts and trigger memory lives in the shared
  `trigger_roi.lua`: check that both drivers reset it.

## Pitfalls

- Edit `packages/services/metrics/src`, never the mounts; `npm run gen` rewrites
  them and the two site data files.
- New tests are registered in `tests/manifests/metrics.lua`; test folders hold at
  most 40 entries.
- A worktree whose `node_modules` is a symlink makes `check-scans` fail
  ("reads node_modules"): push from a checkout with a real folder.
- A shallow clone makes the push planner fail with `ENOBUFS`.
- A mutant can allocate without bound: run the harness under `ulimit -v`.
- A full run of the large files takes many hours.

The verdict cache and the harnesses of this session are not pushed.
