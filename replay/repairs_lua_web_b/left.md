# Left by mutation/repairs_lua_web_b (31 December)

Code tip: d9057bbd936f8d23ea7dcff222f5b5a2fdfed4a6, pushed through the hook. Base of the measures: 116676771e, tool d06cc7883d, `--check-equivalents --rejudge-survivors`.

## Official runs finished

| Source | Mutants | Result |
| --- | ---: | --- |
| macOS ai/ui/menu/init.lua, layout.lua, profiles_manager.lua | 3,945 | 100 % |
| macOS ai/ui/menu/panels/save_notice.lua, agent_panel.lua | 487 | 100 % |
| workflows/src/common/engine/runner.lua | 185 | 100 % |
| macOS core/text/engine/toml/record_editor.lua | 269 | 100 % |
| macOS ai/ui/menu/models/manager_mlx.lua | 819 | 100 % |
| metrics/src/macos/engine/reader/export.lua | 960 | 100 % |
| ai/src/macos/engine/api/mlx.lua, remote.lua | 5,918 | 99.70 %, 17 survivors and 2 stale entries handled since, lines NOT judged again |
| ai/src/linux/engine/local_servers/model_download.lua | 994 | 98.97 %, 10 survivors handled since, lines NOT judged again |

## Not measured

- Changed lines since 116676771e: mlx.lua, remote.lua (config ai-macos-api), model_download.lua (ai-linux-servers), workflows owner.lua (actions-workflows-lua), workflows Windows runner.ahk (actions-workflows-windows), migrate_records.ahk around `Comment :=` (settings-windows).
- ai-linux: linux/ai/ui/menu/llm.lua, agent_rows.lua and prediction/engine.lua. Stopped at 1,205 of 8,044 mutants, no open survivor among them, engine.lua not reached. Kept only in this container.
- settings: word_downloads.lua, legacy_folder_migration_core.lua, migrate.lua.
- platform-lua: hook_supervisor.lua, keyboard_hook.lua, atspi_focus_watch.lua, macOS synthetic_input.lua.
- hotstrings-linux-daemon: ergopti_hotstrings.lua (configuration owned by session_01PC2jcp8CcCMPZYsNpm1GVG).
- tools-codegen: codegen-app-categories.cjs. web-packages: android/tools/build-apk.cjs, make-assets.mjs. tools-maintainer-mutation: svelte-site/browser.mjs. tools-diagnostics-python: windows_update_proof.py. What comes back after the removed equivalents is not judged there.
- metrics-windows backup.ahk line 166 (re-anchored entry) and process-windows shell_runner.ahk lines 2888 and 2918 (removed entry).
- Web: layout_editor/editor_view.js in full, editor_page.js lines 3425-3445, 3525-3545, 5830-5842 (web-layout-editor.in-memory.json); metrics_apps/helpers.js lines 80-150.

## To do at the join

- Merge integration-23. workflows Windows runner.ahk: take the version of this branch, keep test_runner_fired_deadline.ahk and test_runner_raising.ahk in the lists. In test_workflow_failed_start.ahk, « a start that raises once the run began keeps its listener » and « a nested start that raises once the child began keeps its records » pin the old fault: replace them by the repaired behaviour. Then measure runner.ahk again. On 1b423c047e, before 3bff82e841, that join gave 33 survivors of 703, the 33 written equivalents.
- migrate_records.ahk: the bracket in a bare value (`bad = 1 [`) is repaired by 7975379208 of mutation/settings-windows-fin, NOT on this branch. Joined with the version comment (bee1c171ce) it gave 60 of 60 tests under Wine; that was before d9057bbd93 rewrote how the comment is read. Conflicts: run_all.ahk (keep both), the fixture README, generated site files.

## Seen, not fixed

- updater-windows.mutation.json: 2 entries for self_update.ahk name text that is gone (another lot).
- token_crypto.lua: a deadline timer stays armed (harmless, on the lot page).
- MLX: a reset during a pause may leave the resume without anything to restore (read in the code, not reproduced).
- The Linux AI choices that need a decision are in TODO.md of this branch.

## To try on a real machine (nothing was tried on one)

Windows (TODO-tests-windows.md)
- A workflow whose step fails to start, and one that runs another workflow which fails: both end at once with a notice, and start again.
- An old config.toml with a comment beside schema_version: the comment is still there after the migration.

macOS (TODO-tests-macos.md)
- Screen time: a « Healthcare fitness » and a « Puzzle games » application are filed under a translated type.
- MLX: pause and resume the script several times while the model loads: nothing is sent during the pause, the model becomes ready after the last resume.
- Typing goes on when the disk is full and the log cannot be written.

Linux (TODO-tests-linux.md)
- A suggestion with the reading of the screen on, then accepted, then another at once.
- A model download that fails, then « Retry »: one download only.

Browser
- Layout editor: text typed in an open panel stays when an edit is made elsewhere, with undo too.
