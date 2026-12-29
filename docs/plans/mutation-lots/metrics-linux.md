<!-- docs/plans/mutation-lots/metrics-linux.md -->

# Mutation lot metrics-linux: handover

Branch `mutation/metrics-linux-fin`. Scope: `packages/services/metrics/src/linux`,
what `apps/ergoptia/src/linux/metrics` holds that is not a mounted copy
(`metrics/ui`), and the listed equivalents of the shared statistics
(`metrics-common`). Lanes `linux`, and `macos` for the shared files.

## Command

```bash
node tools/mutation/run.cjs tools/mutation/modules/metrics-linux.mutation.json --workers=4 --file=<source> --report=<json>
```

The configuration names every Linux unit test, the driver's and the package's
(until 29 December it named only the driver's folder, which the statistics tests
had left). That is too slow for this lot: each file is measured in two passes with
a copy of it outside the checkout, the tool unchanged, that names the package's
tests (`{metrics}/tests/linux/unit/**`). The first pass runs, for each mutant, the
twelve short tests that cover most of the file; the second runs every statistics
test on what survived. No figure below comes from the driver's folder alone.
The nearest tests go first (`nearest-killers.cjs`, branch `coordination`).

## State on 29 December 2026: under way

- The 43 sources are measured by the first pass: 18080 mutants, 2582 left by it.
- Every survivor of the files marked "settled" was then killed by a test tried by
  hand against that mutant, or listed in the configuration under its own reason
  and read again by a second reader (one entry of `ledger_import.lua`, written after
  the last list, still waits for both). The full pass that confirms it is not run.
- `sqlite_writer.lua` and `keystats.lua` are open: the first pass left out their
  slow tests (real SQLite files), so most of their survivors are expected to die in
  the full pass, under way. `metrics-linux.survivors.tsv` lists them (`first-pass`).
- No entry of the two configurations covers more than one mutant
  (`node tools/mutation/broad-equivalents.cjs` lists none). The 64 broad entries of
  the shared files, 174 mutants, became 88 entries of one mutant and 86 kills.
- Not re-measured since: the shared files as a whole, on either lane.

| File                                                                        | Mutants | Left by the first pass | Now                       |
| --------------------------------------------------------------------------- | ------- | ---------------------- | ------------------------- |
| `packages/services/metrics/src/linux/engine/journal/sqlite_writer.lua`      | 2825    | 1181                   | open, full pass under way |
| `packages/services/metrics/src/linux/engine/keystats.lua`                   | 3417    | 384                    | open, full pass under way |
| `packages/services/metrics/src/linux/engine/reader/sqlite_reader.lua`       | 872     | 310                    | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/system/metrics.lua`             | 766     | 190                    | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/ledger.lua`                     | 724     | 107                    | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/focus_guard.lua`                | 1293    | 101                    | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/journal/sqlite_child.lua`       | 593     | 66                     | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/ledger_import.lua`              | 792     | 56                     | settled, to confirm       |
| `apps/ergoptia/src/linux/metrics/ui/metrics_typing/bridge.lua`              | 405     | 20                     | settled, to confirm       |
| `apps/ergoptia/src/linux/metrics/ui/wpm/widget.lua`                         | 632     | 15                     | settled, to confirm       |
| `packages/services/metrics/src/linux/adapters/wpm_surface.lua`              | 543     | 14                     | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/calendar.lua`                   | 133     | 14                     | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/aggregate_walker.lua`           | 308     | 13                     | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/collector.lua`                  | 107     | 13                     | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/pointer_metrics.lua`            | 390     | 12                     | settled, to confirm       |
| `apps/ergoptia/src/linux/metrics/ui/flush_bridge.lua`                       | 301     | 11                     | settled, to confirm       |
| `apps/ergoptia/src/linux/metrics/ui/menu/metrics.lua`                       | 399     | 10                     | settled, to confirm       |
| `apps/ergoptia/src/linux/metrics/ui/wpm/tray_readout.lua`                   | 464     | 10                     | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/ledger_rebuild.lua`             | 418     | 9                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/privacy/vault.lua`              | 252     | 7                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/typed_input_withheld.lua`       | 83      | 6                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/journal/ledger_ports.lua`       | 92      | 5                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/journal/ledger_publication.lua` | 137     | 4                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/preferences.lua`                | 209     | 4                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/privacy/text_migration.lua`     | 38      | 4                      | settled, to confirm       |
| `apps/ergoptia/src/linux/metrics/ui/metrics_apps/bridge.lua`                | 251     | 3                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/scope.lua`                      | 117     | 3                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/journal/device_ledger.lua`      | 266     | 2                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/journal/sqlite_command.lua`     | 147     | 2                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/system/network_metrics.lua`     | 104     | 2                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/system/proc_load.lua`           | 115     | 2                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/apps/category_file.lua`         | 227     | 1                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/journal/open_probe.lua`         | 37      | 1                      | settled, to confirm       |
| `packages/services/metrics/src/linux/engine/journal/open_rows.lua`          | 30      | 0                      | none left                 |
| `packages/services/metrics/src/linux/engine/left_files.lua`                 | 67      | 0                      | none left                 |
| `packages/services/metrics/src/linux/engine/perf/phase_stats.lua`           | 34      | 0                      | none left                 |
| `packages/services/metrics/src/linux/engine/privacy/text_cipher.lua`        | 91      | 0                      | none left                 |
| `packages/services/metrics/src/linux/engine/privacy/vault_pass.lua`         | 65      | 0                      | none left                 |
| `packages/services/metrics/src/linux/engine/studio_snapshot.lua`            | 29      | 0                      | none left                 |
| `packages/services/metrics/src/linux/engine/system/topology_metrics.lua`    | 131     | 0                      | none left                 |
| `packages/services/metrics/src/linux/engine/tap_click_sources.lua`          | 34      | 0                      | none left                 |
| `packages/services/metrics/src/linux/engine/transfer/host.lua`              | 123     | 0                      | none left                 |
| `packages/services/metrics/src/linux/engine/wpm/constants.lua`              | 19      | 0                      | none left                 |

## Bugs fixed

- A purge already recorded was answered "the store is unchanged", or never
  answered, when erasing the files raised (`4a90bfcedd`).
- A SQLite child that closed its output without ending held the daemon without
  limit (`102e53d8d5`). Linux only: macOS and Windows call SQLite in process.
- A foreign ledger written again, not appended to, counted its rows twice, lost
  some, or applied an old purge again (`dacb3fbf10`). The same defect on macOS
  belongs to its own lot.

## Seen, not fixed

- If the store is emptied while `data.sql` stays, the file is kept but its history
  is not read back.
- A foreign ledger cut short by a sync tool empties that device's rows until the
  whole file is back.
- `focus_guard.invalidate()` reads the clock before it withdraws the secure
  verdict; no failure of that clock is known.
- `test_keystats_machine_and_start.lua`, "reads the sampler's day totals only from
  the database it was bound to", failed once among 33 other collector tests: state
  leaks from one test file to another, cause not looked for.

## To try on a real machine

Nothing here was tried on one.

- Lock the screen for a minute with an application in front, unlock: its time must
  be counted once.
- Purge while the safety copy is on an unplugged drive, plug it back: the copy must
  be rewritten.

## Useless code still to remove (separate `refactor` commits)

Written by the previous pass for the two open files, not read again yet:

- `journal/sqlite_writer.lua`: `M.insert_*_events`, `M.upsert_*`,
  `M.rebuild_media` and `M.bump_rev` have no production caller; the `derived`
  argument of `_raw_sql.typing` is never passed; `_media_terminal_debt` fields are
  never read; the trigger-name dedupe and the `array(payload.raw.roi)` repeat.
- `keystats.lua`: `_password_apps` (only a log count), `wpm_ring` and
  `char_window` (never read), the live `_app_stats` title-ms and n-gram copies,
  `state.constructing`, the shadow locals `dispatch_flush` resets anyway,
  `_stop_fallback_attempted`, fallbacks for a collector that always loads,
  unreachable serializer branches, `M.record_app_key`.
- `reader/sqlite_reader.lua`: `M.read_system_days` has no caller in the product.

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
