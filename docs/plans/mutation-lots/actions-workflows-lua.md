# Mutation lot: actions-workflows-lua

Linux and shared actions, workflows of both Lua drivers. Branch `mutation/actions-workflows-lua`. Tests: linux + macos (shared files: both). Rules: [README.md](README.md).

## Work to do

Measured on 2026-12-26: **63.1 %** over a sample of 978 mutants out of 8012
(`--shard=1/8`).

Read the scores as estimates, biased low:

- The macOS lane had not judged its share when the budget ended: a surviving mutant
  of a shared (`common`) file may be killed by a macOS test, and
  `macos/engine/workflows.lua` is not measured. Run those files with `--file` first.
- The run left out test files that take more than 20 s under the coverage hook and
  the slow folders the configuration excludes (`!` patterns).
- `refused_actions.lua` is a table of data (action id, platform reason key): settle
  whether a test of the whole table is wanted before spending mutants on it.

The last column counts, over **all** mutants of the file, those on a line no
selected test executes (a data table or a multi-line statement inflates it).

| File                                                                              | Mutants | Judged | Killed | Survivors | No test (judged) | Mutants on lines no test runs |
| --------------------------------------------------------------------------------- | ------: | -----: | -----: | --------: | ---------------: | ----------------------------: |
| `{packages}/features/actions/src/common/engine/open_target.lua`                   |     830 |    104 |   69 % |        32 |                0 |                            23 |
| `{packages}/features/workflows/src/common/engine/model.lua`                       |     819 |    103 |   85 % |        15 |                0 |                            43 |
| `{packages}/features/actions/src/linux/adapters/window_switch.lua`                |     612 |     76 |   55 % |        34 |                0 |                            47 |
| `{packages}/features/actions/src/linux/adapters/window_switch_worker.lua`         |     370 |     47 |    0 % |         0 |               47 |                           370 |
| `{packages}/features/workflows/src/common/engine/interpreter.lua`                 |     367 |     45 |   84 % |         7 |                0 |                             0 |
| `{packages}/features/workflows/src/common/engine/editor_host.lua`                 |     364 |     46 |   52 % |        20 |                2 |                            21 |
| `{packages}/features/actions/src/linux/engine/system_actions.lua`                 |     327 |     41 |   76 % |        10 |                0 |                            29 |
| `{packages}/features/actions/src/linux/engine/user_actions.lua`                   |     318 |     40 |   65 % |        14 |                0 |                            12 |
| `{packages}/features/actions/src/common/engine/actions/user_action_parameter.lua` |     310 |     39 |   72 % |        11 |                0 |                            34 |
| `{packages}/features/workflows/src/common/engine/owner.lua`                       |     278 |     35 |   71 % |        10 |                0 |                             9 |
| `{packages}/features/workflows/src/linux/engine/workflows.lua`                    |     250 |     31 |   52 % |        15 |                0 |                            62 |
| `{packages}/features/workflows/src/common/engine/screen.lua`                      |     246 |     31 |   77 % |         7 |                0 |                             0 |
| `{packages}/features/actions/src/linux/engine/open_selection.lua`                 |     242 |     30 |   57 % |        13 |                0 |                            14 |
| `{packages}/features/workflows/src/common/engine/effects.lua`                     |     230 |     29 |   69 % |         9 |                0 |                            45 |
| `{ergoptia.shared}/shortcuts/engine/actions/refused_actions.lua`                  |     214 |     27 |    4 % |        26 |                0 |                             0 |
| `{packages}/features/actions/src/linux/engine/shortcuts/auto_click.lua`           |     211 |     27 |   30 % |        19 |                0 |                            69 |
| `{packages}/features/workflows/src/macos/engine/workflows.lua`                    |     183 |      0 |      - |         0 |                0 |                            32 |
| `{packages}/features/workflows/src/common/engine/runner.lua`                      |     171 |     21 |   48 % |        11 |                0 |                             0 |
| `{packages}/features/actions/src/linux/engine/background_commands.lua`            |     151 |     19 |   68 % |         6 |                0 |                            17 |
| `{packages}/features/actions/src/linux/engine/desktop_state_actions.lua`          |     147 |     18 |   89 % |         2 |                0 |                             7 |
| `{packages}/features/workflows/src/common/engine/store.lua`                       |     140 |     18 |   78 % |         4 |                0 |                             5 |
| `{packages}/features/actions/src/common/engine/ocr_capture.lua`                   |     132 |     16 |   62 % |         6 |                0 |                             4 |
| `{packages}/features/actions/src/linux/engine/chatgpt.lua`                        |     123 |     15 |   53 % |         7 |                0 |                             9 |
| `{packages}/features/actions/src/linux/engine/script_actions.lua`                 |     110 |     14 |   64 % |         5 |                0 |                             6 |
| `{packages}/features/actions/src/common/engine/brightness_actions.lua`            |      85 |     11 |   64 % |         4 |                0 |                             0 |
| `{packages}/features/actions/src/common/engine/actions/picker_sections.lua`       |      80 |     10 |  100 % |         0 |                0 |                             0 |
| `{packages}/features/actions/src/common/engine/actions/parameter_validation.lua`  |      77 |     10 |  100 % |         0 |                0 |                             1 |
| `{packages}/features/actions/src/linux/engine/session_actions.lua`                |      59 |      7 |   14 % |         6 |                0 |                             5 |
| `{packages}/features/actions/src/linux/engine/shortcuts/ocr_capture.lua`          |      55 |      6 |   33 % |         4 |                0 |                             9 |
| `{packages}/features/actions/src/common/engine/actions/assignable.lua`            |      54 |      7 |  100 % |         0 |                0 |                             0 |
| `{packages}/features/actions/src/linux/engine/take_note.lua`                      |      52 |      7 |   71 % |         2 |                0 |                             3 |
| `{packages}/features/actions/src/common/engine/actions/catalogue.lua`             |      50 |      6 |   67 % |         2 |                0 |                             6 |
| `{packages}/features/actions/src/common/engine/actions/window_zones.lua`          |      49 |      5 |  100 % |         0 |                0 |                             0 |
| `{packages}/features/actions/src/common/engine/actions/every_action.lua`          |      48 |      6 |   33 % |         4 |                0 |                            26 |
| `{packages}/features/workflows/src/common/engine/approval.lua`                    |      46 |      5 |   80 % |         1 |                0 |                             0 |
| `{packages}/features/actions/src/common/engine/actions/sticky_label.lua`          |      43 |      5 |   80 % |         1 |                0 |                             0 |
| `{packages}/features/actions/src/common/engine/actions/parameter_label.lua`       |      41 |      5 |   80 % |         1 |                0 |                             0 |
| `{packages}/features/workflows/src/common/engine/step_value.lua`                  |      37 |      4 |   75 % |         1 |                0 |                             0 |
| `{packages}/features/actions/src/linux/engine/media_actions.lua`                  |      28 |      4 |   75 % |         1 |                0 |                             0 |
| `{packages}/features/actions/src/linux/engine/action_handlers.lua`                |      27 |      3 |   33 % |         2 |                0 |                             7 |
| `{packages}/features/actions/src/linux/engine/ai_actions.lua`                     |      22 |      3 |  100 % |         0 |                0 |                             0 |
| `{packages}/features/actions/src/common/engine/actions/pointer_actions.lua`       |      14 |      2 |  100 % |         0 |                0 |                             0 |
| **all**                                                                           |    8012 |    978 | 63.1 % |       312 |               49 |                           915 |

The survivors of the sample are in [actions-workflows-lua.survivors.tsv](actions-workflows-lua.survivors.tsv).
To measure one file: `node tools/mutation/run.cjs tools/mutation/modules/actions-workflows-lua.mutation.json --file=<path>`.

### Functions no test runs

- `{packages}/features/actions/src/common/engine/open_target.lua`: `balanced` (143-154)
- `{packages}/features/actions/src/linux/adapters/window_switch.lua`: `owner.when_settled` (210-214), `owner.set_paused` (227-236), `owner.invalidate` (237-242)
- `{packages}/features/actions/src/linux/adapters/window_switch_worker.lua`: `snapshot_script` (82-88), `query` (90-96), `exact` (98-101), `transport_current` (103-109), `with_file` (111-131), `read` (133-139), `write` (141-146), `acquire_transport` (148-161), `canonical_digest` (163-169), `request_permit` (171-181), `run` (183-215)
- `{packages}/features/workflows/src/common/engine/owner.lua`: anonymous (75-78)
- `{packages}/features/workflows/src/linux/engine/workflows.lua`: anonymous (114-117), anonymous (118-121), anonymous (122-125), anonymous (127-130), `image_capture` (189-193), anonymous (224-234), anonymous (238-241), anonymous (258-262)
- `{packages}/features/workflows/src/common/engine/effects.lua`: anonymous (142-151)
- `{packages}/features/actions/src/linux/engine/shortcuts/auto_click.lua`: `probe_lock` (161-173), `default_ports` (205-235), `M.clicks` (265-267), anonymous (289-293)
- `{packages}/features/workflows/src/macos/engine/workflows.lua`: anonymous (89-92), anonymous (99-104), anonymous (158-161), anonymous (173-177), anonymous (182-185)
- `{packages}/features/actions/src/linux/engine/background_commands.lua`: `collect` (130-134)
- `{packages}/features/actions/src/linux/engine/shortcuts/ocr_capture.lua`: anonymous (81-88)
- `{packages}/features/actions/src/common/engine/actions/every_action.lua`: `M.complete` (53-73)

### Tasks

New test files only. Linux tests under `apps/ergoptia/src/linux/tests/unit/`; a shared
file is best covered by a shared contract both drivers run
(`apps/ergoptia/src/_shared/tests/lua/workflows/`).

**Agent 1: window switching** (`adapters/window_switch.lua`, `window_switch_worker.lua`).
Imitate `gestures/engine/actions/test_window_switch_owner.lua`.

- The worker has no unit test: its packet limits, the ownership and mode of its files, the digest check between snapshot and use, each stage.
- A pause, a lost permit or a file that changed cancels the switch and leaves nothing behind.
- A failed descriptor, empty source or non-zero tool status finishes the operation once.

**Agent 2: workflows, running** (`runner`, `effects`, `interpreter`, `owner`, `store`,
`linux/engine/workflows.lua`). Imitate the shared `workflow_runner_contract.lua` and
`shortcuts/test_workflows_linux.lua`.

- Done, aborted and failed outcomes; a second trigger while running is ignored; abort cancels the pending effect.
- Each condition (empty, equals, contains, matches, clipboard) both ways; an unknown effect raises.
- Each Linux step: success, a refused tool, an X11-only step under Wayland, a capture reused.
- A missing or deleted workflow is told to the user once.

**Agent 3: workflows, editing** (`editor_host`, `screen`, `model`, `approval`,
`step_value`). Imitate `shortcuts/test_workflow_model.lua` and `workflow_screen_contract.lua`.

- Every message of the editor page: save refused with its reason, import of an unreadable or oversized file, canceled dialogs, malformed messages.
- Model limits at both sides: UTF-8 validity, placeholder closing, size limits, each refusal reason.

**Agent 4: opening things** (`open_target`, `open_selection`, `user_actions`,
`user_action_parameter`, `background_commands`). Imitate
`shortcuts/actions/test_open_selection.lua` and `gestures/engine/actions/test_user_actions.lua`.

- URL, domain, path and port recognition at their limits, wrapping quotes and brackets stripped only when they pair.
- Parameters: each kind round-trips through encode and parse, a wrong one is refused, long labels are cut on a character.
- A command: its output typed only when still current, failures notified, no terminal found, a stored path that no longer exists.

**Agent 5: pointer, capture and system actions** (`shortcuts/auto_click`, `shortcuts/ocr_capture`,
`common/engine/ocr_capture`, `system_actions`, `session_actions`, `brightness_actions`,
`media_actions`, `desktop_state_actions`). Imitate `shortcuts/test_auto_click_module.lua`,
`shortcuts/test_ocr_capture_module.lua`, `gestures/engine/actions/test_system_actions.lua`.

- Auto click: refused without its tool or under Wayland, stops and unlocks, an unreadable template is reported once.
- Session and system actions: unavailable ones are refused with their reason, file actions need a selected file.

**Agent 6: small owners** (`chatgpt`, `take_note`, `script_actions`, `action_handlers`,
`ai_actions`, `catalogue`, `every_action`, `parameter_label`, `sticky_label`,
`refused_actions`). Imitate `shortcuts/keyboard/test_chatgpt.lua`, `test_script_actions.lua`
and `shortcuts/actions/test_catalogue_parity.lua`.

- A stored URL or setting of the wrong type is reported and the default kept; a failed write is logged.
- Every action of the catalogue has a handler or a declared reason; handlers are registered once.

### Suspected bugs

None seen in the sample.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                            | Mutants |
| ------------------------------------------------------------------------------- | ------: |
| `packages/features/actions/src/common/engine/open_target.lua`                   |     830 |
| `packages/features/workflows/src/common/engine/model.lua`                       |     819 |
| `packages/features/actions/src/linux/adapters/window_switch.lua`                |     612 |
| `packages/features/actions/src/linux/adapters/window_switch_worker.lua`         |     370 |
| `packages/features/workflows/src/common/engine/interpreter.lua`                 |     367 |
| `packages/features/workflows/src/common/engine/editor_host.lua`                 |     364 |
| `packages/features/actions/src/linux/engine/system_actions.lua`                 |     327 |
| `packages/features/actions/src/linux/engine/user_actions.lua`                   |     318 |
| `packages/features/actions/src/common/engine/actions/user_action_parameter.lua` |     310 |
| `packages/features/workflows/src/common/engine/owner.lua`                       |     278 |
| `packages/features/workflows/src/linux/engine/workflows.lua`                    |     250 |
| `packages/features/workflows/src/common/engine/screen.lua`                      |     246 |
| `packages/features/actions/src/linux/engine/open_selection.lua`                 |     242 |
| `packages/features/workflows/src/common/engine/effects.lua`                     |     230 |
| `apps/ergoptia/src/_shared/shortcuts/engine/actions/refused_actions.lua`        |     214 |
| `packages/features/actions/src/linux/engine/shortcuts/auto_click.lua`           |     211 |
| `packages/features/workflows/src/macos/engine/workflows.lua`                    |     183 |
| `packages/features/workflows/src/common/engine/runner.lua`                      |     171 |
| `packages/features/actions/src/linux/engine/background_commands.lua`            |     151 |
| `packages/features/actions/src/linux/engine/desktop_state_actions.lua`          |     147 |
| `packages/features/workflows/src/common/engine/store.lua`                       |     140 |
| `packages/features/actions/src/common/engine/ocr_capture.lua`                   |     132 |
| `packages/features/actions/src/linux/engine/chatgpt.lua`                        |     123 |
| `packages/features/actions/src/linux/engine/script_actions.lua`                 |     110 |
| `packages/features/actions/src/common/engine/brightness_actions.lua`            |      85 |
| `packages/features/actions/src/common/engine/actions/picker_sections.lua`       |      80 |
| `packages/features/actions/src/common/engine/actions/parameter_validation.lua`  |      77 |
| `packages/features/actions/src/linux/engine/session_actions.lua`                |      59 |
| `packages/features/actions/src/linux/engine/shortcuts/ocr_capture.lua`          |      55 |
| `packages/features/actions/src/common/engine/actions/assignable.lua`            |      54 |
| `packages/features/actions/src/linux/engine/take_note.lua`                      |      52 |
| `packages/features/actions/src/common/engine/actions/catalogue.lua`             |      50 |
| `packages/features/actions/src/common/engine/actions/window_zones.lua`          |      49 |
| `packages/features/actions/src/common/engine/actions/every_action.lua`          |      48 |
| `packages/features/workflows/src/common/engine/approval.lua`                    |      46 |
| `packages/features/actions/src/common/engine/actions/sticky_label.lua`          |      43 |
| `packages/features/actions/src/common/engine/actions/parameter_label.lua`       |      41 |
| `packages/features/workflows/src/common/engine/step_value.lua`                  |      37 |
| `packages/features/actions/src/linux/engine/media_actions.lua`                  |      28 |
| `packages/features/actions/src/linux/engine/action_handlers.lua`                |      27 |
| `packages/features/actions/src/linux/engine/ai_actions.lua`                     |      22 |
| `packages/features/actions/src/common/engine/actions/pointer_actions.lua`       |      14 |
