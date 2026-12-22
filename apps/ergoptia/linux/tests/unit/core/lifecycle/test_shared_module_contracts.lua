--- tests/unit/core/lifecycle/test_shared_module_contracts.lua

--- ==============================================================================
--- MODULE: Test Shared Module Contracts
--- DESCRIPTION:
--- Registers the direct contracts of the shared Lua modules that no other test
--- required by name (audit R36): the AI menu config guard, the personal editor
--- model, the programmable hotstring configuration inverse, the typed-text
--- migration runner, the raw-ingress rule of the typed-text cipher, the
--- physical position observation, and the small process, sqlite, walker and
--- composer helpers. The same cases run on macOS and Linux.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.settings.guard_contract").register(helpers)
require("tests.lua.hotstrings.personal_model_contract").register(helpers)
require("tests.lua.hotstrings.dynamic_hotstrings_user_scope_contract").register(helpers)
require("tests.lua.core.text_migration_runner_contract").register(helpers)
require("tests.lua.physical_conflicts_vectors_contract").register(helpers, require("core.fs.engine.paths").shared("tests/corpus/shortcuts/physical_conflict_vectors.json"))
require("tests.lua.metrics.studio_ngrams_snapshot_contract").register(helpers, require("core.fs.engine.paths").shared("tests/corpus/metrics/studio_ngrams_snapshot_vectors.json"))
require("tests.lua.hotstrings.caret_steps_contract").register(helpers, require("core.fs.engine.paths").shared("tests/corpus/hotstrings/caret_steps_vectors.json"), require("hotstrings.engine.injector").caret_steps, "Linux")
require("tests.lua.hotstrings.caret_steps_contract").register(helpers, require("core.fs.engine.paths").shared("tests/corpus/hotstrings/caret_steps_vectors.json"), require("keyboard.engine.wrap_symbol_input").count, "Linux wrap symbol input")
require("tests.lua.hotstrings.template_vectors_contract").register(helpers, require("core.fs.engine.paths").shared("tests/corpus/hotstrings/template_vectors.json"), require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), "Linux")
require("tests.lua.hotstrings.template.template_results_contract").register(helpers, require("core.fs.engine.paths").shared("tests/corpus/hotstrings/template_results_vectors.json"), require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), "Linux")
require("tests.lua.hotstrings.template.template_draws_contract").register(helpers, require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), require("core.fs.engine.paths").shared("shortcuts/data/actions/send_keys.json"))
require("tests.lua.core.os_random_contract").register(helpers, "Linux")
require("tests.lua.hotstrings.template_entry_contract").register(helpers, require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"))
require("tests.lua.core.text_migration_driver_contract").register(helpers)
require("tests.lua.core.text_cipher_raw_ingress_contract").register(helpers)
require("tests.lua.hotstrings.user_code_driver_contract").register(helpers)
require("tests.lua.hotstrings.suffix_index_contract").register(helpers)
require("tests.lua.core.engine_cost_contracts").register(helpers)
require("tests.lua.layouts.physical_position_observation_contract").register(helpers)
require("tests.lua.shared_helpers_contract").register(helpers)
require("tests.lua.driver_shared_logic_contract").register(helpers)
