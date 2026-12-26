# Mutation lot: actions-workflows-lua

Linux and shared actions, workflows of both Lua drivers. Branch `mutation/actions-workflows-lua`. Tests: linux + macos (shared files: both). Rules: [README.md](README.md).

## Work to do

Not measured yet: the measuring session of this lot fills this section.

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
