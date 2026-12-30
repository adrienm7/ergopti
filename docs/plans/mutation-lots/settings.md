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

The latest run of each part, with `--check-equivalents`, over the list of the repaired
tool (`mutation/tools-maintainer-mutation-fin`, the statements it used to leave out
included). The parts were judged one after the other up to `7492b8d349`; no source
changed after its part was judged:

| Part                           | Mutants | Killed | Timeout | Equivalent | Do not load | Survive | Reached by no Lua test |
| ------------------------------ | ------- | ------ | ------- | ---------- | ----------- | ------- | ---------------------- |
| Everything but the word engine | 37265   | 36657  | 42      | 560        | 6           | 0       | 0                      |
| The word engine (next section) | 6476    | 168    | 0       | 0          | 0           | 543     | 5765                   |
| Whole lot, 157 files           | 43741   | 36825  | 42      | 560        | 6           | 543     | 5765                   |

- Outside `_shared/dictionary/engine/words` the score is 100 %: each mutant is killed
  by a test or listed as equivalent with a reason of its own. `packed.lua`, the one
  file of `words` that stays in Lua, is in the first row.
- Each of the 560 equivalent entries names one mutant (`broad-equivalents.cjs` prints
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
- **The workers of the tool share one `/tmp`.** A test that names its scratch file from
  the clock, or with a fixed name, loses it to the same test in another worker; the
  failure counts as a kill, and a survivor stays hidden. Two were found this way.
  Every part whose tests could collide was judged again with a `TMPDIR` for each
  worker, set by a preload outside the repository; the tool should do it itself in `launch()` of `tools/mutation/lua-lane.cjs`. The tests of
  this lot now ask `tests.lua.core.scratch_path` for their names.
- A sort compares an element with itself: `<` turned into `<=` in a comparator is
  never equivalent on the ground that two keys never match.

## Product work left

- `picker.lua` of the apps package: the `app_picker.no_app_excluded` row can never
  show, because the "add another app" row is always inserted first.
- `program_binding_transaction` has a latent weakness that no current caller
  reaches.
- The TOML decoder and `record_scanner.lua` disagree on a broken line: after
  `junk {`, the scanner no longer sees the next `[header]`, the decoder skips the
  line.
- Dead code left in place: `macos/onboarding/ui/init.lua` lines 1322 to 1331 and
  the second assignment of `factory_reset_journal.lua` lines 229 to 232.
- Linux `word_downloads.lua`: when the end of a download cannot be followed, nobody
  is told, and no other language downloads before the next start.
- A folder of words emptied but not removable keeps its former name in
  `paths.toml` until a later start, on the three systems.
