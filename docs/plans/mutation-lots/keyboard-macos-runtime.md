# Mutation lot: keyboard-macos-runtime

Key event runtime and the keyboard menus. Branch `mutation/keyboard-macos-runtime`. Tests: macos. Rules: [README.md](README.md).

## State

Under way on `mutation/keyboard-macos-runtime-tests`, started on 26 December. The tables below « Work to do » are the first measurement; this one is newer.
Killed and survived come from staged runs: a survivor may still meet an older test that kills it, and a source changed since its last run counts as
not measured. The listed equivalents are in the lot's configuration, each with its reason; none was run with `--check-equivalents` yet, except those of `watchers.lua`, `onboarding.lua` and `legacy_release_fixtures.lua`, which met every test.

New tests, in folders of their own under `packages/features/keyboard/tests/macos/unit/engine/`: `generator_rules/` (generator.lua up to line 1700),
`generator_build/` (to 2930), `generator_deploy/` and `generator_legacy/` (the rest), `legacy_release/`, `settings_document/` (config.lua),
`rule_modules/` (the small modules), `onboarding_steps/`, `install_reports/`, `watchers_input/`, `keyboard_menus/`.

Bugs fixed, each in its own commit with its test:

- a missing conditional writer let `deploy_string` overwrite an edit the user had just made to karabiner.json;
- a chord whose first key holds the navigation layer sent F19 to the application while the driver was not listening;
- a delay refused for its fraction did not say which bounds it has;
- a historical block of karabiner.json damaged by hand made the recognition raise instead of refusing with a reason (test seen red, commit on its way).

`save_user_config` (config.lua) is corrected by `keyboard-macos-engine` (285ffd3e7c), which reaches `dev` first; the tests here pass with it.

Under way: `config.lua` is being measured (its tests are written), and every listed equivalent is being refuted by an agent that did not propose it.
An entry ends killed by a test, as a bug, as dead code removed (never a guard of safety), or proven equivalent; « the callers do not do it » is no reason.
At the end the conflict on `tools/lint/baselines/code-quality-baseline.json` with `keyboard-macos-engine` is redone with `--shrink`.

To resume, one source at a time, as a normal user:

`npm run test:mutation-drivers -- tools/mutation/modules/keyboard-macos-runtime.mutation.json --file=packages/features/keyboard/src/macos/engine/runtime/<file>.lua --report=/tmp/<file>.json`

Last steps: the run with `--check-equivalents` and no budget, `verify-change`, then this page and its TSV removed.

| File                           | Mutants | Killed | Survived | Not measured | Listed equivalent |
| ------------------------------ | ------: | -----: | -------: | -----------: | ----------------: |
| `action_catalogue.lua`         |      55 |     55 |        0 |            0 |                 0 |
| `capsword_rule.lua`            |      63 |     63 |        0 |            0 |                 0 |
| `component_update.lua`         |      69 |     69 |        0 |            0 |                 0 |
| `config.lua`                   |    1432 |     13 |        0 |         1419 |                 0 |
| `defaults.lua`                 |      85 |     84 |        1 |            0 |                 1 |
| `driver_signals.lua`           |      46 |     43 |        3 |            0 |                 3 |
| `generator.lua`                |    3767 |   3617 |      122 |           28 |               121 |
| `install_progress.lua`         |     248 |    248 |        0 |            0 |                 0 |
| `install_step_log.lua`         |     178 |    176 |        2 |            0 |                 2 |
| `key_binding.lua`              |      79 |     79 |        0 |            0 |                 0 |
| `keyboard_rules.lua`           |     188 |    188 |        0 |            0 |                 0 |
| `legacy_release_fixtures.lua`  |     674 |    655 |       19 |            0 |                45 |
| `onboarding.lua`               |    1650 |   1474 |      176 |            0 |               176 |
| `recommended_keys.lua`         |      65 |     65 |        0 |            0 |                 0 |
| `relayed_actions.lua`          |     184 |    179 |        5 |            0 |                 5 |
| `release_partner.lua`          |      32 |     32 |        0 |            0 |                 0 |
| `runtime_variables.lua`        |     116 |    115 |        1 |            0 |                 1 |
| `tap_dance_builder.lua`        |     174 |    171 |        3 |            0 |                 3 |
| `tap_dance_rules.lua`          |     167 |    167 |        0 |            0 |                 0 |
| `watchers.lua`                 |    1602 |   1536 |       66 |            0 |                66 |
| `keyboard_map.lua`             |      79 |     79 |        0 |            0 |                 0 |
| `legacy_rules_cleanup.lua`     |     130 |    130 |        0 |            0 |                 0 |
| `menu_caps_word.lua`           |      91 |     90 |        1 |            0 |                 1 |
| `runtime_install_progress.lua` |     227 |    226 |        1 |            0 |                 1 |
| `typed_layout.lua`             |      14 |     14 |        0 |            0 |                 0 |
| `virtual_hid_update.lua`       |     100 |     96 |        4 |            0 |                 4 |

## Work to do

2612 of 11546 mutants judged: 71.1 % killed, 755 survived, 1 unreached.

Measured on a uniform 1/8 sample (`--shard=1/8`), which reached every file, then
on `config.lua` as a whole: 1,352 of its 1,471 mutants, the last 119 not measured.
Elsewhere a score is that of the sampled mutants; expect about eight times as
many survivors in the whole file, and about seven eighths of each file is not
measured. The TSV lists the survivors seen; run your own files with `--file=` to
get all of theirs. The configuration runs `tests/unit/keyboard/**`
and the unit tests elsewhere that name these modules. Paths below use the
placeholders of `manifest/paths.json`.

Run the tool as a normal user. Any change to a JSON, TOML or TSV file of the
checkout discards every cached verdict and coverage (about 15 minutes to measure
again on 4 cores): keep one checkout for measuring, apart from the one where the
page and the configuration are edited.

### Tasks

Six agents, each with its own source files and new test files under
`{ergoptia.macos}/tests/unit/keyboard/engine/`.

1. **Generator, the user's rules** (`generator.lua` up to `M.build_karabiner_json`;
   new files in `generator/`, imitate `generator/test_structure.lua` and
   `generator/test_tap_minimum.lua`).
   - A malformed rule graph is refused with its stated reason (`validate_managed_rule_graph`).
   - Entry and exit of the navigation layer are added to the rules that switch it, and only to those.
   - Tap/hold rules: thresholds at their bounds, a modifier hold, a command output, the pair press order.
   - A combination rule that repeats another is dropped; with tap-holds off, combinations still work.
2. **Generator, what is built** (`M.build_karabiner_json` and the feature switches
   beside it; imitate `generator/test_surface.lua` and `generator/test_tap_holds_switch.lua`).
   - Each switch (tap-holds, key combinations, chords, game bundles, own delay) read from the settings and
     seen in the built graph, in both positions and when absent.
3. **Generator, the user's karabiner.json** (from `validate_incoming_managed_rules`
   to the end: data loss risk, so first; imitate `generator_managed_lease/test_managed_merge.lua`
   and `test_historical_ownership.lua`).
   - Merging keeps the user's own profiles and rules; malformed incoming or legacy rules are refused.
   - A legacy block is removed only when proven ours; an ambiguous one is reported.
   - `deploy_owned_config`, `deploy_string`, `deploy_file`: each failure leaves the previous file and says why.
4. **Settings** (`config.lua`, `defaults.lua`, `keyboard_rules.lua`, `capsword_rule.lua`,
   `action_catalogue.lua`; imitate `config/test_config.lua` and `config/test_document_preservation.lua`).
   - `config.lua` has nearly all its survivors listed in the TSV (289): start from them.
   - `save_user_config`: each refusal leaves tap_hold.toml and config.toml untouched and is reported.
   - An invalid timing or boolean falls back to the neutral value and names the file and key.
   - A rule limited to one keyboard carries its device condition, and comes before the general one.
     No unit test names `keyboard_rules` or `capsword_rule` directly.
5. **Install and update** (`onboarding.lua`, `component_update.lua`, `install_progress.lua`,
   `install_step_log.lua`, `ui/runtime_install_progress.lua`, `ui/virtual_hid_update.lua`,
   `ui/legacy_rules_cleanup.lua`; imitate `runtime_install/test_install_progress.lua`,
   `onboarding_install/test_stage_completion.lua`, `tests/unit/onboarding/test_legacy_rules_cleanup.lua`).
   - The progress window: the step shown, a retry after a failure, nothing written once closed.
   - Progress refuses an unknown outcome and a bad hand-over; a failing observer does not stop the others.
   - The log lines: order, a step still running marked, elapsed time and size.
   - The legacy cleanup dialog: nothing without a conflict, the list cut with « and N more », each failure said.
   - `onboarding.lua` is half unkilled: what the missing-dependency summary says (`summarize_missing`),
     each failure of the download, mount and install, and every timer canceled by `M.stop`.
6. **Events and small modules** (`watchers.lua`, `legacy_release_fixtures.lua`, `relayed_actions.lua`,
   `tap_dance_builder.lua`, `tap_dance_rules.lua`, `runtime_variables.lua`, `recommended_keys.lua`,
   `release_partner.lua`, `driver_signals.lua`, `key_binding.lua`, `ui/keyboard_map.lua`,
   `ui/menu_caps_word.lua`, `ui/typed_layout.lua`; imitate `watchers/test_capsword_events.lua`,
   `generator/test_tap_dance_rules.lua`, `test_keyboard_map.lua`).
   - `watchers.lua` first (about half its sampled mutants survive: `start_input_source_watcher`,
     `start_gesture_watcher`, `stop_gesture_watcher`), then `legacy_release_fixtures.lua` (its constants
     and `build_normal_rules`: compare each replayed release with its expected rules).
   - CapsWord ends on a delimiter, the delay and each pointer kind; a layout change fires the callback once.
   - « My keyboard » lists each engine's holds, pairs and shortcuts, and opens the clicked setting's editor.

No bug is suspected from this measurement.

### Measured per file

| File                                                                      | Listed | Judged | Score | Survived | Unreached |
| ------------------------------------------------------------------------- | -----: | -----: | ----: | -------: | --------: |
| `{keyboard.package}/src/macos/engine/runtime/generator.lua`               |   3767 |    471 |  70 % |      143 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/onboarding.lua`              |   1650 |    206 |  49 % |      105 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/watchers.lua`                |   1602 |    201 |  53 % |       93 |         1 |
| `{keyboard.package}/src/macos/engine/runtime/config.lua`                  |   1471 |   1352 |  79 % |      289 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/legacy_release_fixtures.lua` |    674 |     84 |  42 % |       49 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/install_progress.lua`        |    248 |     31 |  71 % |        9 |         0 |
| `{ergoptia.macos}/keyboard/ui/runtime_install_progress.lua`               |    227 |     28 |  50 % |       14 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/keyboard_rules.lua`          |    188 |     24 |  75 % |        6 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/relayed_actions.lua`         |    184 |     23 |  83 % |        4 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/install_step_log.lua`        |    178 |     22 |  73 % |        6 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/tap_dance_builder.lua`       |    174 |     22 |  86 % |        3 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/tap_dance_rules.lua`         |    167 |     20 |  90 % |        2 |         0 |
| `{ergoptia.macos}/keyboard/ui/legacy_rules_cleanup.lua`                   |    130 |     17 |  53 % |        8 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/runtime_variables.lua`       |    116 |     15 |  80 % |        3 |         0 |
| `{ergoptia.macos}/keyboard/ui/virtual_hid_update.lua`                     |    100 |     13 |  69 % |        4 |         0 |
| `{ergoptia.macos}/keyboard/ui/menu_caps_word.lua`                         |     91 |     11 |  73 % |        3 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/defaults.lua`                |     85 |     10 |  70 % |        3 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/key_binding.lua`             |     79 |     10 | 100 % |        0 |         0 |
| `{ergoptia.macos}/keyboard/ui/keyboard_map.lua`                           |     79 |     10 |  70 % |        3 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/component_update.lua`        |     69 |      9 |  56 % |        4 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/recommended_keys.lua`        |     65 |      8 |  75 % |        2 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/capsword_rule.lua`           |     63 |      8 | 100 % |        0 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/action_catalogue.lua`        |     55 |      6 |  83 % |        1 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/driver_signals.lua`          |     38 |      5 | 100 % |        0 |         0 |
| `{keyboard.package}/src/macos/engine/runtime/release_partner.lua`         |     32 |      4 |  75 % |        1 |         0 |
| `{ergoptia.macos}/keyboard/ui/typed_layout.lua`                           |     14 |      2 | 100 % |        0 |         0 |

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                              | Mutants |
| --------------------------------------------------------------------------------- | ------: |
| `packages/features/keyboard/src/macos/engine/runtime/generator.lua`               |    3767 |
| `packages/features/keyboard/src/macos/engine/runtime/onboarding.lua`              |    1650 |
| `packages/features/keyboard/src/macos/engine/runtime/watchers.lua`                |    1602 |
| `packages/features/keyboard/src/macos/engine/runtime/config.lua`                  |    1471 |
| `packages/features/keyboard/src/macos/engine/runtime/legacy_release_fixtures.lua` |     674 |
| `packages/features/keyboard/src/macos/engine/runtime/install_progress.lua`        |     248 |
| `apps/ergoptia/src/macos/keyboard/ui/runtime_install_progress.lua`                |     227 |
| `packages/features/keyboard/src/macos/engine/runtime/keyboard_rules.lua`          |     188 |
| `packages/features/keyboard/src/macos/engine/runtime/relayed_actions.lua`         |     184 |
| `packages/features/keyboard/src/macos/engine/runtime/install_step_log.lua`        |     178 |
| `packages/features/keyboard/src/macos/engine/runtime/tap_dance_builder.lua`       |     174 |
| `packages/features/keyboard/src/macos/engine/runtime/tap_dance_rules.lua`         |     167 |
| `apps/ergoptia/src/macos/keyboard/ui/legacy_rules_cleanup.lua`                    |     130 |
| `packages/features/keyboard/src/macos/engine/runtime/runtime_variables.lua`       |     116 |
| `apps/ergoptia/src/macos/keyboard/ui/virtual_hid_update.lua`                      |     100 |
| `apps/ergoptia/src/macos/keyboard/ui/menu_caps_word.lua`                          |      91 |
| `packages/features/keyboard/src/macos/engine/runtime/defaults.lua`                |      85 |
| `packages/features/keyboard/src/macos/engine/runtime/key_binding.lua`             |      79 |
| `apps/ergoptia/src/macos/keyboard/ui/keyboard_map.lua`                            |      79 |
| `packages/features/keyboard/src/macos/engine/runtime/component_update.lua`        |      69 |
| `packages/features/keyboard/src/macos/engine/runtime/recommended_keys.lua`        |      65 |
| `packages/features/keyboard/src/macos/engine/runtime/capsword_rule.lua`           |      63 |
| `packages/features/keyboard/src/macos/engine/runtime/action_catalogue.lua`        |      55 |
| `packages/features/keyboard/src/macos/engine/runtime/driver_signals.lua`          |      38 |
| `packages/features/keyboard/src/macos/engine/runtime/release_partner.lua`         |      32 |
| `apps/ergoptia/src/macos/keyboard/ui/typed_layout.lua`                            |      14 |
