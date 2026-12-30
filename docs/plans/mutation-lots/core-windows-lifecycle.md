# Mutation lot core-windows-lifecycle: handover

Branch `mutation/core-windows-lifecycle-fin`. Scope: `{ergoptia.windows}/core/lifecycle`, 25 files
that used to belong to the lot [core-windows](core-windows.md). Lane `windows`, configuration
`tools/mutation/modules/core-windows-lifecycle.mutation.json`, which no other lot shares.

## State on 30 December: closed

**Score: 100.00 %, 8711 mutants out of 8711**, with nothing left alive or unjudged. The closing run
below gave it, without a limit, and judged every listed equivalent with every test that can reach it.
A test that Wine cannot pass even without a change judges nothing; the run names each of them.
The list is the one of the repaired mutant lister, for every file of the lot.

| File below `core/lifecycle`              | Mutants | Killed by a red test | Killed by a time limit | Equivalent | Do not compile |
| ---------------------------------------- | ------: | -------------------: | ---------------------: | ---------: | -------------: |
| `driver_control.ahk`                     |      56 |                   54 |                      0 |          2 |              0 |
| `engine/boot.ahk`                        |      94 |                   94 |                      0 |          0 |              0 |
| `engine/boot_hotkey_window.ahk`          |      57 |                   57 |                      0 |          0 |              0 |
| `engine/bundle.ahk`                      |     500 |                  482 |                      0 |         18 |              0 |
| `engine/bundle_receipt.ahk`              |     139 |                  135 |                      0 |          4 |              0 |
| `engine/dev_source.ahk`                  |     351 |                  342 |                      0 |          9 |              0 |
| `engine/driver_control.ahk`              |    1058 |                 1030 |                      0 |         28 |              0 |
| `engine/legacy_exe_rename.ahk`           |     323 |                  320 |                      0 |          3 |              0 |
| `engine/lifecycle.ahk`                   |    1744 |                 1711 |                      0 |         33 |              0 |
| `engine/master_gates.ahk`                |     418 |                  406 |                      0 |         12 |              0 |
| `engine/reload/deferral.ahk`             |      63 |                   59 |                      0 |          4 |              0 |
| `engine/reload/handover.ahk`             |     205 |                  201 |                      1 |          3 |              0 |
| `engine/reload/prepared_files.ahk`       |     101 |                  100 |                      0 |          0 |              1 |
| `engine/reload/second_launch.ahk`        |     177 |                  173 |                      3 |          1 |              0 |
| `engine/reload/single_instance_gate.ahk` |      33 |                   33 |                      0 |          0 |              0 |
| `engine/reload/successor.ahk`            |     110 |                  108 |                      0 |          2 |              0 |
| `engine/reload/suspend_handoff.ahk`      |     307 |                  300 |                      0 |          7 |              0 |
| `engine/reload/take_over.ahk`            |     112 |                  110 |                      1 |          1 |              0 |
| `engine/reload/terminal_handoff.ahk`     |    1306 |                 1259 |                      0 |         41 |              6 |
| `engine/shutdown/key_release.ahk`        |      95 |                   95 |                      0 |          0 |              0 |
| `engine/shutdown/quit_admission.ahk`     |     236 |                  230 |                      0 |          6 |              0 |
| `engine/shutdown/quit_confirmation.ahk`  |      86 |                   82 |                      3 |          1 |              0 |
| `engine/shutdown/uninstall.ahk`          |     410 |                  393 |                      4 |         13 |              0 |
| `engine/transition.ahk`                  |     200 |                  198 |                      0 |          2 |              0 |
| `engine/value_check.ahk`                 |     530 |                  523 |                      1 |          6 |              0 |
| **Total**                                |    8711 |                 8495 |                     13 |        196 |              7 |

The run took several stretches, each going on from the verdicts the former ones had kept in
`.mutation-cache/`. The last one kept 8710 of them.

## Commands

The quick measure, file by file:

    node tools/mutation/run.cjs tools/mutation/modules/core-windows-lifecycle.mutation.json \
      --quick --mutant-budget=60 --file=<one file> --report=<outside the checkout>.json

The closing run, which gives the score and resumes from `.mutation-cache/`:

    node tools/mutation/run.cjs tools/mutation/modules/core-windows-lifecycle.mutation.json \
      --check-equivalents --report=<outside the checkout>.json

## Faults repaired

Each has a test that was red before the repair.

- `shutdown/uninstall.ahk`: when the question of a removal raised, the removal stayed pending and
  every later click on « Uninstall » did nothing until the driver was restarted.
- `reload/take_over.ahk`: when the question of a take-over raised, the boot stayed « taking » and
  never asked again.

macOS and Linux do not have the first one: they note a removal only after its questions, or keep
nothing between two clicks. Taking over a running copy exists on Windows only.

## Gap in the tests, now closed

No test noticed a resume that starts keep-awake for someone who never had it on. The driver was right;
`test_lifecycle_pause.ahk` now says so.

## Seen, not repaired

- The comment of `ReloadTerminalHandoffActive` says a record whose claim could not be rearmed does
  not count; one that has retired does.

## Equivalents

196 entries, each naming one mutant; `broad-equivalents.cjs` lists nothing. A second reader tried to
refute the 48 mutants that broad entries used to cover and refuted 9: those have a test now, or left
the list. The entries written since had a second reader too. Those copied from
`core-windows.mutation.json` that already named one mutant were judged by every test, but not read
again.

Four entries hold under Wine only: the sweep of `bundle.ahk` around linked folders (lines 374 and
375). Wine never reports a folder as a link; on Windows, `test_bundle_workspace_sweep.ahk` is there to
kill them.

## To try on a real Windows

- Make the dialog of a removal fail, then click « Uninstall » again: the question must come back.
- Make the question of a take-over fail during a boot: the next one must ask again.
- Run `test_bundle_workspace_sweep.ahk` with each of the four changes above: it must turn red.

## Traps

- Stop a run before its Wine processes: a runner that sees them die can take it for a kill.
- One file without `--quick` can take hours: a mutant that lives meets the whole suite.
- A test folder holds forty entries at most, and `unit/core/lifecycle/engine` is full: new tests
  go to its `reload`, `shutdown` and `steps` folders. Run `npm run gen` after adding a test
  file, for the site publishes their number.
- A busy host can give a false kill, even a confirmed one. A test of `test_successor_quiescence.ahk`
  that starts a child under a deadline once « killed » line 334 of `terminal_handoff.ahk`, which is
  equivalent: the file passed eight times out of eight with the change, and `Critical("")` does what
  `Critical("On")` does. That verdict was removed from the cache and judged again.
- A stretch ends with the process that runs it, and a mutant it was judging starts again from zero:
  give the slowest file a run of its own with `--file`.
