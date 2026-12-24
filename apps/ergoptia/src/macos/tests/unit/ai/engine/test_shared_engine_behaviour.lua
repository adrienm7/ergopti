--- tests/unit/ai/engine/test_shared_engine_behaviour.lua

--- ==============================================================================
--- MODULE: Shared AI Engine Behaviour (macOS)
--- DESCRIPTION:
--- Runs the shared behaviour contracts of the AI engine's engine modules
--- through the macOS driver's own assertions, runtime and module paths.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.ai.benchmark_core_behaviour_contract").run(helpers)
require("tests.lua.ai.benchmark_core_fidelity_contract").run(helpers)
require("tests.lua.ai.selector_caption_behaviour_contract").run(helpers)

return true
