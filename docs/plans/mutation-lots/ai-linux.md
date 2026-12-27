# Mutation lot ai-linux: handover

Branch `mutation/ai-linux`. Scope: `packages/services/ai/src/linux` except
`engine/local_servers` and `engine/ollama` (moved to `mutation/ai-linux-servers`),
and `apps/ergoptia/src/linux/ai/ui`. Lane `linux`, configuration
`tools/mutation/modules/ai-linux.mutation.json`.

## Progress (27 December, 09:35 Paris; paused, nothing runs)

Branch `mutation/ai-linux-end`, from `dev` `3d92237fb0`. The sections below are those of the
first session; this one is the present state. Scores from the tool, provisional: a claim of
equivalence counts only after a second reader has tried to break it.

| File                                                                                                                                                                                   | State                                                                                                                                                                           |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `menu/agent`, `menu/config_guard`, `vision_parameter_prompt`, `enable_refusal`, `prompt_editor/bridge`, `menu/agent_rows`, `display_settings`, `learning`, `scope`, `enable_admission` | 100 %                                                                                                                                                                           |
| `menu/parent`, `menu/local_server_rows`, `prediction/translation`, `engine/bridge`                                                                                                     | 1 open each                                                                                                                                                                     |
| `model_browser/bridge`                                                                                                                                                                 | 1063 of 1083, 20 open                                                                                                                                                           |
| `agent/connectors`                                                                                                                                                                     | 693 of 728, 35 open                                                                                                                                                             |
| `settings/settings`, `navigation_settings`, `trigger_settings`, `agent_settings`, `profile_settings`, `preferences`                                                                    | closed by hand probe, second reading done (3 of 40 claims refuted), tool run stopped at 379 of the 2,133 left                                                                   |
| `menu/backend_rows`                                                                                                                                                                    | 888 of 891, 3 open                                                                                                                                                              |
| `menu/llm`                                                                                                                                                                             | every survivor listed killed by hand or claimed; no complete tool run                                                                                                           |
| `prediction/engine`                                                                                                                                                                    | lines 1 to 700: 603 of 633 killed (the other 30 are open or listed as equivalent); 701 to 1300: 582 of 834, stopped part way; 1301 to 4735 never measured on the present source |
| `api/api_remote`, `api/api_ollama`, `prediction/vision_request`                                                                                                                        | tests finished, judged by hand with chosen tests: every survivor is claimed; no tool run                                                                                        |
| `api/context`, `api/backend_brands`, `error_log`, `display_budget`                                                                                                                     | 100 %, measured again                                                                                                                                                           |

Bugs fixed: a key a provider repeats in its refusal reached the log and the messages, on the
three systems (63ffbb4ca3, 3d2283cc1c, 9b44035f9b); a shortcut or a typed trigger waited for the
interval meant for typing (e6848e69b7); a list of excluded apps this build cannot read was
replaced (5a25b84409); a reply that comes twice was delivered twice (a02a2915c1); deleting a prompt
erased one this build cannot read (108b43f3fd); an excluded application that was not saved said
nothing (94076e2d05).

Equivalents: 50 entries named several mutants each and could hide survivors; they are removed
(2da01acf65) and the 100 % of `scope`, `agent_rows`, `prompt_editor` and `llm` is measured again.

Measuring: every test runs through the runner's manifests, so registering one test makes the
coverage of the 1,412 others stale; take the manifests out of `LuaLane.stateOf` in a preload, and
load `nearest-killers.cjs` (branch `coordination`) before the tool.

To resume:

- `ai-linux.claims.tsv` holds the claims of equivalence nobody has read a second time. They are not
  in the configuration: try to break each one first. Its column `survived` says which tests it
  survived.
- `prediction/engine`: run lines 1 to 700 again (`e06ee7ce82` aims at 633, 697 and 700), then go on
  from 701. Leave the file unchanged meanwhile, or its verdicts are lost. Open and observable: 3543
  (`_on_output` as `true`) and 655 (`_debounce.plan:on_cancel()` removed). Thought equivalent, not
  claimed: 323, 360, 365, 440, 689.
- `api_remote` and `vision_request`: judge the code of `a02a2915c1` (`once()`, `poster()`).
- `backend_rows`, `agent_rows`, `prompt_editor/bridge`, `menu/llm` and `scope`: measure again after
  the broad entries went away.
- The JSON files changed by the key repair make older coverage stale.

Seen, not repaired: the rows named in `TODO.md`; dead code in `model_browser/bridge`
(`add_model` and `actions` set twice), in `menu/llm` (`rows` of `llm_display_trailing`, always empty)
and in `connectors` (`constructing`); in `api_ollama`, a runtime check that would itself call
`cancel()` still delivers the answer (the present one never does).

## State

- 12 of 36 files at 100 % on a tool run; 9 never measured.
- 361 survivors open on the measured files. Older figures are upper bounds:
  tests added since were not all re-run through the tool.
- `ai-linux.survivors.tsv` lists every survivor of each file's last run with its
  the `file` column using the configuration's placeholders, and its
  state: `survived` (open), `equivalent-recorded` (proof now in the
  configuration), `killed-by-later-test` (applied by hand against the newer
  tests), `new-test-not-rerun`.
- Not judged: the files marked "not measured" below have no verdict in any
  report (`settings/agent_settings` and `settings/navigation_settings` were
  interrupted part way; their judged mutants are in the cache).

## Decisions taken

- No check that protects what the user saved (API entries, keys, settings,
  history) leaves the code because no test reaches it (parent's rule).
- A shipped change gets its own `fix`/`refactor` commit, never inside a test
  commit.
- An invalid saved AI value is not refused by a scope reset: it is reported,
  dropped from the candidate, and the file stays in the backup.
  `test_scope_source_validation.lua` holds that.
- The shared Lua reply parser is left to the lot that is fixing it.

## Pitfalls

- `engine/` is mounted byte for byte into `apps/ergoptia/src/linux/ai/engine`:
  edit both.
- New tests are registered in `tests/manifests/ai.lua`.
- The site generators count tracked files: `git add` new tests before running
  `codegen-site-content.cjs` and `codegen-site-data-keys.cjs`, then commit both
  JSON files.
- `ahk-home-row-live` can miss a timed stream when the machine is loaded: do not
  measure while a push runs.
- A Windows AHK run can leave `.ergopti_native_retirement_child_*.ahk` in
  `apps/ergoptia/src/windows/tests` of the push worktree; `check-scans` then
  fails. Delete them.
- `xkb_source_probe/test_lifetimes.lua` ("lets a retired source go while the
  display stays open") failed once inside its shard and passed alone and on
  replay; not part of this lot, not changed.
- `list` providers of the shared menu renderer treat `nil` and `{}` alike, and a
  disabled row gets no handler: several menu mutants are equivalent for that.
- A full run of the large files takes hours; a background command stops at two,
  and the verdict cache lets a rerun carry on.
- A hand probe (apply one survivor in a spare worktree, run only the new tests)
  is far faster than the tool while writing tests.

## Verdict cache

The `.mutation-cache` of this session is not pushed: see the session's report.

## Scores

| File                                                                     | Score at its last run | Open survivors | Not judged | Measure                                                  |
| ------------------------------------------------------------------------ | --------------------- | -------------- | ---------- | -------------------------------------------------------- |
| `packages/services/ai/src/linux/engine/settings/error_log.lua`           | 100.00 % of 27        | 0              | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/menu/agent.lua`                           | 100.00 % of 18        | 0              | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/vision_parameter_prompt.lua`              | 100.00 % of 44        | 0              | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/api/context.lua`                  | 100.00 % of 60        | 0              | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/menu/parent.lua`                          | 97.88 % of 471        | 10             | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/menu/agent_rows.lua`                      | 91.94 % of 273        | 2              | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/menu/config_guard.lua`                    | 100.00 % of 24        | 0              | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/menu/local_server_rows.lua`               | 96.91 % of 162        | 5              | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/api/backend_brands.lua`           | 100.00 % of 51        | 0              | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/scope.lua`                        | 96.92 % of 130        | 0              | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/model_browser/bridge.lua`                 | 94.64 % of 1083       | 58             | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/prediction/translation.lua`       | 99.37 % of 159        | 1              | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/enable_refusal.lua`                       | 100.00 % of 116       | 0              | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/settings/enable_admission.lua`    | 99.06 % of 212        | 0              | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/menu/llm.lua`                             | 98.51 % of 1777       | 26             | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/agent/connectors.lua`             | 87.36 % of 729        | 92             | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/prompt_editor/bridge.lua`                 | 99.26 % of 407        | 3              | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/agent/learning.lua`               | 98.31 % of 300        | 5              | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/bridge.lua`                       | 99.44 % of 179        | 1              | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/prediction/display_budget.lua`    | 100.00 % of 26        | 0              | 0          | current run                                              |
| `apps/ergoptia/src/linux/ai/ui/menu/backend_rows.lua`                    | 98.43 % of 891        | 14             | 0          | current run                                              |
| `packages/services/ai/src/linux/engine/settings/agent_settings.lua`      | -                     | -              | all        | not measured                                             |
| `packages/services/ai/src/linux/engine/prediction/vision_request.lua`    | -                     | -              | all        | not measured                                             |
| `packages/services/ai/src/linux/engine/settings/display_settings.lua`    | 94.12 % of 136        | 8              | 0          | older run, before the later tests                        |
| `packages/services/ai/src/linux/engine/settings/trigger_settings.lua`    | -                     | -              | all        | not measured                                             |
| `packages/services/ai/src/linux/engine/settings/navigation_settings.lua` | -                     | -              | all        | not measured                                             |
| `packages/services/ai/src/linux/engine/settings/settings.lua`            | -                     | -              | all        | not measured                                             |
| `packages/services/ai/src/linux/engine/settings/profile_settings.lua`    | -                     | -              | all        | not measured                                             |
| `packages/services/ai/src/linux/engine/api/api_ollama.lua`               | -                     | -              | all        | not measured                                             |
| `packages/services/ai/src/linux/engine/preferences.lua`                  | -                     | -              | all        | not measured                                             |
| `packages/services/ai/src/linux/engine/api/api_remote.lua`               | -                     | -              | all        | not measured                                             |
| `packages/services/ai/src/linux/engine/prediction/engine.lua`            | 95.28 % of 5907       | 136            | 0          | full run at fcbd2ca87, older than the later engine tests |
| `packages/services/ai/src/linux/engine/settings/profiles.lua`            | 100.00 % of 205       | 0              | 0          | full run                                                 |
| `packages/services/ai/src/linux/engine/settings/api_entries.lua`         | 100.00 % of 1001      | 0              | 0          | full run                                                 |
| `packages/services/ai/src/linux/engine/settings/api_token_store.lua`     | 100.00 % of 621       | 0              | 0          | full run                                                 |
| `packages/services/ai/src/linux/engine/settings/api_key_migration.lua`   | 100.00 % of 212       | 0              | 0          | full run                                                 |

## What each open survivor needs

### `apps/ergoptia/src/linux/ai/ui/menu/parent.lua` (10 open)

- `module level` line 14, `local LOG = "ai.ui.menu.parent"`: assert the exact value of this string (`"ai.ui.menu.parent"`→`""`).
- `api_method` line 71, `for key in next, meta do if key ~= "__index" then return nil end end`: a case where this value or guard changes the outcome (`key ~= "__index"`→`false`).
- `rows` line 116, `local count, maximum = 0, 0`: a case at the boundary of this comparison or count (`0`→`1`).
- `enabled` line 131, `if type(getter) ~= "function" then return nil end`: a case where the condition decides and the other branch is visible (`type(getter) ~= "function"`→`false`).
- `enabled` line 137, `if type(getter) ~= "function" then return nil end`: a case where the condition decides and the other branch is visible (`type(getter) ~= "function"`→`false`).
- `unpaused` line 150, `if type(getter) ~= "function" then return false end`: a case where the condition decides and the other branch is visible (`type(getter) ~= "function"`→`false`).
- `M.begin` line 205, `for _, method in ipairs({ "get_root", "group_row", "build", "render_rows", "template_rows"`: assert the exact value of this string (`"build"`→`""`, `"render_rows"`→`""`, `"template_rows"`→`""`).
- `current` line 230, `if not rawequal(api_method(renderer, method), owner) then return false end`: a case where the condition decides and the other branch is visible (`not rawequal(api_method(render`→`false`).

### `apps/ergoptia/src/linux/ai/ui/menu/agent_rows.lua` (2 open)

- `fill` line 47, `return (template:gsub("{(%d+)}", function(index) return tostring(values[tonumber(index)] o`: assert the exact value of this string (`""`→`"mutated"`).
- `agent_system_off_ready` line 92, `if not off then return current_label, nil end`: a case where the condition decides and the other branch is visible (`not off`→`false`).

### `apps/ergoptia/src/linux/ai/ui/menu/local_server_rows.lua` (5 open)

- `module level` line 11, `local LOG = "ai.ui.menu.local_server_rows"`: assert the exact value of this string (`"ai.ui.menu.local_server_rows"`→`""`).
- `pause_state` line 28, `if type(context) ~= "table" then return nil end`: a case where the condition decides and the other branch is visible (`type(context) ~= "table"`→`false`).
- `admit` line 38, `if type(context) ~= "table" or not page_owned() then return false end`: a case where the condition decides and the other branch is visible (`type(context) ~= "table" or no`→`false`).
- `admit` line 40, `or type(llm.can_configure_local_servers) ~= "function" then return false end`: a case where exactly one operand holds (`or`→`and`).
- `ai_on` line 47, `if type(llm.is_enabled) ~= "function" then return false end`: a case where the condition decides and the other branch is visible (`type(llm.is_enabled) ~= "funct`→`false`).

### `apps/ergoptia/src/linux/ai/ui/model_browser/bridge.lua` (58 open)

- `module level` line 22, `local LOG = "bridge.model_browser"`: assert the exact value of this string (`"bridge.model_browser"`→`""`).
- `strip` line 71, `if k ~= "run" and k ~= "actions" then copy[k] = v end`: assert the exact value of this string (`"actions"`→`""`).
- `strip` line 74, `if type(item.run) == "function" then store[key] = item.run end`: a case where the condition decides and the other branch is visible (`type(item.run) == "function"`→`true`).
- `strip` line 79, `if type(action.run) == "function" then store[key .. "\0" .. action.id] = action.run end`: a case where the condition decides and the other branch is visible (`type(action.run) == "function"`→`true`).
- `build_payload` line 116, `if force_unknown then models, inventory_known = {}, false`: assert the effect of this statement (`models, inventory_known = {}, `→`do end`, `false`→`true`).
- `build_payload` line 120, `if not ok then models, inventory_known, inventory_identity = {}, false, nil end`: a case where the condition decides and the other branch is visible (`not ok`→`false`, `models, inventory_known, inven`→`do end`, `false`→`true`).
- `build_payload` line 135, `if tag then in_catalogue[normalise_name(tag)] = true end`: a case where the condition decides and the other branch is visible (`tag`→`true`).
- `build_payload` line 148, `for _, row in ipairs(api.rows) do if row.current then api_active = row.name end end`: a case where this value or guard changes the outcome (`row.current`→`true`).
- `is_installed` line 162, `end, extra_rows = custom, add_model = (blocked == nil and ollama_ok) or nil }),`: a case at the boundary of this comparison or count (`==`→`~=`, `and`→`or`, `or`→`and`).
- `is_installed` line 167, `extra_rows = strip(api.rows, runs, "api"), actions = strip(api.tools, runs, "tool") }),`: assert the exact value of this string (`"tool"`→`""`).
- `is_installed` line 174, `b.actions = strip(api.tools, runs, "tool")`: assert the exact value of this string (`"tool"`→`""`).
- `is_installed` line 181, `elseif b.id == "mtplx" then`: a case where this value or guard changes the outcome (`b.id == "mtplx"`→`true`).
- `is_installed` line 195, `rows[(row.backend or "") .. "\0" .. row.name] = row`: assert the exact value of this string (`""`→`"mutated"`).
- `inventory_current` line 223, `if not known then return true end`: a case where the condition decides and the other branch is visible (`not known`→`false`, `true`→`false`).
- `push_payload` line 231, `frame.projection_serial = (frame.projection_serial or 0) + 1`: a case at the boundary of this comparison or count (`0`→`1`, `+`→`-`, `1`→`2`).
- `owned_projection` line 236, `if not owned_projection() then return false, nil end`: a case where the condition decides and the other branch is visible (`not owned_projection()`→`false`).
- `owned_projection` line 238, `if not owned_projection() then return false, nil end`: a case where the condition decides and the other branch is visible (`not owned_projection()`→`false`).
- `owned_projection` line 240, `if not ok_json or type(encoded) ~= "string" or not owned_projection() then return false, n`: a case where the condition decides and the other branch is visible (`not ok_json or type(encoded) ~`→`false`, `or`→`and`, `or`→`and`).
- `next_listing` line 267, `if type(queue) ~= "table" or #queue == 0 or not projection_current(frame) then return fals`: a case where the condition decides and the other branch is visible (`false`→`true`).
- `next_listing` line 279, `if not projection_current(frame) then return false end`: a case where the condition decides and the other branch is visible (`not projection_current(frame)`→`false`, `false`→`true`).
- `next_listing` line 285, `return true`: assert the boolean handed back or stored (`true`→`false`).
- `start_listings` line 295, `or type(port.list) ~= "function" then return false end`: assert the boolean handed back or stored (`false`→`true`).
- `capture_projection` line 308, `or context.app_name ~= APP_NAME or context.epoch ~= _page_epoch or context.document_owner `: a case where exactly one operand holds (`or`→`and`).
- `capture_projection` line 324, `if type(state.llm[name]) == "function" then frame.llm_ports[name] = state.llm[name] end`: a case where the condition decides and the other branch is visible (`type(state.llm[name]) == "func`→`true`).
- `capture_projection` line 332, `return frame`: a case where this value or guard changes the outcome (`frame`→`nil`).
- `changed` line 396, `Logger.warn(LOG, "Refused installing Ollama from the page: it is not offered now.")`: assert the effect of this statement (`Logger.warn(LOG, "Refused inst`→`do end`).
- `changed` line 400, `Logger.info(LOG, "Installing Ollama from the model selector page through the AI enable.")`: assert the effect of this statement (`Logger.info(LOG, "Installing O`→`do end`).
- `ollama_ready` line 424, `Logger.warn(LOG, "Model selector action '%s' refused: Ollama cannot run now.", tostring(pa`: assert the effect of this statement (`Logger.warn(LOG, "Model select`→`do end`).
- `ollama_ready` line 429, `Logger.warn(LOG, "Refused adding '%s': not a valid Ollama name.", payload.name)`: assert the effect of this statement (`Logger.warn(LOG, "Refused addi`→`do end`).
- `installed_now` line 462, `if not projection_current(frame) then return nil end`: a case where the condition decides and the other branch is visible (`not projection_current(frame)`→`false`).
- `installed_now` line 464, `if not ok or known ~= true or type(models) ~= "table" or frame.inventory_known ~= true`: a case where exactly one operand holds (`or`→`and`, `or`→`and`, `or`→`and`).
- `installed_now` line 465, `or not rawequal(identity, frame.inventory_identity) or not projection_current(frame) then `: a case where exactly one operand holds (`or`→`and`).
- `installed_now` line 470, `if not ok or known ~= true or type(models) ~= "table" or not rawequal(identity, frame.inve`: a case where exactly one operand holds (`or`→`and`, `or`→`and`).
- `installed_now` line 475, `if normalise_name(model) == target then return retained(frame) and true or nil end`: a case where exactly one operand holds (`and`→`or`).
- `installed_now` line 477, `if not retained(frame) then return nil end`: a case where the condition decides and the other branch is visible (`not retained(frame)`→`false`).
- `installed_now` line 511, `if row.installed ~= true or not _bound or type(_bound.delete_model) ~= "function" or live_`: a case where exactly one operand holds (`or`→`and`).
- `installed_now` line 520, `Logger.warn(LOG, "Refused model source URL outside the active catalogue.")`: assert the effect of this statement (`Logger.warn(LOG, "Refused mode`→`do end`).
- `M.on_download_progress` line 544, `if not ok_json or type(encoded) ~= "string" then return false end`: a case where the condition decides and the other branch is visible (`not ok_json or type(encoded) ~`→`false`, `or`→`and`, `false`→`true`).
- `M.bind` line 583, `error("model_browser bridge bind requires dialogs and delete_model", 2)`: assert the exact value of this string (`"model_browser bridge bind req`→`""`, `2`→`3`).
- `M.bind` line 586, `if type(options[name]) ~= "function" then error("model_browser bridge bind requires " .. n`: assert the exact value of this string (`"model_browser bridge bind req`→`""`, `2`→`3`).

### `packages/services/ai/src/linux/engine/prediction/translation.lua` (1 open)

- `M.choices` line 138, `local at = template:find("{1}", 1, true)`: assert the boolean handed back or stored (`true`→`false`).

### `apps/ergoptia/src/linux/ai/ui/menu/llm.lua` (26 open)

- `ports_current` line 59, `if not root_ok or type(root) ~= "string" or not ports_current() then return nil end`: a case where exactly one operand holds (`or`→`and`).
- `current` line 180, `if not current() then return false end`: a case where the condition decides and the other branch is visible (`not current()`→`false`).
- `privacy_snapshot` line 323, `if type(revision) ~= "number" or revision ~= revision or revision == math.huge`: a case where exactly one operand holds (`or`→`and`).
- `changed` line 423, `if not ok_profiles then return {} end`: a case where this value or guard changes the outcome (`{}`→`nil`).
- `auto_profile` line 500, `if not create_ready() then return false end`: a case where the condition decides and the other branch is visible (`not create_ready()`→`false`).
- `child_ready` line 541, `if type(ProfileSettings.list_user) ~= "function" then return false end`: a case where the condition decides and the other branch is visible (`type(ProfileSettings.list_user`→`false`).
- `action` line 626, `["llm_profile_overrides_present"] = function() return #clear_rows > 0 end,`: a case at the boundary of this comparison or count (`>`→`>=`).
- `action` line 633, `[require("settings.engine.keys").COMMAND.LLM_PROFILE_CLONE] = function() return open_edito`: assert the boolean handed back or stored (`true`→`false`).
- `action` line 645, `if not rows then return {} end`: a case where this value or guard changes the outcome (`{}`→`nil`).
- `action` line 650, `if not override_rows then return {} end`: a case where this value or guard changes the outcome (`{}`→`nil`).
- `info_bar_snapshot` line 779, `["llm_display_leading"] = function() return {} end,`: a case where this value or guard changes the outcome (`{}`→`nil`).
- `info_bar_snapshot` line 780, `["llm_display_remaining"] = function() return {} end,`: a case where this value or guard changes the outcome (`{}`→`nil`).
- `info_bar_snapshot` line 781, `["llm_display_trailing"] = function() return rows end,`: a case where this value or guard changes the outcome (`rows`→`nil`).
- `action` line 828, `and type(definition.i18n) == "string" and definition.i18n ~= ""`: assert the exact value of this string (`""`→`"mutated"`).
- `action` line 836, `if not definition then return {} end`: a case where this value or guard changes the outcome (`{}`→`nil`).
- `action` line 845, `if not definition then return {} end`: a case where this value or guard changes the outcome (`{}`→`nil`).
- `llm_ollama_absent` line 987, `return { items = child_rows, disabled = not enabled or nil }`: a case where exactly one operand holds (`or`→`and`).
- `llm_ollama_absent` line 1006, `if not row then return {} end`: a case where the condition decides and the other branch is visible (`not row`→`false`, `{}`→`nil`).
- `suggestion_count_row` line 1017, `if not ok_profiles then`: a case where the condition decides and the other branch is visible (`not ok_profiles`→`false`).
- `suggestion_count_row` line 1018, `Logger.error(LOG, "LLM profile settings unavailable — the suggestion count row cannot be b`: assert the effect of this statement (`Logger.error(LOG, "LLM profile`→`do end`).
- `action` line 1039, `disabled = not enabled or nil,`: a case where exactly one operand holds (`or`→`and`).
- `action` line 1050, `if not ok_profiles then`: a case where the condition decides and the other branch is visible (`not ok_profiles`→`false`).
- `action` line 1053, `return {}`: a case where this value or guard changes the outcome (`{}`→`nil`).
- `action` line 1058, `return {}`: a case where this value or guard changes the outcome (`{}`→`nil`).
- `generation_ready` line 1173, `return {}`: a case where this value or guard changes the outcome (`{}`→`nil`).

### `packages/services/ai/src/linux/engine/agent/connectors.lua` (92 open)

- `module level` line 36, `local LOG = "ai.engine.agent.connectors"`: assert the exact value of this string (`"ai.engine.agent.connectors"`→`""`).
- `retire_job` line 66, `if job.constructing or job.uncertain or not _jobs[job] or not job.operation then return en`: a case where exactly one operand holds (`or`→`and`).
- `retire_job` line 70, `if _stopping or not job.result then return end`: a case where the condition decides and the other branch is visible (`_stopping or not job.result`→`false`, `or`→`and`).
- `retire_job` line 76, `if not delivered then pcall(Logger.error, LOG, "Agent connector completion callback failed`: a case where the condition decides and the other branch is visible (`not delivered`→`true`).
- `list_executables` line 126, `while at <= #output do`: a case at the boundary of this comparison or count (`<=`→`<`).
- `list_executables` line 127, `local finish = output:find("\0", at, true)`: assert the boolean handed back or stored (`true`→`false`).
- `has_command` line 152, `has_command = function(name) return ShellRunner.has_command(name) end,`: a case where this value or guard changes the outcome (`ShellRunner.has_command(name)`→`nil`).
- `write_file` line 156, `if not fh then return false, nil, nil, false end`: a case where this value or guard changes the outcome (`false, nil, nil, false`→`nil`).
- `M.tools` line 237, `if _stopping then return {} end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`).
- `M.tools` line 239, `if _stopping then return {} end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`).
- `M.tools` line 244, `if _stopping then return {} end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`).
- `M.tools` line 246, `if _stopping then return {} end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`).
- `M.tools` line 249, `if _stopping then return {} end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`).
- `start_tool` line 290, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `start_tool` line 291, `local job = { what = what, done = on_done, constructing = true }`: assert the boolean handed back or stored (`true`→`false`).
- `authorized` line 298, `retire_job(job)`: assert the effect of this statement (`retire_job(job)`→`do end`).
- `authorized` line 301, `if not called then`: a case where the condition decides and the other branch is visible (`not called`→`false`).
- `authorized` line 302, `job.uncertain = true`: assert the effect of this statement (`job.uncertain = true`→`do end`, `true`→`false`).
- `authorized` line 308, `if not _stopping then on_done(false, string.format("%s could not start: %s", what, tostrin`: a case where the condition decides and the other branch is visible (`not _stopping`→`true`).
- `authorized` line 312, `if type(operation) ~= "table" then job.uncertain = true; return false end`: assert the effect of this statement (`job.uncertain = true`→`do end`, `true`→`false`).
- `authorized` line 321, `if _stopping then pcall(job.cancel, operation) end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `pcall(job.cancel, operation)`→`do end`).
- `start_desktop` line 334, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `start_desktop` line 338, `if not _desktop_jobs[job] then return end`: a case where the condition decides and the other branch is visible (`not _desktop_jobs[job]`→`false`).
- `start_desktop` line 356, `if not _stopping then on_done(false, string.format("%s could not start: %s", executable, t`: a case where the condition decides and the other branch is visible (`not _stopping`→`true`).
- `start_desktop` line 359, `job.operation = operation`: assert the effect of this statement (`job.operation = operation`→`do end`).
- `open_ics` line 370, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_ics` line 372, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_ics` line 378, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_ics` line 388, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_ics` line 390, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_ics` line 396, `if type(remove_owned) == "function" then pending.remove_owned = remove_owned end`: a case where the condition decides and the other branch is visible (`type(remove_owned) == "functio`→`true`).
- `open_ics` line 397, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_ics` line 403, `M.cleanup()`: assert the effect of this statement (`M.cleanup()`→`do end`).
- `open_ics` line 408, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_mail` line 418, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_mail` line 435, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_mail` line 436, `Logger.info(LOG, "Opening a mail draft through xdg-email (%d recipient(s)).", #(action.to `: assert the effect of this statement (`Logger.info(LOG, "Opening a ma`→`do end`).
- `open_mail` line 437, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_mail` line 441, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `open_mail` line 442, `Logger.info(LOG, "Opening a mail draft through a mailto: link (xdg-email is not installed)`: assert the effect of this statement (`Logger.info(LOG, "Opening a ma`→`do end`).
- `open_mail` line 443, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `run_tool` line 454, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `run_tool` line 455, `local known = false`: assert the boolean handed back or stored (`false`→`true`).
- `run_tool` line 457, `if candidate == name then known = true end`: a case where the condition decides and the other branch is visible (`candidate == name`→`true`).
- `run_tool` line 459, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `run_tool` line 460, `if known then`: a case where the condition decides and the other branch is visible (`known`→`true`).
- `run_tool` line 466, `if candidate == name then known = true end`: a case where the condition decides and the other branch is visible (`candidate == name`→`true`).
- `run_tool` line 469, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `run_tool` line 476, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `run_tool` line 477, `Logger.info(LOG, "Running an agent tool (%s an input).", input and "with" or "without")`: assert the effect of this statement (`Logger.info(LOG, "Running an a`→`do end`, `and`→`or`, `or`→`and`).
- `run_tool` line 478, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `M.run` line 489, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`).
- `M.run` line 490, `if type(on_done) ~= "function" then error("agent_connectors.run: on_done must be a functio`: a case at the boundary of this comparison or count (`2`→`3`).
- `M.run` line 491, `if type(action) ~= "table" then error("agent_connectors.run: an action is required", 2) en`: a case at the boundary of this comparison or count (`2`→`3`).
- `receive` line 502, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`, `false`→`true`).
- `receive` line 506, `error("agent_connectors.run: unknown action type " .. tostring(kind), 2)`: a case at the boundary of this comparison or count (`2`→`3`).
- `receive` line 509, `_admissions = _admissions - 1`: a case at the boundary of this comparison or count (`1`→`2`).
- `receive` line 510, `if _stopping then M.shutdown() elseif not called or result ~= true then M.cleanup() end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`).
- `receive` line 512, `if _stopping then return false end`: a case where the condition decides and the other branch is visible (`_stopping`→`false`).
- `receive` line 515, `if not delivered then pcall(Logger.error, LOG, "Agent connector completion callback failed`: a case where the condition decides and the other branch is visible (`not delivered`→`true`).
- `M.shutdown` line 533, `if _jobs[job] and job.operation and type(job.cancel) == "function" then`: a case where the condition decides and the other branch is visible (`_jobs[job] and job.operation a`→`true`, `and`→`or`, `and`→`or`).
- `M._set_deps_for_test` line 547, `if _admissions > 0 or next(_jobs) ~= nil or next(_desktop_jobs) ~= nil then error("agent c`: a case at the boundary of this comparison or count (`0`→`1`, `2`→`3`).
- `M._set_deps_for_test` line 549, `_deps = DEFAULT_DEPS`: assert the effect of this statement (`_deps = DEFAULT_DEPS`→`do end`).

### `apps/ergoptia/src/linux/ai/ui/prompt_editor/bridge.lua` (3 open)

- `notify_save_refused` line 87, `if _active_session ~= session or session.settled or type(state) ~= "table"`: a case where exactly one operand holds (`or`→`and`, `or`→`and`).
- `notify_save_refused` line 95, `or session.window_epoch ~= epoch or manager.page_current ~= current`: a case where exactly one operand holds (`or`→`and`).

### `packages/services/ai/src/linux/engine/agent/learning.lua` (5 open)

- `load` line 116, `Logger.error(LOG, "The agent's learning read or close was refused; mutations are blocked."`: assert the effect of this statement (`Logger.error(LOG, "The agent's`→`do end`).
- `load` line 124, `if _load_blocked then`: a case where the condition decides and the other branch is visible (`_load_blocked`→`false`).
- `load` line 125, `Logger.error(LOG, "The agent's learning source could not be preserved; mutations are block`: assert the effect of this statement (`Logger.error(LOG, "The agent's`→`do end`).
- `M.flush` line 197, `Logger.error(LOG, "The agent's learning write or close was refused.")`: assert the effect of this statement (`Logger.error(LOG, "The agent's`→`do end`).
- `M.flush` line 203, `Logger.warn(LOG, "The agent's learning source or staging file changed; save refused.")`: assert the effect of this statement (`Logger.warn(LOG, "The agent's `→`do end`).

### `packages/services/ai/src/linux/engine/bridge.lua` (1 open)

- `M.parse_response` line 201, `if type(response_body) ~= "string" then return nil end`: a case where the condition decides and the other branch is visible (`type(response_body) ~= "string`→`false`).

### `apps/ergoptia/src/linux/ai/ui/menu/backend_rows.lua` (14 open)

- `module level` line 39, `local LOG = "ai.ui.menu.backend_rows"`: assert the exact value of this string (`"ai.ui.menu.backend_rows"`→`""`).
- `report_test` line 131, `Logger.info(LOG, "API test of '%s' found no network (cause %s): %s.", name, tostring(repor`: assert the effect of this statement (`Logger.info(LOG, "API test of `→`do end`).
- `allowed` line 157, `if admit == nil then return true end`: a case where the condition decides and the other branch is visible (`admit == nil`→`false`, `true`→`false`).
- `visible` line 170, `local report = not ok and NetworkFailure.report(network_contract, receipt, Logger, LOG, "A`: assert the exact value of this string (`"API test"`→`""`).
- `page_owned` line 219, `Logger.error(LOG, "API entry address refused: the '%s' value cannot fill it.", optional.fi`: assert the effect of this statement (`Logger.error(LOG, "API entry a`→`do end`).
- `page_owned` line 248, `if not page_owned() then return false end`: a case where the condition decides and the other branch is visible (`not page_owned()`→`false`, `false`→`true`).
- `page_owned` line 258, `if not page_owned() then return false end`: a case where the condition decides and the other branch is visible (`not page_owned()`→`false`).
- `page_owned` line 276, `if chat then`: a case where the condition decides and the other branch is visible (`chat`→`true`).
- `published_current` line 323, `if chat and not published_current() then return false end`: a case where the condition decides and the other branch is visible (`chat and not published_current`→`false`).
- `M.listing_targets` line 412, `Logger.error(LOG, "Remote API modules unavailable — the page lists no provider model.")`: assert the effect of this statement (`Logger.error(LOG, "Remote API `→`do end`).
- `report_save_failure` line 454, `Logger.error(LOG, "Remote API modules unavailable — the page lists no API entry.")`: assert the effect of this statement (`Logger.error(LOG, "Remote API `→`do end`).
- `key_missing_row` line 522, `if not active_commands_ready() then return false end`: a case where the condition decides and the other branch is visible (`not active_commands_ready()`→`false`).

### `packages/services/ai/src/linux/engine/settings/display_settings.lua` (8 open)

- `module level` line 19, `local LOG = "ai.engine.settings.display_settings"`: assert the exact value of this string (`"ai.engine.settings.display_se`→`""`).
- `default_for` line 47, `Logger.error(LOG, "Manifest default for '%s' is unavailable or has the wrong type.", def.p`: assert the effect of this statement (`Logger.error(LOG, "Manifest de`→`do end`).
- `set` line 94, `Logger.error(LOG, "Refused invalid display setting %s=%s.", tostring(name), tostring(value`: assert the effect of this statement (`Logger.error(LOG, "Refused inv`→`do end`).
- `set` line 99, `Logger.error(LOG, "No storage; display setting '%s' was not changed.", name)`: assert the effect of this statement (`Logger.error(LOG, "No storage;`→`do end`).
- `set` line 112, `Logger.error(LOG, "Display setting '%s' could not be persisted; live state is unchanged.",`: assert the effect of this statement (`Logger.error(LOG, "Display set`→`do end`).
- `set` line 120, `Logger.info(LOG, "%s: %s.", name, tostring(value))`: assert the effect of this statement (`Logger.info(LOG, "%s: %s.", na`→`do end`).
- `M.toggle` line 145, `if type(current) ~= "boolean" then return false end`: a case where the condition decides and the other branch is visible (`type(current) ~= "boolean"`→`false`).
- `M._reset` line 157, `_defaults = {}`: assert the effect of this statement (`_defaults = {}`→`do end`).

### `packages/services/ai/src/linux/engine/prediction/engine.lua` (136 open)

- `module level` line 74, `local _offer_notified = false`: assert the boolean handed back or stored (`false`→`true`).
- `module level` line 92, `api_selections = setmetatable({}, { __mode = "k" }), inventory = {} }`: assert the exact value of this string (`"k"`→`""`).
- `SYSTEM_CLOCK` line 142, `local function SYSTEM_CLOCK() return os.time() end`: a case where this value or guard changes the outcome (`os.time()`→`nil`).
- `_debounce.retire` line 297, `if _debounce.retiring[timer] then return false end`: a case where the condition decides and the other branch is visible (`false`→`true`).
- `_debounce.cancel` line 320, `_debounce.plan:on_cancel()`: assert the effect of this statement (`_debounce.plan:on_cancel()`→`do end`).
- `clear_offer` line 427, `if _observers.dismiss and _offer_notified and #_suggestions > 0 and _suggestion_context`: a case at the boundary of this comparison or count (`>`→`>=`).
- `clear_offer` line 437, `_suggestion_context = nil`: assert the effect of this statement (`_suggestion_context = nil`→`do end`).
- `live_config` line 496, `if path then text, status = require("core.text.engine.toml_codec.writer").read_classified(`: a case where the condition decides and the other branch is visible (`path`→`true`).
- `live_override` line 522, `if not _live then return nil end`: a case where the condition decides and the other branch is visible (`not _live`→`false`).
- `schedule` line 582, `if not _debounce.drain_retired() or _runtime_closed or _scope_owner then return false end`: a case where the condition decides and the other branch is visible (`not _debounce.drain_retired() `→`false`, `or`→`and`, `or`→`and`).
- `schedule` line 586, `if decision.action == "cancel" and _pending_trigger then`: a case where exactly one operand holds (`and`→`or`).
- `schedule` line 619, `if _debounce.plan:on_timer(arm.token)[1].action ~= "fire" then return end`: a case where the condition decides and the other branch is visible (`_debounce.plan:on_timer(arm.to`→`false`).
- `schedule` line 634, `if override then M.predict(context, captured, override, true) end`: a case where the condition decides and the other branch is visible (`true`→`false`).
- `schedule` line 638, `_pending_trigger = nil`: assert the effect of this statement (`_pending_trigger = nil`→`do end`).
- `schedule` line 639, `_debounce.plan:on_cancel()`: assert the effect of this statement (`_debounce.plan:on_cancel()`→`do end`).
- `advance_request_epoch` line 660, `_model_consent_owner = nil`: assert the effect of this statement (`_model_consent_owner = nil`→`do end`).
- `M.init` line 679, `Collision.construction = nil`: assert the effect of this statement (`Collision.construction = nil`→`do end`).
- `M.init` line 683, `if _enable_admission and _enable_admission.cancel() ~= true then return false end`: a case where the condition decides and the other branch is visible (`_enable_admission and _enable_`→`false`, `false`→`true`).
- `M.init` line 694, `if _overlay == nil or getmetatable(_overlay) == nil then`: a case where the condition decides and the other branch is visible (`_overlay == nil or getmetatabl`→`true`, `==`→`~=`).
- `M.init` line 727, `_debounce.tone_inflight = nil`: assert the effect of this statement (`_debounce.tone_inflight = nil`→`do end`).
- `M.init` line 731, `M.drop_agent_triage("engine initialised")`: assert the effect of this statement (`M.drop_agent_triage("engine in`→`do end`, `"engine initialised"`→`""`).
- `M.init` line 748, `_pending_trigger = nil`: assert the effect of this statement (`_pending_trigger = nil`→`do end`).
- `profile_display_name` line 892, `if type(label) ~= "string" or label == "" or label == key then return tostring(profile.id)`: a case where exactly one operand holds (`or`→`and`, `""`→`"mutated"`).
- `resolve_system_prompt` line 900, `local max_words = tonumber(params.max_words) or 0`: a case at the boundary of this comparison or count (`0`→`1`).
- `resolve_system_prompt` line 903, `tail = "",`: assert the exact value of this string (`""`→`"mutated"`).
- `admission_current` line 979, `local observed_focus = focus ~= "" and current_focus() or ""`: assert the exact value of this string (`""`→`"mutated"`).
- `admission_current` line 982, `if not admission_current() then return false end`: a case where the condition decides and the other branch is visible (`not admission_current()`→`false`).
- `admission_current` line 1011, `temperature = Settings.get("temperature"),`: assert the exact value of this string (`"temperature"`→`""`).
- `publish` line 1110, `if concurrent.streaming[index] then append_unique(visible, concurrent.streaming[index], 0)`: a case at the boundary of this comparison or count (`0`→`1`).
- `request_current` line 1136, `if _runtime_closed or _scope_owner or epoch ~= _request_epoch then return false end`: a case where the condition decides and the other branch is visible (`_runtime_closed or _scope_owne`→`false`, `or`→`and`, `or`→`and`).
- `finish_answered` line 1170, `if inline and not rewrite and (first.deletes or 0) <= trigger_chars and request_current(fa`: a case where the condition decides and the other branch is visible (`false`→`true`).
- `dispatch` line 1206, `if not request_current(false) then return end`: a case where the condition decides and the other branch is visible (`not request_current(false)`→`false`, `false`→`true`).
- `dispatch` line 1213, `cancel_timer = _scheduler.cancel`: assert the effect of this statement (`cancel_timer = _scheduler.canc`→`do end`).
- `dispatch` line 1216, `if _rate_timer ~= timer then`: a case where the condition decides and the other branch is visible (`_rate_timer ~= timer`→`false`).
- `dispatch` line 1225, `_debounce.own(timer, cancel_timer)`: assert the effect of this statement (`_debounce.own(timer, cancel_ti`→`do end`).
- `dispatch` line 1242, `if _agent_triage and _agent_triage.chat.module == backend then`: a case where the condition decides and the other branch is visible (`_agent_triage and _agent_triag`→`false`, `==`→`~=`).
- `dispatch` line 1243, `M.drop_agent_triage("a prediction needs the backend")`: assert the effect of this statement (`M.drop_agent_triage("a predict`→`do end`, `"a prediction needs the backen`→`""`).
- `attempts_remain` line 1408, `if concurrent.inflight == 0 and request_current(false) then`: a case where the condition decides and the other branch is visible (`false`→`true`).
- `attempts_remain` line 1416, `if not refill and request_index < requested and request_current(false) then dispatch() end`: a case where the condition decides and the other branch is visible (`false`→`true`).
- `attempts_remain` line 1420, `_inflight_backend = nil`: assert the effect of this statement (`_inflight_backend = nil`→`do end`).
- `attempts_remain` line 1423, `if not request_current(false) then return end`: a case where the condition decides and the other branch is visible (`false`→`true`).
- `start_live` line 1598, `local count = prompt.num_predictions or ProfileSettings.get(require("settings.engine.keys"`: a case where exactly one operand holds (`or`→`and`, `or`→`and`, `1`→`2`).
- `start_live` line 1600, `local at = template:find("{1}", 1, true)`: assert the boolean handed back or stored (`true`→`false`).
- `M.toggle_live` line 1612, `if _runtime_closed or _scope_owner then return false end`: a case where the condition decides and the other branch is visible (`_runtime_closed or _scope_owne`→`false`, `or`→`and`).
- `M.drop_tone` line 1687, `_tone_generation = _tone_generation + 1`: a case at the boundary of this comparison or count (`+`→`-`, `1`→`2`).
- `finish_tone` line 1722, `_tone_generation = _tone_generation + 1`: a case at the boundary of this comparison or count (`+`→`-`, `1`→`2`).
- `captured` line 1854, `return false`: assert the boolean handed back or stored (`false`→`true`).
- `send` line 1876, `if _runtime_closed or _scope_owner or generation ~= _tone_generation then return end`: a case where the condition decides and the other branch is visible (`_runtime_closed or _scope_owne`→`false`, `or`→`and`, `or`→`and`).
- `discard_capture` line 1910, `return false`: assert the boolean handed back or stored (`false`→`true`).
- `open_offer` line 1961, `_debounce.cancel()`: assert the effect of this statement (`_debounce.cancel()`→`do end`).
- `open_offer` line 1963, `if superseded or _predicting or #_suggestions > 0 then M.dismiss() end`: a case where the condition decides and the other branch is visible (`superseded or _predicting or #`→`true`, `>`→`>=`).
- `open_offer` line 1971, `_offer_notified = false`: assert the effect of this statement (`_offer_notified = false`→`do end`).
- `current` line 2026, `and (not require_enabled or _enabled)`: a case where this value or guard changes the outcome (`not`→``).
- `settle` line 2086, `_inflight_backend = nil`: assert the effect of this statement (`_inflight_backend = nil`→`do end`).
- `dispatch` line 2117, `offer_missing_model(err, true)`: assert the boolean handed back or stored (`true`→`false`).
- `finish_screen_read` line 2157, `if not _is_paused() and _enabled and offer_missing_model(err, true) then return end`: a case where the condition decides and the other branch is visible (`true`→`false`).
- `finish_capture` line 2233, `_suggestion_context = nil`: assert the effect of this statement (`_suggestion_context = nil`→`do end`).
- `M.read_screen` line 2272, `if not config then return false end`: a case where the condition decides and the other branch is visible (`not config`→`false`).
- `current` line 2381, `if _runtime_closed or _scope_owner then return end`: a case where the condition decides and the other branch is visible (`_runtime_closed or _scope_owne`→`false`, `or`→`and`).
- `current` line 2387, `_inflight_backend = nil`: assert the effect of this statement (`_inflight_backend = nil`→`do end`).
- `agent_refused` line 2722, `if decision.allowed then`: a case where the condition decides and the other branch is visible (`decision.allowed`→`true`).
- `read_actions` line 2800, `local actions, rejected = Agent.parse_actions(config, Parser.strip_thinking(full_text or "`: assert the exact value of this string (`""`→`"mutated"`).
- `fail` line 2859, `if offer_missing_model(err, false) then return end`: a case where the condition decides and the other branch is visible (`false`→`true`).
- `auto_system2` line 3165, `Logger.info(LOG, "Sending agent request (source=typing, backend=%s, model=%s, %d byte(s), `: assert the effect of this statement (`Logger.info(LOG, "Sending agen`→`do end`).
- `auto_system2` line 3169, `if _agent_triage ~= state or generation ~= _agent_generation then`: a case where exactly one operand holds (`or`→`and`).
- `auto_system2` line 3170, `Logger.info(LOG, "Agent answer ignored: typing superseded it.")`: assert the effect of this statement (`Logger.info(LOG, "Agent answer`→`do end`).
- `agent_pause_elapsed` line 3269, `Logger.info(LOG, "Agent triage: %s at %.2f (threshold %.2f); asking System 2.", triage.int`: assert the effect of this statement (`Logger.info(LOG, "Agent triage`→`do end`).
- `arm_agent` line 3292, `if _agent_timer then`: a case where the condition decides and the other branch is visible (`_agent_timer`→`true`).
- `arm_agent` line 3314, `if _agent_timer then _debounce.retire(_agent_timer) end`: a case where the condition decides and the other branch is visible (`_agent_timer`→`true`).
- `M.dismiss` line 3360, `if agent and agent.auto and #_suggestions > 0 then`: a case at the boundary of this comparison or count (`>`→`>=`).
- `M.dismiss` line 3370, `if timer then _debounce.retire(timer) end`: a case where the condition decides and the other branch is visible (`timer`→`true`).
- `close_accepted_offer` line 3411, `if _rate_timer then`: a case where the condition decides and the other branch is visible (`_rate_timer`→`true`, `_rate_timer`→`false`).
- `close_accepted_offer` line 3413, `_rate_timer = nil`: assert the effect of this statement (`_rate_timer = nil`→`do end`).
- `close_accepted_offer` line 3414, `_debounce.retire(timer)`: assert the effect of this statement (`_debounce.retire(timer)`→`do end`).
- `continuation_current` line 3480, `if ok and committed == true then`: a case where exactly one operand holds (`and`→`or`).
- `authorized` line 3510, `if _on_output then`: a case where the condition decides and the other branch is visible (`_on_output`→`true`).
- `authorized` line 3514, `if _suggestion_context ~= context or epoch ~= _request_epoch then complete(true); return e`: a case where exactly one operand holds (`or`→`and`).
- `authorized` line 3516, `if _request_epoch == retired_epoch then`: a case where the condition decides and the other branch is visible (`_request_epoch == retired_epoc`→`true`).
- `authorized` line 3532, `if focus == "" or observed ~= focus then`: assert the exact value of this string (`""`→`"mutated"`).
- `authorized` line 3534, `if current() then M.dismiss() end`: a case where the condition decides and the other branch is visible (`current()`→`true`).
- `retire_runtime_request` line 3723, `if _runtime_request == request then _runtime_request = nil end`: a case where the condition decides and the other branch is visible (`_runtime_request == request`→`true`).
- `M.shutdown_runtime` line 3752, `if _rate_timer then`: a case where the condition decides and the other branch is visible (`_rate_timer`→`true`).
- `M.shutdown_runtime` line 3754, `_rate_timer = nil`: assert the effect of this statement (`_rate_timer = nil`→`do end`).
- `M.capture_runtime_response` line 3788, `if owner ~= _runtime_owner or epoch ~= _runtime_app_epoch or _runtime_closed or _scope_own`: a case where exactly one operand holds (`or`→`and`).
- `M.runtime_response_current` line 3801, `if not held or held.owner ~= _runtime_owner or held.epoch ~= _runtime_app_epoch`: a case where exactly one operand holds (`or`→`and`).
- `M.runtime_response_current` line 3802, `or _runtime_closed or _scope_owner then return false end`: a case where exactly one operand holds (`or`→`and`, `or`→`and`).
- `engine.restore_disabled` line 3879, `if _runtime_closed or _scope_owner then return nil, "runtime_cancelled" end`: a case where this value or guard changes the outcome (`nil, "runtime_cancelled"`→`nil`, `"runtime_cancelled"`→`""`).
- `engine.restore_disabled` line 3887, `return nil, "runtime_composition_unavailable"`: a case where this value or guard changes the outcome (`nil, "runtime_composition_unav`→`nil`, `"runtime_composition_unavailab`→`""`).
- `admit` line 3929, `Logger.info(LOG, "Prediction engine enabled after current admission.")`: assert the effect of this statement (`Logger.info(LOG, "Prediction e`→`do end`).
- `frame:is_settled` line 4013, `if not self.operation then return false end`: a case where the condition decides and the other branch is visible (`not self.operation`→`false`).
- `frame:is_settled` line 4019, `if not self.operation then return false end`: a case where the condition decides and the other branch is visible (`not self.operation`→`false`).
- `admitted` line 4201, `if _runtime_closed or _scope_owner or initial_revision ~= _enable_generation`: a case where exactly one operand holds (`or`→`and`).
- `current` line 4215, `if not current() then return false end`: a case where the condition decides and the other branch is visible (`not current()`→`false`).
- `M.api_selection_is_current` line 4232, `if _runtime_closed or _scope_owner ~= expected_owner or held.revision ~= _enable_generatio`: a case where the condition decides and the other branch is visible (`_runtime_closed or _scope_owne`→`false`, `or`→`and`).
- `M.warmup_target` line 4345, `if _runtime_closed or _scope_owner or not _enabled or _is_paused() or M.get_backend() ~= "`: a case where exactly one operand holds (`or`→`and`).
- `M.refresh_models` line 4458, `if _runtime_closed or _scope_owner then return false end`: a case where the condition decides and the other branch is visible (`_runtime_closed or _scope_owne`→`false`, `or`→`and`).
- `current` line 4471, `if not current() then return end`: a case where the condition decides and the other branch is visible (`not current()`→`false`).
- `M.quiesce_configuration` line 4585, `_debounce.plan:on_cancel()`: assert the effect of this statement (`_debounce.plan:on_cancel()`→`do end`).
- `M.quiesce_configuration` line 4588, `if _rate_timer then`: a case where the condition decides and the other branch is visible (`_rate_timer`→`true`).
- `M.quiesce_configuration` line 4593, `_tone_generation = _tone_generation + 1`: assert the effect of this statement (`_tone_generation = _tone_gener`→`do end`, `+`→`-`, `1`→`2`).
- `M.configuration_snapshot` line 4614, `if _scope_owner ~= owner or next(_debounce.retired) ~= nil or _predicting or _pending_trig`: a case where exactly one operand holds (`or`→`and`).
- `M.configuration_snapshot` line 4615, `or _inflight_backend or _vision_flow or _agent_timer or _agent_triage`: a case where exactly one operand holds (`or`→`and`).
- `M.capture_collision_inventory` line 4665, `or type(_enabled) ~= "boolean" or navigation.enabled ~= _enabled then return nil end`: a case where exactly one operand holds (`or`→`and`).
- `runtime` line 4672, `or _runtime_closed ~= closed or _scope_owner or _enabled ~= enabled or _enable_generation `: a case where exactly one operand holds (`or`→`and`, `or`→`and`).
- `runtime` line 4674, `or _is_paused ~= pause or not rawequal(_overlay, overlay) or not rawequal(overlay, constru`: a case where exactly one operand holds (`or`→`and`, `or`→`and`).
- `runtime` line 4675, `or _apply_prediction ~= construction.apply or not collision_roles_current()`: a case where exactly one operand holds (`or`→`and`).
