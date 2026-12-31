# Mutation lot: repairs_lua_web_b

Repairs left by `mutation/repairs_lua_web`, on the branch of the same name with `_b`. Rules: [README.md](README.md). What is seen, not fixed, or to try on a real machine is in `replay/repairs_lua_web_b/left.md` on the branch `coordination`.

## Result

31 December (Paris time), tool d06cc7883d, on 116676771e or d9057bbd93; the text of each measured file is the same on both.

| Source                                                                    | Mutants |   Score | Open |
| ------------------------------------------------------------------------- | ------: | ------: | ---: |
| macOS `ai/ui/menu/{init,layout,profiles_manager}.lua`                     |   3,945 |   100 % |    0 |
| macOS `ai/ui/menu/panels/{save_notice,agent_panel}.lua`                   |     487 |   100 % |    0 |
| `workflows/src/common/engine/runner.lua`                                  |     185 |   100 % |    0 |
| macOS `core/text/engine/toml/record_editor.lua`                           |     269 |   100 % |    0 |
| macOS `ai/ui/menu/models/manager_mlx.lua`                                 |     819 |   100 % |    0 |
| `metrics/src/macos/engine/reader/export.lua`                              |     960 |   100 % |    0 |
| macOS `engine/api/{mlx,remote}.lua`, whole, then the lines changed since  |   5,918 | 99.70 % |    2 |
| Linux `local_servers/model_download.lua`, whole, then the lines changed   |     994 | 98.97 % |    1 |
| Linux `ai/ui/menu/{agent_rows,llm}.lua`, `prediction/engine.lua`          |   8,044 | 99.95 % |    4 |
| `word_downloads.lua`, `legacy_folder_migration_core.lua`, `migrate.lua`   |   3,650 |   100 % |    0 |
| Linux `hook_supervisor.lua`, `keyboard_hook.lua`, `atspi_focus_watch.lua` |   8,667 | 99.95 % |    4 |

The percentage is the one of the whole run; the last column is what stays open after the changed lines were judged again.

## Open survivors

- `mlx.lua` 844, second `true` to `false`; 1236, fifth `_warmup_active = false` removed.
- `model_download.lua` 481, second `or` to `and`.
- `prediction/engine.lua` 433, `_offer_notified = false` removed, and its `false` to `true`; 1199, `publish()` removed; 3563, `_on_output` to `true`.
- `atspi_focus_watch.lua` 270, `or` to `and`.
- `keyboard_hook.lua` 1613, `owners[key] = nil` removed; 2010, the condition to `false`, and its second `or` to `and`.
- Entries to take out or move: 1 of `llm.lua` in `ai-linux`, 21 of `keyboard_hook.lua` in `platform-lua` (`STALE equivalent` in the log).

## Still to measure

```sh
export XDG_RUNTIME_DIR=$(mktemp -d)
run() { node tools/mutation/run.cjs tools/mutation/modules/$1.mutation.json "--file=$2" --workers=4 --check-equivalents --rejudge-survivors; }
run platform-lua apps/ergoptia/src/macos/platform/input/synthetic_input.lua
run hotstrings-linux-daemon apps/ergoptia/src/linux/ergopti_hotstrings.lua
run tools-codegen tools/codegen/metrics/codegen-app-categories.cjs
run web-packages 'apps/ergoptia/src/android/tools/*'
run tools-maintainer-mutation tools/mutation/modules/svelte-site/browser.mjs
run tools-diagnostics-python tools/diagnostics/windows_update_proof.py
run actions-workflows-lua packages/features/workflows/src/common/engine/owner.lua
node tools/mutation/in-memory/run.cjs web-layout-editor.in-memory.json --file=editor_view.js
```

Then, their changed lines alone being enough: `editor_page.js` (same in-memory lot), `metrics_apps/helpers.js`, `migrate_records.ahk` (`settings-windows`), the Windows `runner.ahk` (`actions-workflows-windows`), `backup.ahk` line 166 (`metrics-windows`), `shell_runner.ahk` lines 2888 and 2918 (`process-windows`).
