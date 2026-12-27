# Mutation lot: gestures-linux

Touchpad and mouse gestures. Branch `mutation/gestures-linux`. Tests: linux. Rules: [README.md](README.md).

## Progress (branch `mutation/gestures-linux-tests`)

Updated on 2026-12-27 at 04:05 Paris. All tests are written, committed and pushed. The measurement
runs file by file; no equivalent is recorded yet.

| File                                    |    Score | Alive |
| --------------------------------------- | -------: | ----: |
| `linux/engine/absolute_motion.lua`      |  88.89 % |     3 |
| `linux/engine/program_owner.lua`        |  93.10 % |     2 |
| `linux/adapters/pointer_actions.lua`    | 100.00 % |     0 |
| `linux/engine/terminal_chords.lua`      | 100.00 % |     0 |
| `linux/engine/neutral_modifiers.lua`    | 100.00 % |     0 |
| `linux/engine/binding_source.lua`       | 100.00 % |     0 |
| `linux/engine/slot_report.lua`          | 100.00 % |     0 |
| `linux/engine/scope.lua`                |  97.66 % |     3 |
| `linux/engine/incremental_tracker.lua`  |  94.44 % |     9 |
| `linux/engine/pointer_spotlight.lua`    |  99.07 % |     1 |
| `linux/adapters/pointer_warp.lua`       |  98.21 % |     2 |
| `linux/adapters/window_placement.lua`   |  96.08 % |     8 |
| `linux/gestures/ui/conflicts.lua`       |  95.51 % |     8 |
| `linux/gestures/ui/menu/gestures.lua`   |  96.67 % |    10 |
| `linux/engine/click_hold.lua`           |  95.90 % |    13 |
| `linux/engine/tap_detector.lua`         |  98.11 % |     6 |
| `linux/adapters/touchpad_finder.lua`    |  91.47 % |    39 |
| `linux/adapters/workspace_switcher.lua` |  99.14 % |     4 |

`manager.lua`, measured in full on 2026-12-27 at 07:25 Paris: **95.0 %**, 3,442 killed, 182 alive (5
timeouts count as killed). The survivors are being turned into tests or refuted equivalents.

The survivors of the 20 other files are read: 135 are equivalents, in the configuration with their
reasons, after an attempt to refute each (six were refuted and got a test). Not yet checked with
`--check-equivalents`.

A faster measure: `node -r <absolute path>/nearest-killers.cjs tools/mutation/run.cjs <options>`
(the script is at the root of the `coordination` branch).

Two things the tool gets wrong on this lot:

- 11 « survivors » of `combo_emitter.lua` (the key codes of its table, lines 174-189) are killed by
  `test_combo_keymap_emitting.lua` when applied by hand. LuaJIT builds a constant table in one
  instruction, so those lines have no coverage and the test is not chosen. They are not listed as
  equivalent. The case « every key name presses the key of that name » of that file kills each of them; the
  session that repairs the tool has the case.
- A measuring checkout whose test manifest does not match its test files reported 100 % on
  `manager.lua`, with equivalents killed: that result was thrown away.

`manager.lua` is measured first with the gesture tests alone (a copy of the configuration outside the
checkout); a « killed » stands, the survivors are judged again with the full list.

To resume, file by file (verdicts stay in `.mutation-cache`):

```bash
node tools/mutation/run.cjs tools/mutation/modules/gestures-linux.mutation.json --file=<path>
```

Bugs found and fixed, each with a test:

- Linux: the desktop overlap warning opened as soon as a typed-parameter dialog opened, even when
  canceled (macOS already waits for the commit; Windows has no such warning).
- Linux: the portal candidate of a region screenshot lost its own `%s` to the destination path.

To do: record the equivalents in the configuration with their reasons, then measure and close:

```bash
node tools/mutation/run.cjs tools/mutation/modules/gestures-linux.mutation.json --check-equivalents
```

New tests are registered in `apps/ergoptia/src/linux/tests/manifests/gestures.lua`.

## Work to do

Measured on 2026-12-26: **65.2 %** over a sample of 1000 mutants out of 7995
(`--shard=1/8`, Linux lane, the whole shard judged).

Read the scores as estimates, biased low: the run left out test files that take
more than 20 s under the coverage hook and the slow folders the configuration
excludes (`!` patterns), so a survivor may be killed by one of those. A few tests
are red without any mutant on the measuring host and were left out.

The last column counts, over **all** mutants of the file, those on a line no
selected test executes (a multi-line statement can inflate it).

| File                                                                     | Mutants | Judged | Killed | Survivors | No test (judged) | Mutants on lines no test runs |
| ------------------------------------------------------------------------ | ------: | -----: | -----: | --------: | ---------------: | ----------------------------: |
| `{packages}/features/gestures/src/linux/engine/manager.lua`              |    3628 |    453 |   66 % |       154 |                1 |                           292 |
| `{packages}/features/gestures/src/linux/engine/mt_decoder.lua`           |     712 |     89 |   70 % |        27 |                0 |                            17 |
| `{packages}/features/gestures/src/linux/engine/combo_emitter.lua`        |     598 |     74 |   72 % |        20 |                1 |                            92 |
| `{packages}/features/gestures/src/linux/adapters/workspace_switcher.lua` |     466 |     58 |   60 % |        23 |                0 |                            32 |
| `{packages}/features/gestures/src/linux/adapters/touchpad_finder.lua`    |     457 |     57 |   63 % |        21 |                0 |                            53 |
| `{packages}/features/gestures/src/linux/engine/click_hold.lua`           |     317 |     40 |   72 % |        11 |                0 |                             0 |
| `{packages}/features/gestures/src/linux/engine/tap_detector.lua`         |     317 |     40 |   68 % |        13 |                0 |                             8 |
| `{ergoptia.linux}/gestures/ui/menu/gestures.lua`                         |     305 |     38 |   32 % |        26 |                0 |                            62 |
| `{packages}/features/gestures/src/linux/adapters/window_placement.lua`   |     204 |     26 |   69 % |         8 |                0 |                             5 |
| `{ergoptia.linux}/gestures/ui/conflicts.lua`                             |     178 |     23 |   57 % |        10 |                0 |                            21 |
| `{packages}/features/gestures/src/linux/engine/incremental_tracker.lua`  |     162 |     21 |   71 % |         6 |                0 |                             5 |
| `{packages}/features/gestures/src/linux/engine/scope.lua`                |     128 |     16 |   56 % |         7 |                0 |                             0 |
| `{packages}/features/gestures/src/linux/adapters/pointer_warp.lua`       |     112 |     14 |   71 % |         4 |                0 |                             2 |
| `{packages}/features/gestures/src/linux/engine/pointer_spotlight.lua`    |     108 |     14 |   43 % |         8 |                0 |                             8 |
| `{packages}/features/gestures/src/linux/engine/slot_report.lua`          |      54 |      6 |   83 % |         1 |                0 |                             0 |
| `{packages}/features/gestures/src/linux/engine/binding_source.lua`       |      53 |      7 |   57 % |         3 |                0 |                             0 |
| `{packages}/features/gestures/src/linux/engine/neutral_modifiers.lua`    |      50 |      6 |   83 % |         1 |                0 |                             5 |
| `{packages}/features/gestures/src/linux/engine/terminal_chords.lua`      |      47 |      6 |  100 % |         0 |                0 |                             0 |
| `{packages}/features/gestures/src/linux/adapters/pointer_actions.lua`    |      43 |      5 |   80 % |         1 |                0 |                             0 |
| `{packages}/features/gestures/src/linux/engine/program_owner.lua`        |      29 |      4 |   75 % |         1 |                0 |                             0 |
| `{packages}/features/gestures/src/linux/engine/absolute_motion.lua`      |      27 |      3 |   67 % |         1 |                0 |                             0 |
| **all**                                                                  |    7995 |   1000 | 65.2 % |       346 |                2 |                           602 |

The survivors of the sample are in [gestures-linux.survivors.tsv](gestures-linux.survivors.tsv).
To measure one file: `node tools/mutation/run.cjs tools/mutation/modules/gestures-linux.mutation.json --file=<path>`.

### Functions no test runs

- `{packages}/features/gestures/src/linux/engine/manager.lua`: anonymous (488-490), anonymous (492-495), `M.region_screenshot_command` (602-604), anonymous (1829-1838), `M.set_window_switch_paused` (1847-1850), `M.window_switches_pending` (1852-1854), `M.stop_window_switches` (1856-1859), `M.when_window_switches_settled` (1861-1867), `M.scope_participant` (2156-2161), `M.set_effect_observer` (2249-2254)
- `{packages}/features/gestures/src/linux/adapters/touchpad_finder.lua`: `axis` (387-393), `M.read_resolution` (408-413)
- `{packages}/features/gestures/src/linux/engine/tap_detector.lua`: `detector.touching` (233-235), `detector.is_touchpad` (239-241), `detector.reset` (244-247)
- `{ergoptia.linux}/gestures/ui/menu/gestures.lua`: `master_toggle_action` (61-66), `followed` (70-76), anonymous (110-116), `commit` (127-131), anonymous (270-273)
- `{ergoptia.linux}/gestures/ui/conflicts.lua`: `M.open_settings` (58-71)

### Tasks

New test files only, under `apps/ergoptia/src/linux/tests/unit/gestures/`. `manager.lua`
holds nearly half of the lot and has two owners, split by topic.

**Agent 1: `manager.lua`, bindings and configuration.** Imitate
`gestures/engine/config/test_binding_transaction.lua` and `test_manager_gesture_parameter_binding.lua`.

- A slot keeps only an assignable action with a valid parameter; a refused or unpersisted change leaves the old binding.
- A configuration owned by another transaction, a paused daemon or a newer revision refuses a write.
- Retired values (old click toggles, legacy `gestures` table) are migrated or reported once with their path.
- Labels, picker items and runnable ids list exactly what can be assigned and run.
- Tap, hold, pair and chord bindings are read from their own sections.

**Agent 2: `manager.lua`, reading and running.** Imitate
`gestures/engine/engine/test_dispatch.lua`, `test_pump_chain.lua`, `test_close_ack.lua`.

- A completed gesture runs its bound action once; a slot set to none runs nothing.
- Start and stop of the reader: a failed or unacknowledged stop is recorded and blocks a restart that would double the reader.
- A missing or unreadable device, catalogue or window answers with an error, not silence.
- Scrolling continuations are sent only while reading, and click holds are released when their binding changes.

**Agent 3: touchpad input** (`mt_decoder`, `tap_detector`, `incremental_tracker`,
`absolute_motion`, `touchpad_finder`, `slot_report`). Imitate
`engine/test_mt_decoder.lua`, `test_tap_detector.lua`, `test_direction_vectors.lua`.

- Finger count, direction and tap or swipe at their thresholds, on both sides of each limit; resting thumb and scroll guard.
- A touch that moved, lasted too long or lost a finger is not a click; a dropped frame is resynchronized.
- Incremental slots fire one action per step, capped per frame, and reverse direction.
- Finder: a device without pointer or finger bits is refused, unreadable capabilities are reported, several touchpads come out in a stable order.

**Agent 4: emitting** (`combo_emitter`, `click_hold`, `neutral_modifiers`,
`terminal_chords`, `pointer_actions`, `program_owner`). Imitate
`engine/test_combo_press_order.lua`, `actions/test_click_hold_pointer_release.lua`.

- A combo presses modifiers then key and releases in reverse; an empty or unknown combo is refused; media key names map to their codes.
- A refused channel or a failed write releases what was pressed and answers false.
- A click hold is released when its binding is retired, the admission is withdrawn or its program fails.

**Agent 5: windows, pointer and workspaces** (`workspace_switcher`, `window_placement`,
`pointer_warp`, `pointer_spotlight`). Imitate `actions/test_desktop_navigation_actions.lua`
and `actions/test_pointer_spotlight.lua`.

- wmctrl, KWin, Sway and Hyprland answers: a normal one, an empty one, an out-of-range one, a failed command.
- The first and last workspace stop the step, the wrap variants go round.
- No window, the desktop window, no geometry or no monitor each answer their own reason.
- One monitor: center works, teleport says there is no other monitor.

**Agent 6: menu, conflicts and scope** (`ui/menu/gestures.lua`, `ui/conflicts.lua`,
`scope.lua`, `binding_source.lua`). Imitate `menu/shortcuts/test_gesture_conflicts.lua`
and `settings/scope/`.

- Menu rows show each slot's bound action, redraw only after a committed change, hide what has no rows, and toggle reading.
- Conflicts are grouped and sorted; the settings command depends on the desktop and is offered only when installed; boot warns once.
- Restore and clear refuse an unreadable source or a busy click owner and keep the previous state.
- A stored pair chord is read back and compared with what is asked.

### Suspected bugs

None seen in the sample.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                   | Mutants |
| ---------------------------------------------------------------------- | ------: |
| `packages/features/gestures/src/linux/engine/manager.lua`              |    3628 |
| `packages/features/gestures/src/linux/engine/mt_decoder.lua`           |     712 |
| `packages/features/gestures/src/linux/engine/combo_emitter.lua`        |     598 |
| `packages/features/gestures/src/linux/adapters/workspace_switcher.lua` |     466 |
| `packages/features/gestures/src/linux/adapters/touchpad_finder.lua`    |     457 |
| `packages/features/gestures/src/linux/engine/click_hold.lua`           |     317 |
| `packages/features/gestures/src/linux/engine/tap_detector.lua`         |     317 |
| `apps/ergoptia/src/linux/gestures/ui/menu/gestures.lua`                |     305 |
| `packages/features/gestures/src/linux/adapters/window_placement.lua`   |     204 |
| `apps/ergoptia/src/linux/gestures/ui/conflicts.lua`                    |     178 |
| `packages/features/gestures/src/linux/engine/incremental_tracker.lua`  |     162 |
| `packages/features/gestures/src/linux/engine/scope.lua`                |     128 |
| `packages/features/gestures/src/linux/adapters/pointer_warp.lua`       |     112 |
| `packages/features/gestures/src/linux/engine/pointer_spotlight.lua`    |     108 |
| `packages/features/gestures/src/linux/engine/slot_report.lua`          |      54 |
| `packages/features/gestures/src/linux/engine/binding_source.lua`       |      53 |
| `packages/features/gestures/src/linux/engine/neutral_modifiers.lua`    |      50 |
| `packages/features/gestures/src/linux/engine/terminal_chords.lua`      |      47 |
| `packages/features/gestures/src/linux/adapters/pointer_actions.lua`    |      43 |
| `packages/features/gestures/src/linux/engine/program_owner.lua`        |      29 |
| `packages/features/gestures/src/linux/engine/absolute_motion.lua`      |      27 |
