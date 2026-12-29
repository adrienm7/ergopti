# Mutation lot metrics-macos

Branch `mutation/metrics-macos-fin`. Scope: `packages/services/metrics/src/macos`
(except `adapters/clipboard_telemetry.lua`, measured elsewhere) and
`apps/ergoptia/src/macos/metrics/ui`. Lane `macos`, configuration
`tools/mutation/modules/metrics-macos.mutation.json`.

Run one file or one group at a time, so that each report is kept:

```bash
node tools/mutation/run.cjs tools/mutation/modules/metrics-macos.mutation.json \
  --workers=4 --check-equivalents --file=<source> --report=<json outside the checkout>
```

## State

The last measure of the whole lot, from nothing and with `--check-equivalents`, is under way
since 29 December, 17:40 in Paris, on `0c36dd1081`, group by group. The table at the end
holds what it has shown so far. A file absent from it was at 100 %, or had only listed
equivalents left, in the runs of the same day made before the last tests.

- Every survivor of 27 December was killed by a test or listed with its own reason, one
  change at a time; `broad-equivalents.cjs` lists nothing. A second reader tried to refute
  every reason: the refuted ones became tests.
- `metrics-macos.survivors.tsv` is the list of 27 December. It is no longer open work; it goes
  away with the end of this measure.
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

Measured from nothing on `0c36dd1081`, equivalents played too:

| File                                             | Score          |
| ------------------------------------------------ | -------------- |
| `{metrics}/src/macos/engine/context_tracker.lua` | 100 % of 1,588 |
