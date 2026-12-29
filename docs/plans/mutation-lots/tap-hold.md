# Mutation lot tap-hold: handover

Branch `mutation/tap-hold`, from `origin/dev` with 94b0bf23eb merged. Scope: the
Lua of `packages/features/tap-hold/src` (`common`, `linux`, `macos`). Lanes
`linux` and `macos`, configuration
`tools/mutation/modules/tap-hold.mutation.json`.

## The work of 27 December

Branch `mutation/tap-hold-end`, 09:35 (Paris), stopped there because the quota ran out. It replaces the numbers below for the files it names. They come from quick
loops that ran each mutant against the few tests aimed at the file; **the official run has not confirmed them yet**.

| File (under `src/`)                                         | Open / mutants | Note                                                    |
| ----------------------------------------------------------- | -------------: | ------------------------------------------------------- |
| `linux/engine/engine.lua`                                   |       0 / 2167 | 25 listed as equivalents                                |
| `linux/engine/manager.lua`                                  |       0 / 1620 | 26 listed as equivalents                                |
| `linux/engine/writer.lua`, `loader.lua`                     |       0 / 1573 | the survivors are killed or proven equivalent           |
| `linux/engine/dance_keys.lua`, `scope.lua`, `key_table.lua` |       0 / 1057 | the survivors are killed or proven equivalent           |
| `macos/engine/file.lua`                                     |        0 / 417 | 18 equivalents; its confirming loop stopped at 140      |
| `macos/engine/home_row_rules.lua`                           |        0 / 457 | 18 listed as equivalents                                |
| `macos/engine/home_row_events.lua`                          |         0 / 77 | all killed                                              |
| `macos/engine/home_row_waiting.lua`                         |        3 / 313 | line 224, bug 1 below; no full loop on the final source |
| `macos/engine/home_row_keys.lua`, `keyboards_apart.lua`     |   not measured | tests published for lines 39 and 45                     |
| `macos/engine/deployed_tap.lua`                             |   not measured |                                                         |

The broad entries of the list were judged place by place: six also named mutants the tests kill. Each now names the
equivalent places only.

Bugs fixed, each in its own commit with a test seen red first:

- Linux: a tap-hold file spelled inline was stamped as migrated with an earlier build's delay still in it.
- Linux: a layer key did not repeat when another keyboard held the same key.
- macOS: two letters of one hand rolled slowly lost the first. Fifteen such rolls joined the shared corpus, green on the
  three systems; not tried on a real Mac. One case stays different there, with its `macos` answer.
- Linux: each reload kept 50 to 170 KB. The fix rests on the lot `keyboard-linux`, so it is on the branch
  `mutation/keyboard-linux-after`, not on this one.

### The work of 29 December

The maintainer's answer: on macOS, repair the modifier that stays on and the letter typed late; every other difference
waits for the Rust core. A lock or a sleep releases the modifier a home row key holds.

- **Fixed, macOS, rule of the opposite hand off:** about one overlap in 160 left a modifier for the next letters, or
  typed an old letter late. The release that leaves no home row key down, of either hand, now clears what is left
  (`all_up` in `home_row_waiting.lua`). Over 6,000 random strikes: none left, no right answer lost. With the rule on (the
  default) neither was ever seen. Two cases joined the shared corpus.
- **Fixed, macOS, a letter lost:** a one-shot armed on the layer while a home row key was down lost its number at that
  key's release and stayed marked as armed; its next tap made the number negative and the next letter vanished. The
  release keeps the armed one-shots, as the shared machine does. In about one random strike in 15,000 with the layer, a
  roll still forgets the one-shot, and no letter with it.
- **Fixed, the three systems:** a lock or a sleep releases the modifier (`on_session_left`, `HomeRowOnSessionEnd`,
  `let_go`). On macOS, only what the rules keep as a number and the armed one-shots: a modifier Karabiner holds as a key
  goes up with the finger, for it has no command to release one.
- **Left to Rust:** with the rule on, keys held more than 200 ms each and overlapping make shortcuts
  (`+s 300 +d 300 +f 20 -s 20 -d 20 -f` gives Shift+S, Shift+D, Shift+F) or lose a letter (`+j 250 +l 250 -j 80 -l`,
  about 1 % of such random strikes). None of 10,000 strikes under 130 ms loses one. Times are in milliseconds since the
  event before; `+` presses, `-` releases.
- **To try on real machines:** hold a home row modifier, lock, let go, then type the password; the same through a sleep.

### How to resume

1. Merge `dev`, once `keyboard-linux` and `mutation/keyboard-linux-after` are on it. `linux/engine/engine.lua` then has
   exactly its 1,800 lines allowed, and the leak fix changes lines of `manager.lua` the list of equivalents may name.
2. Run the whole lot with `--check-equivalents`: nothing below is official before that.

### Where the macOS home row still differs

Compared with the machine Linux and Windows share, over 31,989 sequences of two to four keys. They are enumerated, many
of them slow overlaps: the counts say nothing of how often a user types them. None was right before this work. The rules
are at 2,957,844 bytes of the 3,000,000 allowed, so they were left as they are: **for Adrien to decide** whether a kind
deserves its own work.

| Kind, rule of the opposite hand on (the default) | Sequences | Example, then what the others type |
| ------------------------------------------------ | --------: | ---------------------------------- |
| A shortcut too many, every key is there          |     3,123 | `d s Shift+j`, then `d s j`        |
| A shortcut in place of letters                   |     1,758 | `Shift+Alt+j`, then `s d j`        |
| Different shortcuts                              |       727 | `Shift+j`, then `Shift+Alt+j`      |
| Letters in place of a shortcut                   |       621 | `s j`, then `Alt+j`                |
| A letter lost                                    |       218 | `d f`, then `s d f`                |
| A letter too many                                |         4 | `s a f j`, then `s a f`            |

With the rule off, 13,708 sequences differ, 472 of them losing a letter. Struck twice, a letter can be lost too: `+f 20 +s 220 -f +f -f -s` types
nothing, where the others type `f s f`.

## Command

```sh
node tools/mutation/run.cjs tools/mutation/modules/tap-hold.mutation.json --workers=2
node tools/mutation/run.cjs tools/mutation/modules/tap-hold.mutation.json --workers=2 --file='**/linux/engine/loader.lua'
```

## State

- 30 of 43 files have no open survivor on their last run; 1 never measured.
- 1955 survivors open on the measured files. Figures of the rows marked as
  older runs are upper bounds: the later tests were not re-run through the tool.
- `tap-hold.survivors.tsv` lists every survivor of each file's last run:
  `survived` (open on the current source and tests), `older-run` (open, but the
  source or the tests changed since), `equivalent-recorded` (proof in the
  configuration).
- The last re-run of `linux/engine/loader.lua` was stopped before its end.

## Scores

| File (under `src/`)                     | Score at its last run | Open survivors | Measure                                                                           |
| --------------------------------------- | --------------------- | -------------- | --------------------------------------------------------------------------------- |
| `common/engine/combination_labels.lua`  | 100.00 % of 80        | 0              | current run                                                                       |
| `common/engine/copy_check.lua`          | 96.79 % of 249        | 0              | current run                                                                       |
| `common/engine/hold_options.lua`        | 100.00 % of 275       | 0              | current run                                                                       |
| `common/engine/home_row.lua`            | 100.00 % of 511       | 0              | current run                                                                       |
| `common/engine/home_row_editor.lua`     | 97.89 % of 142        | 0              | current run                                                                       |
| `common/engine/home_row_settings.lua`   | 98.36 % of 183        | 0              | current run                                                                       |
| `common/engine/key_catalog.lua`         | 100.00 % of 303       | 0              | current run                                                                       |
| `common/engine/key_combinations.lua`    | 100.00 % of 474       | 0              | current run                                                                       |
| `common/engine/keyboards.lua`           | 100.00 % of 186       | 0              | current run                                                                       |
| `common/engine/keyboards_editor.lua`    | 100.00 % of 264       | 0              | current run                                                                       |
| `common/engine/lone_tap.lua`            | 100.00 % of 23        | 0              | current run                                                                       |
| `common/engine/migrate.lua`             | 100.00 % of 386       | 0              | current run                                                                       |
| `common/engine/one_shot_shift_core.lua` | 100.00 % of 22        | 0              | current run                                                                       |
| `common/engine/one_shot_timeout.lua`    | 100.00 % of 33        | 0              | current run                                                                       |
| `common/engine/shared_file.lua`         | 100.00 % of 1112      | 0              | current run                                                                       |
| `common/engine/tap_dance.lua`           | 100.00 % of 365       | 0              | current run                                                                       |
| `common/engine/tap_dance_fields.lua`    | 100.00 % of 160       | 0              | current run                                                                       |
| `common/engine/tap_dance_notice.lua`    | 100.00 % of 30        | 0              | current run                                                                       |
| `common/engine/unknown_hold_notice.lua` | 100.00 % of 23        | 0              | current run                                                                       |
| `linux/engine/catalog_check.lua`        | 100.00 % of 42        | 0              | current run                                                                       |
| `linux/engine/dance_config.lua`         | 93.59 % of 78         | 0              | current run                                                                       |
| `linux/engine/dance_keys.lua`           | 97.77 % of 404        | 3              | current run                                                                       |
| `linux/engine/engine.lua`               | 64.67 % of 2165       | 765            | run before most engine tests; far out of date                                     |
| `linux/engine/home_row_keys.lua`        | 100.00 % of 16        | 0              | current run                                                                       |
| `linux/engine/key_table.lua`            | 97.23 % of 325        | 1              | current run                                                                       |
| `linux/engine/keyboards_apart.lua`      | 99.39 % of 164        | 0              | current run                                                                       |
| `linux/engine/loader.lua`               | 93.63 % of 471        | 30             | run before the later loader report tests                                          |
| `linux/engine/manager.lua`              | 69.94 % of 1886       | 567            | run before five later test files                                                  |
| `linux/engine/migration.lua`            | 100.00 % of 14        | 0              | current run                                                                       |
| `linux/engine/release_partners.lua`     | 100.00 % of 20        | 0              | current run                                                                       |
| `linux/engine/scope.lua`                | 99.39 % of 328        | 1              | current run                                                                       |
| `linux/engine/shapes.lua`               | 100.00 % of 18        | 0              | current run                                                                       |
| `linux/engine/writer.lua`               | 78.04 % of 1102       | 242            | run before the writer outcome tests                                               |
| `linux/engine/writer_start.lua`         | 100.00 % of 1         | 0              | current run                                                                       |
| `macos/engine/dance_notices.lua`        | 100.00 % of 29        | 0              | current run                                                                       |
| `macos/engine/deployed_tap.lua`         | 87.50 % of 9          | 0              | current run                                                                       |
| `macos/engine/file.lua`                 | 65.23 % of 417        | 145            | run before the file outcome tests                                                 |
| `macos/engine/home_row_events.lua`      | 94.81 % of 77         | 4              | run before later generator tests                                                  |
| `macos/engine/home_row_keys.lua`        | 97.56 % of 41         | 1              | current run                                                                       |
| `macos/engine/home_row_rules.lua`       | 63.96 % of 541        | 195            | run before the four macOS fixes and the split: line numbers are of the old source |
| `macos/engine/home_row_waiting.lua`     | -                     | -              | not measured (split off home_row_rules)                                           |
| `macos/engine/keyboards_apart.lua`      | 99.24 % of 132        | 1              | current run                                                                       |
| `macos/engine/one_shot_shift.lua`       | 100.00 % of 122       | 0              | current run                                                                       |

## Behavior fixed, as the user saw it

- Tap dance, all systems: a second press just past the delay lost the first tap.
- macOS home row, opposite hand rule off: holding a modifier key and tapping
  another home key of the same hand typed nothing.
- macOS home row, default rule: four letters rolled on one hand came out in the
  wrong order (A6).
- macOS, rule off: a modifier let go before its key lost the shortcut (C1).
- macOS, rule off: three or four fingers rolled off typed letters instead of the
  shortcut (A1 to A4).

Each has a corpus case or a test. For the macOS ones the Windows port already
behaved (checked under Wine).

## Decisions taken

- A1 to A4, A6 and C1: repaired on macOS.
- A5 (a third key under a waiting letter makes all three letters), B1 and B2 (of
  two layer one-shots held together only the last arms): kept as known macOS
  limits, with their `macos` cases in the home row corpus and the memory entry
  `project-home-row-macos-holds-one-key-under`.
- No shipped check leaves the code because no test reaches it.

## Scenarios played

- Release while a decision waits, two holds overlapping, a clock running after
  the release: tests on Linux, and the generated rules on macOS.
- A keyboard removed with a key down: the Linux keyboard hook releases what the
  departed source held (its own multi-source tests); not a tap-hold module.
- Lock or sleep during a hold: tests on the three systems, never a real suspend.

## Traps

- `src/` is mounted into both drivers: edit the package, then `npm run gen`.
- New Linux tests go in `tests/manifests/tap_hold.lua`; `test_manifest.lua` is
  at its line limit.
- The site generators count tracked files: `git add` a new test before
  `npm run gen`, then commit the two JSON files.
- The tap-hold fixture's preset drops a key delay equal to a retired default
  (0.35 s is one): use another value in a test.
- Run a red check in a throwaway worktree: an uncommitted red corpus case in the
  tree of a measure makes that file "red without any mutant".
- A large Linux file takes hours (`manager.lua`: about 2 h 30 for 1886 mutants
  on two workers); the verdict cache lets a rerun carry on.
- Two Linux end-to-end runs at once fail on the single instance lock: give each
  gate run its own `XDG_RUNTIME_DIR`.

## Work left

- Measure `macos/engine/home_row_waiting.lua`; re-run every row marked older.
- Kill or record the survivors, `linux/engine/engine.lua`, `manager.lua`,
  `writer.lua` and `macos/engine/file.lua` first. Much of the manager's rest is
  the equality chains of its capture and publication guards.
- Product: arming both layer one-shots on macOS (B1, B2) if the limit is ever
  lifted.
