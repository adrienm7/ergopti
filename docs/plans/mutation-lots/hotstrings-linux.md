# Mutation lot hotstrings-linux: handover

Scope: the hotstrings of Linux. Lane `linux`, three configurations in
`tools/mutation/modules/`: `hotstrings-linux` (engine and adapters),
`hotstrings-linux-ui` (windows and menu), `hotstrings-linux-daemon` (daemon entry).

## Command

```sh
node tools/mutation/run.cjs tools/mutation/modules/hotstrings-linux.mutation.json \
  --workers=3 --file='<source>' --report=<report outside the checkout>
```

Run the engine on a clean checkout: a test file absent from the manifest makes the
runner refuse everything, and the tool then says that no test reaches the code. Menu
suites take many minutes.

## Last pass (30 December, branch `mutation/last-hotstrings-lua-fin`)

- **The statements the tool used to miss:** 84 new mutants (26 in the engine, 40 in the daemon entry, 18 in the windows): 81
  killed, 3 equivalent (the end of a quit in the daemon entry). Killing them found one bug, fixed: a delay migration that `config.toml` refused was announced as
  done.
- **Broad equivalents:** none is left. They stood for 422 mutants: 224 in `hotstrings-linux`, 130 in the daemon entry, 68 in
  the windows. Each survivor now has its own entry and reason, and a second reader tried to refute every one.
- **The daemon entry, never judged before, measured whole:** 4,314 mutants. 57 survived beside the entries above: 37 killed since,
  20 equivalent. The survivor of old line 4362 (`if hook_down then`) is one of these: a running hook has nothing to poll.
- **The windows, never judged before, measured whole:** 4,818 mutants. 11 survived beside the entries above: 5 killed since,
  6 equivalent. Nothing had checked that a save from the editor keeps the comments the user wrote in the personal file.
- **Three configurations had stopped selecting the tests that moved to the package** (`hotstrings-linux` 264 test files, the
  editor's own in `hotstrings-linux-ui`, all of them in `hotstrings-common`), and the daemon's missed the two package tests
  that boot it. Repaired.
- **A blind spot of the tool, not repaired here:** `readCoverage` (`tools/mutation/lua-lane.cjs`) drops the lines a child process
  runs through a link outside the sandbox, so `test_daemon_boot_entry.lua` is not played on the first 215 lines of the entry.
  In the first quarter of the daemon's run, 26 mutants it kills showed as survivors; the rest was run with that test added.
- `hotstrings-linux` itself was not measured again as a whole: only its new mutants and its broad entries were.

## State

- Engine and adapters: 41 files, 12,502 mutants, 38 files at 100 %, seven survivors in
  `config.lua` (5), `device_finder.lua` (1) and `loader.lua` (1). They were killed or
  listed since, without a new run. The reports come from successive commits.
- The equivalents of the injector's second half and of the windows were judged by reading:
  run `--check-equivalents` on them.
- `origin/mutation/hotstrings-linux` may hold a few commits `dev` does not have, after
  `1361c66491`: take them first.

## Left to do

- Two extensions that supply one built-in section: `route_bound_sources` calls
  `bound_source` unguarded.
- An expired winner must silence the reminder and the dictionary; typography stays.
- `keep_drafts` raises on `{"drafts":[3]}`.
- « Restore recommended » with sections of a pack: the macOS test and the Windows case are
  missing. Windows: a category `ext:pack:rolls` with a section `one`; after « restore
  recommended » on hotstrings, `config.toml` holds `hotstrings.groups."ext:pack:rolls"` and
  `hotstrings.modules."ext:pack:rolls".one`, both true.
- macOS: the pause of the tooltip and the rollback of a consumed delimiter were not checked.
- `Prefix.build` with a phone number that is not UTF-8 gives a trigger that is the magic key
  alone. Whether a user can reach it is unknown.
