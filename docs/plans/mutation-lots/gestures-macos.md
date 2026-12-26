# Mutation lot: gestures-macos

Gestures and the shared recognizer. Branch `mutation/gestures-macos`. Tests: macos (shared files: both Lua lanes). Rules: [README.md](README.md).

## Work to do

Measured in a non-root copy, macOS lane with the test folders whose tests name gestures; the Linux
lane (shared `common/` files) with `{ergoptia.linux}/tests/unit/gestures/` only, so check for a
test elsewhere before writing one. « sample » is one mutant in eight (`--shard=1/8`): its survivor
count is about an eighth of the file's. No mutant of the sample is out of the tests' reach. The
survivors are in [gestures-macos.survivors.tsv](gestures-macos.survivors.tsv).

| File                                                           | Run    | Judged | Score | Survivors | No test reaches |
| -------------------------------------------------------------- | ------ | -----: | ----: | --------: | --------------: |
| `{gestures}/src/macos/engine/init.lua`                         | sample |    202 |  53 % |        94 |               0 |
| `{gestures}/src/macos/engine/engine.lua`                       | sample |    196 |  56 % |        86 |               0 |
| `{gestures}/src/macos/engine/conflicts.lua`                    | sample |     99 |  61 % |        39 |               0 |
| `{gestures}/src/macos/engine/sticky_modifiers.lua`             | sample |     44 |  57 % |        19 |               0 |
| `{ergoptia.macos}/gestures/ui/menu/gestures.lua`               | sample |     87 |  78 % |        19 |               0 |
| `{gestures}/src/macos/engine/geometry.lua`                     | sample |     30 |  73 % |         8 |               0 |
| `{gestures}/src/macos/adapters/native_app_switcher.lua`        | sample |     20 |  70 % |         6 |               0 |
| `{gestures}/src/macos/adapters/native_app_switcher_action.lua` | sample |     18 |  72 % |         5 |               0 |
| `{ergoptia.macos}/gestures/ui/conflict_notice.lua`             | sample |      7 |  29 % |         5 |               0 |
| `{gestures}/src/common/contact_join.lua`                       | sample |      8 |  50 % |         4 |               0 |
| `{gestures}/src/common/direction.lua`                          | sample |     26 |  88 % |         3 |               0 |
| `{gestures}/src/macos/engine/frame_clock.lua`                  | sample |      8 |  75 % |         2 |               0 |
| `{ergoptia.macos}/gestures/ui/menu/scope.lua`                  | sample |     17 |  88 % |         2 |               0 |
| `{gestures}/src/macos/engine/frame_evidence.lua`               | sample |      6 |  83 % |         1 |               0 |
| `{gestures}/src/macos/adapters/speech.lua`                     | sample |      2 |  50 % |         1 |               0 |
| `{gestures}/src/macos/adapters/hidden_files.lua`               | sample |      2 |  50 % |         1 |               0 |
| `{gestures}/src/common/sensitivity.lua`                        | sample |      4 | 100 % |         0 |               0 |
| `{gestures}/src/common/incremental.lua`                        | sample |      6 | 100 % |         0 |               0 |

Total: 782 judged, score 62.3 %, 295 survivors, 0 no test reaches, 0 not run.

### Tasks, one agent each

Sources are under `{gestures}/src/`, tests under `{ergoptia.macos}/tests/unit/`. New test files only.

**1. Gesture lifecycle** — `macos/engine/init.lua`; new `gestures/engine/engine/test_lifecycle_*.lua`;
imitate `gestures/engine/engine/test_waits_for_accessibility.lua`.

- A missing touch device or CapsWord module refuses the start and says why.
- Pause, resume and teardown: each step's refusal stops the sequence; watchers are recycled or the failure is reported.
- Epochs and primer counts: a late callback from an earlier start changes nothing.

**2. Recognizer** — `macos/engine/engine.lua`; new `gestures/engine/engine/test_recognizer_*.lua`; imitate the neighbors in `gestures/engine/engine/`.

- Frame and time thresholds at their exact boundary (finger drop, spike candidate, locked direction).
- A disabled or suspended engine ignores frames; a slot set to « none » blocks nothing and fires nothing.
- A stop that cannot stop an event tap is reported.

**3. System gesture conflicts** — `macos/engine/conflicts.lua`, `macos/ui` notice (`{ergoptia.macos}/gestures/ui/conflict_notice.lua`);
new `gestures/engine/config/test_conflicts_*.lua`; imitate the neighbors in `gestures/engine/config/`.

- Each conflict names its description, its preference keys and its slots.
- Asynchronous reading: empty output, a failed probe, a raising callback, cleanup debt.
- The notice shows once, is stored when dismissed, and is retried when it could not be scheduled.

**4. Sticky modifiers** — `macos/engine/sticky_modifiers.lua`; new `gestures/engine/actions/test_sticky_*.lua`; imitate the neighbors in `gestures/engine/actions/`.

- Toggle on and off, replacement of one timer by another, release reasons.
- A canceled or late timer generation releases nothing; a parent scope releases only its own.
- A timer that cannot be canceled is kept as debt and retried.

**5. Gestures menu** — `{ergoptia.macos}/gestures/ui/menu/gestures.lua`, `scope.lua`;
new `menu/ui/gestures_and_apps/test_gestures_menu_*.lua`; imitate `test_gesture_picker_parameter_transaction.lua`, `test_gesture_scope.lua`.

- A click-binding change that cannot finish is rolled back, and a failed rollback is said.
- Picker rows: headings, separators, « none »; the label of a parameterized action.
- Conflict dialog buttons and what each opens.

**6. Geometry, switcher and shared files** — `macos/engine/geometry.lua`, `frame_clock.lua`, `frame_evidence.lua`,
`macos/adapters/*.lua`, `common/*.lua`; new `gestures/adapters/test_*.lua`, `gestures/engine/navigation/test_geometry_*.lua`;
imitate `gestures/adapters/test_native_app_switcher_owner.lua`; shared cases also run in the Linux lane.

- Missing or non-finite coordinates, empty contact lists, axis sorting.
- Switcher publication refused one condition at a time, and after a pause or a new epoch.
- Contact join verdicts (« far », « oversized ») with their measures.

No bug is confirmed by the measurement.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                           | Mutants |
| ------------------------------------------------------------------------------ | ------: |
| `packages/features/gestures/src/macos/engine/init.lua`                         |    1613 |
| `packages/features/gestures/src/macos/engine/engine.lua`                       |    1573 |
| `packages/features/gestures/src/macos/engine/conflicts.lua`                    |     787 |
| `apps/ergoptia/src/macos/gestures/ui/menu/gestures.lua`                        |     692 |
| `packages/features/gestures/src/macos/engine/sticky_modifiers.lua`             |     357 |
| `packages/features/gestures/src/macos/engine/geometry.lua`                     |     238 |
| `packages/features/gestures/src/common/direction.lua`                          |     208 |
| `packages/features/gestures/src/macos/adapters/native_app_switcher.lua`        |     158 |
| `packages/features/gestures/src/macos/adapters/native_app_switcher_action.lua` |     143 |
| `apps/ergoptia/src/macos/gestures/ui/menu/scope.lua`                           |     134 |
| `packages/features/gestures/src/common/contact_join.lua`                       |      66 |
| `packages/features/gestures/src/macos/engine/frame_clock.lua`                  |      61 |
| `apps/ergoptia/src/macos/gestures/ui/conflict_notice.lua`                      |      55 |
| `packages/features/gestures/src/common/incremental.lua`                        |      51 |
| `packages/features/gestures/src/macos/engine/frame_evidence.lua`               |      50 |
| `packages/features/gestures/src/common/sensitivity.lua`                        |      28 |
| `packages/features/gestures/src/macos/adapters/speech.lua`                     |      23 |
| `packages/features/gestures/src/macos/adapters/hidden_files.lua`               |      16 |
| `packages/features/gestures/src/macos/adapters/focused_window.lua`             |       2 |

## State on 26 December, midnight (Paris)

Branch in use: `mutation/gestures-macos-tests`. All six tasks above have their tests; they pass.

Fixed: a third contact that was refused (one frame, or a thumb placed too far) left the macOS
scroll blocker armed over the rest of the two-finger scroll (`engine.lua`).

Measured with the tool, every mutant of each file, with the reduced test list described at the end
(a kill counts; a survivor may still die under the full list). The survivors are in
`gestures-macos.survivors.tsv`. Their authors judged most of them unobservable; nothing is in
`equivalents` yet.

| File                                                           | Mutants |   Score | Survivors |
| -------------------------------------------------------------- | ------: | ------: | --------: |
| `{gestures}/src/macos/engine/engine.lua`                       |   1,580 |  90.6 % |       149 |
| `{gestures}/src/macos/engine/init.lua`                         |   1,613 |  96.4 % |        58 |
| `{gestures}/src/macos/engine/sticky_modifiers.lua`             |     357 |  88.2 % |        42 |
| `{gestures}/src/macos/engine/conflicts.lua`                    |     787 |  95.6 % |        35 |
| `{ergoptia.macos}/gestures/ui/menu/gestures.lua`               |     694 |  98.6 % |        10 |
| `{gestures}/src/macos/adapters/native_app_switcher.lua`        |     158 |  94.9 % |         8 |
| `{gestures}/src/macos/adapters/native_app_switcher_action.lua` |     143 |  96.5 % |         5 |
| `{gestures}/src/macos/engine/geometry.lua`                     |     238 |  98.3 % |         4 |
| `{ergoptia.macos}/gestures/ui/menu/scope.lua`                  |     134 |  97.0 % |         4 |
| `{gestures}/src/common/direction.lua`                          |     208 |  98.6 % |         3 |
| `{gestures}/src/common/contact_join.lua`                       |      66 |  97.0 % |         2 |
| `{gestures}/src/macos/engine/frame_clock.lua`                  |      61 |  96.7 % |         2 |
| `{gestures}/src/common/incremental.lua`                        |      51 |  98.0 % |         1 |
| `{gestures}/src/macos/adapters/focused_window.lua`             |       2 | 100.0 % |         0 |
| `{gestures}/src/macos/adapters/hidden_files.lua`               |      16 | 100.0 % |         0 |
| `{gestures}/src/macos/adapters/speech.lua`                     |      23 | 100.0 % |         0 |
| `{gestures}/src/common/sensitivity.lua`                        |      28 | 100.0 % |         0 |
| `{gestures}/src/macos/engine/frame_evidence.lua`               |      50 | 100.0 % |         0 |
| `{ergoptia.macos}/gestures/ui/conflict_notice.lua`             |      55 | 100.0 % |         0 |

Total: 6,264 mutants, 323 survivors, 94.8 %.

Found and left as it is, for the maintainer:

- `engine.lua`: after a two-finger scroll, lifting to one resting finger then putting three
  fingers down is refused (« pair scroll » is checked before the confirmed lift restarts). The
  Linux decoder refuses the same sequence.
- `init.lua`: `gesture_primer` is indexed without a check after its `:start()`; only a call to
  `stop` from inside that start reaches it.
- `contact_join.lua`: a missing coordinate on the second or third contact raises a raw Lua error
  instead of the module's message; neither driver passes such a contact.

Left: judge the survivors with the full configuration, kill or list each in `equivalents`, then the
last steps of the README.

To resume: the lot's configuration runs 1,364 test files, too slow to iterate. Copy it with the
`macos` tests reduced to `{gestures}/tests/macos/unit/**` and
`{ergoptia.macos}/tests/unit/menu/ui/gestures_and_apps/*.lua`, run it file by file with
`--file=<path> --report=<outside the checkout>`, then judge the survivors with the full
configuration.
