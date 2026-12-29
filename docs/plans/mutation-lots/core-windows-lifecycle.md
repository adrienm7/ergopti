# Mutation lot core-windows-lifecycle: handover

Branch `mutation/core-windows-lifecycle-fin`. Scope: `{ergoptia.windows}/core/lifecycle`, 25 files
that used to belong to the lot [core-windows](core-windows.md). Lane `windows`, configuration
`tools/mutation/modules/core-windows-lifecycle.mutation.json`, which no other lot shares.

## State on 29 December

**There is no official score yet.** Every file has a quick measure; the closing run, without a
limit and with every listed equivalent tried again, was started and stopped for a push, and is
to be resumed.

| File below `core/lifecycle`              | Mutants | Killed | Listed equivalent | Do not compile | Open in the quick measure |
| ---------------------------------------- | ------: | -----: | ----------------: | -------------: | ------------------------: |
| `driver_control.ahk`                     |      56 |     54 |                 2 |              0 |                         0 |
| `engine/boot.ahk`                        |      94 |     94 |                 0 |              0 |                         0 |
| `engine/boot_hotkey_window.ahk`          |      56 |     56 |                 0 |              0 |                         0 |
| `engine/bundle.ahk`                      |     496 |    475 |                18 |              0 |                         3 |
| `engine/bundle_receipt.ahk`              |     137 |    133 |                 4 |              0 |                         0 |
| `engine/dev_source.ahk`                  |     348 |    339 |                 9 |              0 |                         0 |
| `engine/driver_control.ahk`              |    1056 |   1029 |                27 |              0 |                         0 |
| `engine/legacy_exe_rename.ahk`           |     318 |    315 |                 3 |              0 |                         0 |
| `engine/lifecycle.ahk`                   |    1738 |   1705 |                33 |              0 |                         0 |
| `engine/master_gates.ahk`                |     416 |    404 |                12 |              0 |                         0 |
| `engine/reload/deferral.ahk`             |      63 |     59 |                 4 |              0 |                         0 |
| `engine/reload/handover.ahk`             |     202 |    199 |                 3 |              0 |                         0 |
| `engine/reload/prepared_files.ahk`       |     101 |    100 |                 0 |              1 |                         0 |
| `engine/reload/second_launch.ahk`        |     176 |    175 |                 1 |              0 |                         0 |
| `engine/reload/single_instance_gate.ahk` |      30 |     29 |                 0 |              0 |                         1 |
| `engine/reload/successor.ahk`            |     110 |    108 |                 2 |              0 |                         0 |
| `engine/reload/suspend_handoff.ahk`      |     304 |    297 |                 7 |              0 |                         0 |
| `engine/reload/take_over.ahk`            |     110 |    109 |                 1 |              0 |                         0 |
| `engine/reload/terminal_handoff.ahk`     |    1302 |   1253 |                40 |              6 |                         3 |
| `engine/shutdown/key_release.ahk`        |      93 |     93 |                 0 |              0 |                         0 |
| `engine/shutdown/quit_admission.ahk`     |     234 |    228 |                 6 |              0 |                         0 |
| `engine/shutdown/quit_confirmation.ahk`  |      84 |     83 |                 1 |              0 |                         0 |
| `engine/shutdown/uninstall.ahk`          |     409 |    396 |                12 |              0 |                         1 |
| `engine/transition.ahk`                  |     198 |    196 |                 2 |              0 |                         0 |
| `engine/value_check.ahk`                 |     521 |    515 |                 6 |              0 |                         0 |
| **Total**                                |    8652 |   8444 |               193 |              7 |                         8 |

The eight open mutants are settled one by one, but the closing run has yet to say so:

- `uninstall.ahk` line 158 and `terminal_handoff.ahk` line 816 are listed as equivalent since;
  a second reader tried to tell each apart and could not.
- `terminal_handoff.ahk` lines 38 and 39 are killed by the row « a driver that has just
  started » of `test_handoff_owners.ahk`, seen red with each of the two changes.
- `bundle.ahk` lines 69, 77 and 91 and `single_instance_gate.ahk` line 14 were not judged: the
  quick limit ran out before the tests that state these values, `test_bundle_stamps.ahk` and
  `first_calls_body.ahk`.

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

## Seen, not repaired

- The comment of `ReloadTerminalHandoffActive` says a record whose claim could not be rearmed does
  not count; one that has retired does.
- `meta/suite/test_require_state_pattern.ahk` is red here and on `dev`: `typed_sum.ahk` of the
  hotstrings holds a state at module level that no list names.

## Equivalents

195 entries, each naming one mutant. A second reader tried to refute the 48 mutants that broad
entries used to cover, and refuted 9: those have a test now, or left the list. The entries copied
from `core-windows.mutation.json` that already named one mutant were not read again.

## To try on a real Windows

- Make the dialog of a removal fail, then click « Uninstall » again: the question must come back.
- Make the question of a take-over fail during a boot: the next one must ask again.
- Four mutants of the bundle sweep concern linked folders, which Wine cannot tell apart.

## Traps

- Stop a run before its Wine processes: a runner that sees them die can take it for a kill.
- One file without `--quick` can take hours: a mutant that lives meets the whole suite.
- A test folder holds forty entries at most, and `unit/core/lifecycle/engine` is full: new tests
  go to its `reload`, `shutdown` and `steps` folders. Run `npm run gen` after adding a test
  file, for the site publishes their number.
