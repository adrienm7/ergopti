# Mutation lot settings: handover

Branch `mutation/settings-fin`. Scope: `{settings,onboarding,dictionary,apps}` of the
shared tree and of the Linux and macOS drivers (not the Encryptor), and the Lua of
the i18n, dictionary and apps packages. Windows belongs to another lot. Lanes
`linux` and `macos`, configuration `tools/mutation/modules/settings.mutation.json`.

## Exact command

```sh
node tools/mutation/run.cjs tools/mutation/modules/settings.mutation.json \
  --file='<glob>' --workers=4 --check-equivalents --report=<report.json>
```

One run per file for `_shared/settings` and `macos/settings`, one per folder for the
rest: `linux/settings/**`, `{linux,macos,_shared}/{onboarding,apps,dictionary}/**`
and `packages/services/i18n/src/**`. A package file and its mounted driver copy are
one mutant, judged once.

## State on 30 December: finished

The latest verdict of each mutant, with `--check-equivalents`, over the list of the repaired
tool (the statements it used to leave out included):

| Part                           | Mutants | Killed | Timeout | Equivalent | Do not load | Survive | Reached by no Lua test |
| ------------------------------ | ------- | ------ | ------- | ---------- | ----------- | ------- | ---------------------- |
| Everything but the word engine | 37229   | 36643  | 38      | 542        | 6           | 0       | 0                      |
| The word engine (next section) | 6476    | 168    | 0       | 0          | 0           | 543     | 5765                   |
| Whole lot, 157 files           | 43705   | 36811  | 38      | 542        | 6           | 543     | 5765                   |

The verdicts come from two measures:

1. **The full measure**, part after part up to `7492b8d349`, with the tool of
   `mutation/tools-maintainer-mutation-fin` as it was and a temporary folder for each
   worker set by hand. It gives every verdict that the second one did not judge.
2. **The second measure**, at `a930ce93fc`, with the tool that gives each run its own
   temporary folder and replays every kill (`8dbb0e5f16`). It judged again:
   - every mutant of the six files whose source or tests changed since the first one:
     `migrate.lua`, `unused_keys.lua`, `program_binding_transaction.lua`, `picker.lua`,
     `onboarding/ui/init.lua` and `factory_reset_journal.lua` (7222 mutants);
   - the 840 mutants whose recorded killer was one of the 22 test files that shared a
     scratch name, or that a time limit had closed: 809 killed, 31 timeouts, no false kill.

The second measure found five survivors in `migrate.lua`: the repair of the record scanner
had taken away the only document that reached two guards. Two new tests reach them
through the disagreements listed under "Product work left", and kill the five on both
lanes; these five were judged by hand, against the boot tests, after the measure.

- Outside `_shared/dictionary/engine/words` the score is 100 %: each mutant is killed
  by a test or listed as equivalent with a reason of its own. `packed.lua`, the one
  file of `words` that stays in Lua, is in the first row.
- Each of the 542 equivalent entries names one mutant (`broad-equivalents.cjs` prints
  nothing), a second reader tried to refute every entry added or split, and no test
  of the two suites kills one.
- The generated data tables and the Encryptor are not in these figures.

## The word engine

`_shared/dictionary/engine/words` came with the phones' word engine and had never
been measured. Under the decision of 27 December (`TODO.md`, Shared Rust core), an
engine that moves to the Rust core stops chasing its last survivors, so these files
are measured and left:

| Files                                          | Mutants | Killed | Survive | Reached by no Lua test |
| ---------------------------------------------- | ------- | ------ | ------- | ---------------------- |
| `words/data/inflate.lua`                       | 711     | 168    | 543     | 0                      |
| the 22 other files of `words` but `packed.lua` | 5765    | 0      | 0       | 5765                   |

The figures do not say the engine is untested: `test-word-context.cjs` and
`test-word-engine-host.cjs` replay the phones' cases through it on Lua 5.4 and
LuaJIT, and hold `inflate.lua` to zlib. The mutation lanes only run the two Lua
suites, which do not see those checks. `settings.survivors.tsv` lists the survivors
of `inflate.lua`; every mutant of the other files is open.

## Traps

- An equivalence matches on file, source line, original, replacement and
  occurrence: an entry goes stale when its line is rewritten.
- `apps` and `dictionary` driver folders are mounts of the packages: edit the
  package, then `npm run gen`.
- New Linux tests are listed in `tests/manifests/*.lua`; the macOS runner finds
  its tests itself. New test files need `npm run record:check-scans`, `npm run gen`,
  and must respect the folder bound.
- Any committed `.json`, `.toml` or `.tsv` makes the tool measure the coverage of
  every test again (75 minutes on 4 cores). Give the tool a copy of the
  configuration outside the checkout while entries are being written.
- A Windows AHK run can leave `.ergopti_native_retirement_child_*.ahk` in
  `apps/ergoptia/src/windows/tests`; `check-scans` then fails. Delete them.
- The verdict cache is not pushed.
- **A scratch file named from the clock, or with a fixed name,** is lost to the same test
  in another worker, and the failure counts as a kill. The tool now gives each run its
  own temporary folder and replays every kill; the tests of this lot ask
  `tests.lua.core.scratch_path` for their names.
- A repair can take the last input away from a guard elsewhere: judge again the files
  that read the repaired one, not the repaired file alone.
- A sort compares an element with itself: `<` turned into `<=` in a comparator is
  never equivalent on the ground that two keys never match.

## Product work left

- Linux `word_downloads.lua`: when the end of a download cannot be followed, nobody
  is told, and no other language downloads before the next start.
- A folder of words emptied but not removable keeps its former name in
  `paths.toml` until a later start, on the three systems.
- `record_scanner.lua` (macOS, Linux) and the TOML decoder still read two texts apart.
  After `[["a"]]`, a quoted array header, the scanner takes a record of `[a.b]` for one it
  can rewrite, though the decoder holds it inside the array. After `x = a[`, a bare value
  with an open bracket, it waits for the bracket to close and files the later keys under
  the wrong section. Once both are repaired, the two tests above lose their document:
  judge `migrate.lua` again.
