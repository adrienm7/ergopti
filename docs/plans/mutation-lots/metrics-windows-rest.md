# Mutation lot metrics-windows-rest: handover

Branch `mutation/metrics-windows-rest-fin`. Scope: `packages/services/metrics/src/windows`
except `engine/reader`, and `apps/ergoptia/src/windows/metrics/ui` (the rest of
`apps/ergoptia/src/windows/metrics` is a mounted copy). Lane `windows`, configuration
`tools/mutation/modules/metrics-windows-rest.mutation.json`, whose entries come from
`metrics-windows.mutation.json`. What came before is on [metrics-windows.md](metrics-windows.md).

```sh
node tools/mutation/run.cjs tools/mutation/modules/metrics-windows-rest.mutation.json --file=<file> --check-equivalents --rejudge-unnamed --workers=4 --report=<json outside the checkout>
```

## State

- **Finished on 30 December.** Each of the 19 files this lot kept had its final run, with
  every test and with the equivalents judged again, over the list of the repaired
  mutation tool (`statement-hole.md`): no survivor, no mutant left without a verdict.
- 66 files went to seven other lots, so their lines in the table say "other lot". From
  `b573fc70b5`: `metrics-windows-view-fin` (`view/`, `journal/` but the prefetch),
  `-walker-fin` (`walker/`, `prefetch*.ahk`), `-capture-fin` (`capture/` but `password.ahk`,
  `keystats.ahk`, `context_owner.ahk`, `ergonomics.ahk`, `shortcuts.ahk`), `-system-fin`
  (`apps/`, `system/`) and `-wpm-fin` (`ui/menu`, `perf/`, `ui/wpm` but the two below). From
  `5897300d6d`: `-ingest-fin` (`password.ahk`, `ingest.ahk`, `ledger_version.ahk`,
  `local_time.ahk`, `json.ahk`) and `-display-fin` (`display.ahk`, `tray_readout.ahk`). The
  33 survivors `display.ahk` had on 29 December have a test or a reason since, which no run
  of this lot confirmed.
- The configuration holds no broad entry any more (`broad-equivalents.cjs` lists
  nothing). The 49 that stood for 127 mutants were read again one mutant at a time: some
  were no equivalents, and tests see them now (`test_stale_answers.ahk`,
  `test_odd_bytes.ahk`).
- Second readers read each new or split entry with the task of refuting it: 131 claims,
  then 74, 9, 11 and 42. They refuted fourteen, thirteen, one, none and two. Those, and six
  more that a test could reach, are covered by tests now, are gone, or have their reason
  corrected.
- Seven bugs of the Windows driver were fixed, each with a test seen red before:
  - With the metrics off, a `today.log` or a purge list held by another program
    stopped the start of the driver before its menu.
  - The very words `metrics_purge` typed after a purge made the next cleaning remove
    the row of that purge.
  - The speed widget hidden while a display tick ran was shown again by that tick,
    and nothing took it down.
  - The same widget painted nothing for one tick, with an error in the log, when a resize
    lost its surface in the middle of that tick.
  - A value sealed on another computer was counted twice in the log when a pause landed in
    the middle of its row during the encryption of the history.
  - A damaged purge row (a day that does not exist, unreadable details) stopped every
    later cleaning: what was purged stayed on the disk, with an error at each retry.
  - A history file rewritten in place and longer than before (a synchronization tool, a
    restored copy) was read as an append: rows counted twice, others never. The reader now
    keeps a digest of the last 6 KB it read. Its image has a new version, so the first
    dashboard after the update rebuilds it once. A change further back that leaves these
    6 KB as they were, at the same place, is not seen. The Linux importer compares the
    whole part it read.
    The 194 mutants of the lines this changed, five files of which three are in `reader/`,
    are all killed: 192 in one run, two by tests written after it and tried by hand.
- "AES refused" in `test_transfer_steps.ahk`: the test drew its salt, and a wrong key
  passes the padding of AES-CBC about once in 250 draws, which gives the empty answer
  that was seen. The fixed salt of `90d0db9680` ended it. With that salt it did not come
  back in any suite of this lot.
- `test_klr_rebuild_publication.ahk`, of the reader lot, is red now and then under Wine
  without any mutant (its fixture needs a replaced file to get a new identity). A mutant that
  it alone "kills" is judged again.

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
- A purge row is found again by the text of its `INSERT`. A row whose window name
  held a whole `INSERT OR IGNORE INTO events_system ` before the word of the action
  would be passed over. No program is known to bear such a name.
- macOS and the shared `purge_schema.sql`, read in the code and not reproduced: a purge row
  whose `utc` is a text but no time is compared as it is, and a letter comes after every
  date, so it would erase everything. Windows no longer takes such a row for a purge when it
  cleans its files; its reader applies the shared triggers, as the other systems do.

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
13. **Metrics off, journal held.** Turn the metrics off, open `today.log` in a program
    that locks it, start the driver. Expected: the menu comes as usual, and the log
    says that the history file is looked at soon.
14. **The word of a purge.** Purge, type `metrics_purge` in an editor, purge again from
    another computer. Expected: what the first purge deleted does not come back.
15. **A link among the hotstrings.** Put a symbolic link to another file in the folder of the
    hotstrings and make a copy. Expected: the copy does not hold it. Wine makes no link, so
    the test only answers for the system there.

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
- A configuration of its own, kept outside the checkout, with only the tests of one
  folder, measures a file in a few minutes. What it kills is killed; what survives there
  is then shown to every test by the final run.
- The files of `ui/wpm` are tested in child processes, so their mutants run one at a
  time: about twelve a minute for `display.ahk` on four cores.
- A default argument, the `-1` of an `OSError` and a memo that "only saves time" are no
  equivalents: a direct call, `Err.What` and a counted list see them.

## Scores

Killed over all but the equivalent and the invalid ones.

| File                                                            | Score    | Killed | Equivalent | Survived | Run       |
| --------------------------------------------------------------- | -------- | ------ | ---------- | -------- | --------- |
| `{ergoptia.windows}/metrics/ui/menu/actions.ahk`                | -        | -      | 40         | -        | other lot |
| `{ergoptia.windows}/metrics/ui/menu/metrics.ahk`                | -        | -      | 0          | -        | other lot |
| `{ergoptia.windows}/metrics/ui/menu/vault.ahk`                  | -        | -      | 0          | -        | other lot |
| `{ergoptia.windows}/metrics/ui/wpm/category_color.ahk`          | -        | -      | 4          | -        | other lot |
| `{ergoptia.windows}/metrics/ui/wpm/config.ahk`                  | -        | -      | 48         | -        | other lot |
| `{ergoptia.windows}/metrics/ui/wpm/display.ahk`                 | -        | -      | 24         | -        | other lot |
| `{ergoptia.windows}/metrics/ui/wpm/edit.ahk`                    | -        | -      | 0          | -        | other lot |
| `{ergoptia.windows}/metrics/ui/wpm/gdiplus_ownership.ahk`       | -        | -      | 3          | -        | other lot |
| `{ergoptia.windows}/metrics/ui/wpm/produced_text.ahk`           | -        | -      | 1          | -        | other lot |
| `{ergoptia.windows}/metrics/ui/wpm/tray_readout.ahk`            | -        | -      | 2          | -        | other lot |
| `{ergoptia.windows}/metrics/ui/wpm/widget.ahk`                  | -        | -      | 18         | -        | other lot |
| `{metrics}/src/windows/adapters/left_files.ahk`                 | 100.00 % | 91     | 6          | 0        | final     |
| `{metrics}/src/windows/adapters/transfer_files.ahk`             | 100.00 % | 118    | 4          | 0        | final     |
| `{metrics}/src/windows/engine/apps/categories.ahk`              | -        | -      | 15         | -        | other lot |
| `{metrics}/src/windows/engine/apps/category_edits.ahk`          | -        | -      | 1          | -        | other lot |
| `{metrics}/src/windows/engine/apps/category_store.ahk`          | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/apps/editor.ahk`                  | -        | -      | 21         | -        | other lot |
| `{metrics}/src/windows/engine/capture/av_state.ahk`             | -        | -      | 11         | -        | other lot |
| `{metrics}/src/windows/engine/capture/clipboard.ahk`            | -        | -      | 8          | -        | other lot |
| `{metrics}/src/windows/engine/capture/collection.ahk`           | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/capture/device.ahk`               | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/capture/hook.ahk`                 | -        | -      | 30         | -        | other lot |
| `{metrics}/src/windows/engine/capture/mouse.ahk`                | -        | -      | 9          | -        | other lot |
| `{metrics}/src/windows/engine/capture/password.ahk`             | -        | -      | 21         | -        | other lot |
| `{metrics}/src/windows/engine/capture/sensors.ahk`              | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/constants.ahk`                    | 100.00 % | 9      | 0          | 0        | final     |
| `{metrics}/src/windows/engine/context_owner.ahk`                | -        | -      | 12         | -        | other lot |
| `{metrics}/src/windows/engine/ergonomics.ahk`                   | -        | -      | 4          | -        | other lot |
| `{metrics}/src/windows/engine/filters.ahk`                      | 100.00 % | 719    | 51         | 0        | final     |
| `{metrics}/src/windows/engine/journal/buffer_snapshot.ahk`      | -        | -      | 1          | -        | other lot |
| `{metrics}/src/windows/engine/journal/event_id.ahk`             | -        | -      | 12         | -        | other lot |
| `{metrics}/src/windows/engine/journal/hotstring_log.ahk`        | -        | -      | 1          | -        | other lot |
| `{metrics}/src/windows/engine/journal/hotstring_units.ahk`      | -        | -      | 8          | -        | other lot |
| `{metrics}/src/windows/engine/journal/ingest.ahk`               | -        | -      | 4          | -        | other lot |
| `{metrics}/src/windows/engine/journal/io.ahk`                   | -        | -      | 5          | -        | other lot |
| `{metrics}/src/windows/engine/journal/journal.ahk`              | -        | -      | 35         | -        | other lot |
| `{metrics}/src/windows/engine/journal/ledger_version.ahk`       | -        | -      | 2          | -        | other lot |
| `{metrics}/src/windows/engine/journal/llm_journal.ahk`          | -        | -      | 14         | -        | other lot |
| `{metrics}/src/windows/engine/journal/maintenance.ahk`          | 100.00 % | 207    | 6          | 0        | final     |
| `{metrics}/src/windows/engine/journal/next_driver.ahk`          | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/journal/owner.ahk`                | -        | -      | 6          | -        | other lot |
| `{metrics}/src/windows/engine/journal/prefetch.ahk`             | -        | -      | 13         | -        | other lot |
| `{metrics}/src/windows/engine/journal/prefetch_seed.ahk`        | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/journal/purge_receipts.ahk`       | 100.00 % | 99     | 1          | 0        | final     |
| `{metrics}/src/windows/engine/journal/rollover.ahk`             | -        | -      | 19         | -        | other lot |
| `{metrics}/src/windows/engine/journal/row_format.ahk`           | -        | -      | 2          | -        | other lot |
| `{metrics}/src/windows/engine/journal/set_aside.ahk`            | 100.00 % | 116    | 11         | 0        | final     |
| `{metrics}/src/windows/engine/journal/sql.ahk`                  | -        | -      | 13         | -        | other lot |
| `{metrics}/src/windows/engine/journal/sql_append.ahk`           | -        | -      | 27         | -        | other lot |
| `{metrics}/src/windows/engine/json.ahk`                         | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/keystats.ahk`                     | -        | -      | 31         | -        | other lot |
| `{metrics}/src/windows/engine/local_time.ahk`                   | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/perf/hotpath_profiler.ahk`        | -        | -      | 16         | -        | other lot |
| `{metrics}/src/windows/engine/perf/phase_stats.ahk`             | -        | -      | 6          | -        | other lot |
| `{metrics}/src/windows/engine/privacy/hotstring_family.ahk`     | 100.00 % | 15     | 1          | 0        | final     |
| `{metrics}/src/windows/engine/privacy/ledger_purge.ahk`         | 100.00 % | 613    | 29         | 0        | final     |
| `{metrics}/src/windows/engine/privacy/roi_prune.ahk`            | 100.00 % | 103    | 10         | 0        | final     |
| `{metrics}/src/windows/engine/privacy/text_cipher.ahk`          | 100.00 % | 230    | 11         | 0        | final     |
| `{metrics}/src/windows/engine/privacy/text_migration.ahk`       | 100.00 % | 992    | 19         | 0        | final     |
| `{metrics}/src/windows/engine/privacy/text_migration_check.ahk` | 100.00 % | 101    | 2          | 0        | final     |
| `{metrics}/src/windows/engine/privacy/text_migration_sql.ahk`   | 100.00 % | 324    | 9          | 0        | final     |
| `{metrics}/src/windows/engine/privacy/trigger_roi.ahk`          | 100.00 % | 292    | 16         | 0        | final     |
| `{metrics}/src/windows/engine/privacy/vault.ahk`                | 100.00 % | 1142   | 35         | 0        | final     |
| `{metrics}/src/windows/engine/privacy/vault_keeper.ahk`         | 100.00 % | 111    | 1          | 0        | final     |
| `{metrics}/src/windows/engine/shortcuts.ahk`                    | -        | -      | 4          | -        | other lot |
| `{metrics}/src/windows/engine/system/event_owner.ahk`           | -        | -      | 7          | -        | other lot |
| `{metrics}/src/windows/engine/system/events.ahk`                | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/system/health.ahk`                | -        | -      | 3          | -        | other lot |
| `{metrics}/src/windows/engine/system/intervals.ahk`             | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/system/network.ahk`               | -        | -      | 4          | -        | other lot |
| `{metrics}/src/windows/engine/system/session_events.ahk`        | -        | -      | 4          | -        | other lot |
| `{metrics}/src/windows/engine/system/shutdown.ahk`              | -        | -      | 6          | -        | other lot |
| `{metrics}/src/windows/engine/system/virtual_desktop.ahk`       | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/system/watchers.ahk`              | -        | -      | 25         | -        | other lot |
| `{metrics}/src/windows/engine/system/window_topology.ahk`       | -        | -      | 5          | -        | other lot |
| `{metrics}/src/windows/engine/transfer/backup.ahk`              | 100.00 % | 364    | 7          | 0        | final     |
| `{metrics}/src/windows/engine/transfer/transfer.ahk`            | 100.00 % | 388    | 15         | 0        | final     |
| `{metrics}/src/windows/engine/view/hotstring_usage.ahk`         | -        | -      | 1          | -        | other lot |
| `{metrics}/src/windows/engine/view/ui.ahk`                      | -        | -      | 15         | -        | other lot |
| `{metrics}/src/windows/engine/view/webview.ahk`                 | -        | -      | 117        | -        | other lot |
| `{metrics}/src/windows/engine/view/webview_range_mount.ahk`     | -        | -      | 1          | -        | other lot |
| `{metrics}/src/windows/engine/view/webview_range_script.ahk`    | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/walker/events.ahk`                | -        | -      | 1          | -        | other lot |
| `{metrics}/src/windows/engine/walker/sql.ahk`                   | -        | -      | 0          | -        | other lot |
| `{metrics}/src/windows/engine/walker/walker_core.ahk`           | -        | -      | 0          | -        | other lot |
