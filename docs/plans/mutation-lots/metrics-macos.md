# Mutation lot metrics-macos

Branch `mutation/metrics-macos-fin`. Scope: `packages/services/metrics/src/macos`
(except `adapters/clipboard_telemetry.lua`, measured elsewhere) and
`apps/ergoptia/src/macos/metrics/ui`. Lane `macos`, configuration
`tools/mutation/modules/metrics-macos.mutation.json`.

The lot is finished; its page stays for its notes and its trials on a real Mac. To measure
again, run one file or one group at a time, so that each report is kept:

```bash
node tools/mutation/run.cjs tools/mutation/modules/metrics-macos.mutation.json \
  --workers=4 --check-equivalents --file=<source> --report=<json outside the checkout>
```

## State

Finished on 30 December 2026: every mutant of the 74 files is killed by a test or listed
as equivalent with its own reason, over the list of the repaired tool (`6ff898be1f`).

- `broad-equivalents.cjs` lists nothing. A second reader tried to refute every reason: the
  refuted ones became tests.
- The run that judged the lot also found a test that failed one time in thirteen, and behind
  it a fault of the driver: a repaired history file followed by a purge could keep the former
  statistics. Its verdicts were thrown away and every file was judged again.
- Coverage of a second Lua process is only written at `os.exit`: a test that runs one must end
  it with `os.exit(true, true)`, or its lines look unplayed.
- Nothing ran on a real Mac.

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
  `node tools/build/mounts/build-module-mounts.cjs`.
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

## Ledgers whose ids restarted: repaired

Decided by the maintainer on 29 December: the file is written again once, by this Mac.

**What happened.** Until `7c1baaf16d` a cache left empty by a start that was stopped was
taken for a full one, and its rows were numbered from 1 again. `data.sql` then holds two
rows under one number, and every cache built from it hides the later one.

**What is done** (`id_restarts.lua`, `id_repair.lua`, `kept_ledger.lua`). After an ingest
that found nothing left to read, the file is read once in the background. The cache notes a
sound file, so that it is not read again. In a damaged one, a generation starts with the
first batch that goes back to a number already seen; its rows move above the highest number
before it, in every table. A later row goes only when an earlier generation holds the same
row in all but its number. The copy is read back whole, the next number is stored, then the
copy replaces the file. The former file stays beside it (`data.sql.before-repair`, a hard
link) until the new one was read back from the disk. The next start builds a new cache.

**Other devices.** A Mac that finds a replaced file forgets that device's former rows and
reads it from the start. The purges it had stay, under numbers no file gives, and a purge it
knows is not applied twice. Linux needs the same rule (lot metrics-linux). Windows builds
its image again when the file's identity changed or it shrank
(`_KLR_CacheLedgerStillValid`; tests `klr-reader-durable-cache` and `build-cut-tail`).

**Limits.**

- A volume without hard links (exFAT, some network folders) is never repaired: the refusal
  is logged at each start.
- A day counted once before and once after the version that added `utc_offset_min`, or in two
  time zones, stays counted twice. No row is lost.
- A purge that the repair numbers otherwise is new to a device that never had it: nothing to
  do. A device that had it passes over it.
- A sibling's file cut short by a synchronization tool leaves only the rows of its complete
  batches in the statistics until the whole file is back.
- Windows: a file rewritten in place (same file identity) and longer than what was read is
  taken for an append. Test to write there: read a ledger, rewrite the same file in place
  with other numbers and one more batch, refresh, and find every row once.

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
12. **Repair of the row numbers.** On a Mac whose log says « Typing ids restart at ledger
    byte… », keep a copy of the configuration folder, then start this version and wait for
    « The history file has one number per row again ». Expected: no lost or late key while it
    runs, a `data.sql.before-repair` that is gone a little later, then, after a restart, the
    old days and the recent ones in the statistics, each once.
13. **Repair interrupted.** Quit during « Repairing the history file… ». Expected: the next
    start does it again, and `data.sql` was never missing or empty.
14. **Repair and a second computer.** Let the repaired file synchronize. Expected: the same
    totals on the other computer, and its own counts of the day unchanged.
15. **Sound file.** On any other Mac, start this version. Expected: the file is read once in
    the background, without a pause while typing, and stays as it is.
16. **Purge question.** Open the purge of the statistics page. Expected: the question names
    the files already exported and the copies left in a former folder, and stays readable in
    a narrow window.
17. **Metrics off then on in a text field.** Expected: autocorrections are still noticed, and
    no accessibility error is logged at each change of field.

## Scores

Measured with `--check-equivalents`: the listed equivalents were played too. Paths are
under `{metrics}/src/macos`, or `{ergoptia.macos}/metrics/ui` for « ui ».

| Files                                                                          | Score | Mutants | Equivalents |
| ------------------------------------------------------------------------------ | ----- | ------: | ----------: |
| `engine/context_tracker.lua`                                                   | 100 % |   1,592 |         108 |
| `engine/journal/log_manager.lua`                                               | 100 % |   3,588 |         113 |
| `engine/reader/export.lua`                                                     | 100 % |   1,001 |          33 |
| `engine/journal/{id_restarts,id_repair,ledger_statements}.lua`                 | 100 % |     776 |          13 |
| `engine/journal/sqlite_writer.lua`                                             | 100 % |     987 |          14 |
| `engine/reader/sqlite_reader.lua`                                              | 100 % |   1,488 |          41 |
| `engine/system/watchers.lua`                                                   | 100 % |   1,065 |          46 |
| `engine/capture/physical_capture.lua`                                          | 100 % |   1,546 |         108 |
| `ui: metrics_typing/init.lua`                                                  | 100 % |   1,262 |          75 |
| `ui: metrics_apps/init.lua`                                                    | 100 % |   1,367 |          95 |
| `ui: wpm/widget.lua`                                                           | 100 % |     971 |          75 |
| `adapters/*.lua`                                                               | 100 % |   1,315 |          39 |
| `engine/journal/{ingest_trace,ledger_cursor,rotation,set_aside,timestamp}.lua` | 100 % |     962 |          16 |
| `engine/journal/purge_*.lua`                                                   | 100 % |   1,041 |          36 |
| `engine/privacy/*.lua`                                                         | 100 % |     713 |          13 |
| `engine/reader/{ledger_replay,rebuild_snapshot}.lua`                           | 100 % |     749 |          35 |
| `engine/aggregator/*.lua`                                                      | 100 % |     833 |           7 |
| `engine/perf/*.lua`                                                            | 100 % |     117 |           2 |
| `engine/{save_admission,session_machine,studio_snapshot,state_keys}.lua`       | 100 % |     127 |           3 |
| `engine/capture/`, the eleven other files                                      | 100 % |   2,168 |          65 |
| `engine/capture/physical_history_session.lua`                                  | 100 % |   1,550 |          73 |
| `ui: menu/*.lua`                                                               | 100 % |     708 |          11 |
| `ui: metrics_typing/{projection,snapshot}.lua`                                 | 100 % |     421 |           5 |
| `ui: wpm/{menubar,shared}.lua`                                                 | 100 % |     386 |          17 |
| `engine/init.lua`                                                              | 100 % |   2,427 |          69 |
| Total                                                                          | 100 % |  29,160 |        1112 |
