<!-- docs/plans/mutation-lots/metrics-linux.md -->

# Mutation lot metrics-linux

Branch `mutation/metrics-linux-fin`. Scope: `packages/services/metrics/src/linux`,
what `apps/ergoptia/src/linux/metrics` holds that is not a mounted copy
(`metrics/ui`), and the listed equivalents of the shared statistics
(`metrics-common`). Lanes `linux`, and `macos` for the shared files.

The lot is finished; its page stays for its notes and its trials on a real machine.
To measure again, one file at a time so that each report is kept:

```bash
node tools/mutation/run.cjs tools/mutation/modules/metrics-linux.mutation.json \
  --workers=4 --check-equivalents --file=<source> --report=<json outside the checkout>
```

Run it in a process namespace of its own (`unshare -pf --mount-proc --kill-child`):
these sources send signals, and a mutant once sent one to every process of the user.

## State

Finished on 30 December 2026, with the tool that confirms each kill (`8dbb0e5f16`):
the 43 sources hold 18,144 mutants: 17,837 killed (70 of them by a test that no longer
ends), 306 listed as equivalent, 1 that is not a program, none left.

- The runs used a copy of the configuration outside the checkout, whose tests are
  every statistics test of the package (`{metrics}/tests/linux/unit/**`) and 65
  driver tests that load a statistics module; the tool was not changed.
- Kills kept from earlier runs were judged again when they came from a time limit or
  from one of 21 test files that share a scratch file or once failed by themselves
  (`--rejudge-doubtful`); the other kept kills were not confirmed a second time.
  Two sources were judged again whole, each kill confirmed: `metrics/ui/menu/metrics.lua`,
  for tests of other lots that can fail beside themselves reach it, and
  `journal/sqlite_writer.lua`, which the purge repair changed.
- `test_purge_damaged_row.lua` was left out of those runs, with the shared vectors it
  reads: a new JSON file throws every kept verdict away. So was the driver test
  `diagnostics/bench/test_metrics_reader_bench.lua`. They can only add kills.
- `node tools/mutation/broad-equivalents.cjs` lists nothing. Every new or split entry
  was read by a second reader told to refute it; the refuted ones became tests.
- Shared files (`metrics-common`): the 45 broad entries were split and judged one by
  one on both lanes. The 52 statements the repaired tool added were run on both lanes:
  48 killed, and the 4 others killed since by new shared cases, tried by hand on both
  lanes. The other mutants of the shared files were not measured again.
- Two tests gave false kills because they depended on the order of the cases or of the
  files; both were fixed. Every statistics test then passed with `pairs()` shuffled (5
  orders each) and in 5 random orders of all files, four of them side by side.

| File                                                                        | Mutants | Killed | Equivalent |
| --------------------------------------------------------------------------- | ------- | ------ | ---------- |
| `packages/services/metrics/src/linux/engine/keystats.lua`                   | 3429    | 3407   | 22         |
| `packages/services/metrics/src/linux/engine/journal/sqlite_writer.lua`      | 2830    | 2761   | 69         |
| `packages/services/metrics/src/linux/engine/focus_guard.lua`                | 1301    | 1278   | 22         |
| `packages/services/metrics/src/linux/engine/reader/sqlite_reader.lua`       | 872     | 858    | 14         |
| `packages/services/metrics/src/linux/engine/ledger_import.lua`              | 813     | 774    | 39         |
| `packages/services/metrics/src/linux/engine/system/metrics.lua`             | 766     | 747    | 19         |
| `packages/services/metrics/src/linux/engine/ledger.lua`                     | 724     | 717    | 7          |
| `apps/ergoptia/src/linux/metrics/ui/wpm/widget.lua`                         | 632     | 630    | 2          |
| `packages/services/metrics/src/linux/engine/journal/sqlite_child.lua`       | 588     | 553    | 35         |
| `packages/services/metrics/src/linux/adapters/wpm_surface.lua`              | 547     | 534    | 13         |
| `apps/ergoptia/src/linux/metrics/ui/wpm/tray_readout.lua`                   | 466     | 460    | 6          |
| `packages/services/metrics/src/linux/engine/ledger_rebuild.lua`             | 414     | 407    | 7          |
| `apps/ergoptia/src/linux/metrics/ui/metrics_typing/bridge.lua`              | 405     | 398    | 7          |
| `apps/ergoptia/src/linux/metrics/ui/menu/metrics.lua`                       | 400     | 393    | 7          |
| `packages/services/metrics/src/linux/engine/pointer_metrics.lua`            | 390     | 382    | 8          |
| `packages/services/metrics/src/linux/engine/aggregate_walker.lua`           | 305     | 301    | 4          |
| `apps/ergoptia/src/linux/metrics/ui/flush_bridge.lua`                       | 301     | 292    | 9          |
| `packages/services/metrics/src/linux/engine/journal/device_ledger.lua`      | 273     | 271    | 2          |
| `apps/ergoptia/src/linux/metrics/ui/metrics_apps/bridge.lua`                | 252     | 252    | 0          |
| `packages/services/metrics/src/linux/engine/privacy/vault.lua`              | 252     | 252    | 0          |
| `packages/services/metrics/src/linux/engine/apps/category_file.lua`         | 227     | 226    | 1          |
| `packages/services/metrics/src/linux/engine/preferences.lua`                | 209     | 208    | 1          |
| `packages/services/metrics/src/linux/engine/journal/sqlite_command.lua`     | 147     | 145    | 2          |
| `packages/services/metrics/src/linux/engine/journal/ledger_publication.lua` | 139     | 135    | 4          |
| `packages/services/metrics/src/linux/engine/calendar.lua`                   | 133     | 133    | 0          |
| `packages/services/metrics/src/linux/engine/system/topology_metrics.lua`    | 132     | 132    | 0          |
| `packages/services/metrics/src/linux/engine/transfer/host.lua`              | 131     | 131    | 0          |
| `packages/services/metrics/src/linux/engine/scope.lua`                      | 117     | 116    | 1          |
| `packages/services/metrics/src/linux/engine/system/proc_load.lua`           | 115     | 115    | 0          |
| `packages/services/metrics/src/linux/engine/collector.lua`                  | 107     | 107    | 0          |
| `packages/services/metrics/src/linux/engine/system/network_metrics.lua`     | 107     | 105    | 2          |
| `packages/services/metrics/src/linux/engine/journal/ledger_ports.lua`       | 92      | 91     | 1          |
| `packages/services/metrics/src/linux/engine/privacy/text_cipher.lua`        | 91      | 91     | 0          |
| `packages/services/metrics/src/linux/engine/typed_input_withheld.lua`       | 83      | 82     | 1          |
| `packages/services/metrics/src/linux/engine/left_files.lua`                 | 67      | 67     | 0          |
| `packages/services/metrics/src/linux/engine/privacy/vault_pass.lua`         | 65      | 65     | 0          |
| `packages/services/metrics/src/linux/engine/privacy/text_migration.lua`     | 38      | 37     | 1          |
| `packages/services/metrics/src/linux/engine/journal/open_probe.lua`         | 37      | 37     | 0          |
| `packages/services/metrics/src/linux/engine/perf/phase_stats.lua`           | 35      | 35     | 0          |
| `packages/services/metrics/src/linux/engine/tap_click_sources.lua`          | 34      | 34     | 0          |
| `packages/services/metrics/src/linux/engine/journal/open_rows.lua`          | 30      | 30     | 0          |
| `packages/services/metrics/src/linux/engine/studio_snapshot.lua`            | 29      | 29     | 0          |
| `packages/services/metrics/src/linux/engine/wpm/constants.lua`              | 19      | 19     | 0          |

## Bugs fixed

- One letter in the time of a purge row erased the whole history: the store of the
  three systems and `data.sql` on macOS compared it as a text (`063e10d3f1`). Windows
  had already repaired its own file (`c0792f900c`), not the shared triggers. Each
  mutant of the changed Lua lines was run, on both lanes for the shared ones, and so
  were 35 hand-made mutants of the SQL: 33 killed, and two that change nothing here
  (`+0 days` matters to an older SQLite alone, `%d` and `%+d` move a time the same).
- A purge already recorded was answered "the store is unchanged", or never
  answered, when erasing the files raised (`4a90bfcedd`).
- A SQLite child that closed its output without ending held the daemon without
  limit (`102e53d8d5`), and one the kernel no longer lets the daemon wait for held it
  as long as it lived (`3ee8145b05`, brought by this lot's own `66fcaeb8bb`). Linux
  only: macOS and Windows call SQLite in process.
- The pid of a child already waited for was -1, one line away from a signal to every
  process of the user (`dd76f071c5`). Linux only, for the same reason.
- A foreign ledger written again, not appended to, counted its rows twice, lost
  some, or applied an old purge again (`dacb3fbf10`). Fixed on macOS by its own lot.
- The applications page showed "Healthcare fitness" in English on the three systems
  (`817316e0fc`).

## Seen, not fixed

- If the store is emptied while `data.sql` stays, the file is kept but its history
  is not read back.
- A foreign ledger cut short by a sync tool empties that device's rows until the
  whole file is back.
- `focus_guard.invalidate()` reads the clock before it withdraws the secure
  verdict; no failure of that clock is known.
- `tray_readout.apply_configuration` given a table that contains itself raises after
  it removed the item.
- An open of the store whose process port raises leaves `is_available()` true
  without a media policy.
- Windows, `journal/purge_receipts.ahk` line 24: `json_extract` without `json_valid`
  fails over a purge row whose metadata is cut short. Read, not reproduced.
- An inserted row costs about 4 microseconds more when the store holds five purges:
  the price of the checked times.
- `core/logger/test_sink.lua` (another lot) fails when two copies run at once: they
  share a scratch file.
- `diagnostics/bench/test_metrics_reader_bench.lua` (another lot) fails after
  `test_pointer_focus_privacy.lua`: `coverage_hook` of the shared
  `platform/spawned_script.lua` does not know its own path once it was loaded as
  `linux/../_shared`.

## To try on a real machine

Nothing here was tried on one.

- Lock the screen for a minute with an application in front, unlock: its time must
  be counted once.
- Purge while the safety copy is on an unplugged drive, plug it back: the copy must
  be rewritten. On Linux the retry runs from the ledger pump, so it waits while the
  export is pending or the vault is not settled.
- Kill the `sqlite3` child of a running daemon: the next figures must still be saved.

## Useless code still to remove (separate `refactor` commits)

- `journal/sqlite_writer.lua`: `M.insert_*_events` (but `insert_typing_events`),
  `M.upsert_*` (but `upsert_open_walk`), `M.rebuild_media` and `M.bump_rev` have no
  caller in the product; tests use them. The `cleanup_retry` branch and the committed
  branch of `pump` cannot be reached.
- `keystats.lua`: `M.record_app_key` has no caller in the product; the `closed`
  mark put on the last run when the next one opens is never read again; the clock assertion of the n-gram writer repeats a check already made.
- `reader/sqlite_reader.lua`: `M.read_system_days` has no caller in the product.
- `privacy/text_migration.lua` line 95: its guard cannot be reached.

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

macOS (`journal/purge_copy.lua`) and Windows (`transfer/backup.ahk`) follow the same
contract.

## Product work left (not checked further)

- Linux: if the ledger's first `prepare()` is refused at start (share not
  mounted, full disk), there is no export until the next restart.
- Linux: `.gitignore` of the metrics folder is published once; not checked after
  a full disk.
- `ledger_rebuild` writes back no key-hold or shortcut n-gram rows for another
  device; not checked whether the raw rows carry them, or what the other drivers
  do.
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
- A mutant that turns off a guard can signal every process of the user: measure in a
  process namespace.
- A test that walks its cases with `pairs()` over one shared state fails in some
  orders only.
- A mutant can allocate without bound: run the harness under `ulimit -v`.
- A full run of the large files takes many hours.

The verdict cache and the harnesses of this session are not pushed.
