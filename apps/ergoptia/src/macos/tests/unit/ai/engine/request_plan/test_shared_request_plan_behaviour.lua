--- tests/unit/ai/engine/request_plan/test_shared_request_plan_behaviour.lua

--- ==============================================================================
--- MODULE: Shared AI Request Plan Behaviour (macOS)
--- DESCRIPTION:
--- Runs the shared behaviour contracts of the AI engine's request plan modules
--- through the macOS driver's own assertions, runtime and module paths.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.ai.request_plan.live_behaviour_contract").run(helpers)
require("tests.lua.ai.request_plan.info_bar_behaviour_contract").run(helpers)
require("tests.lua.ai.request_plan.batching_behaviour_contract").run(helpers)
require("tests.lua.ai.request_plan.ports_behaviour_contract").run(helpers)
require("tests.lua.ai.request_plan.agent_behaviour_contract").run(helpers)
require("tests.lua.ai.request_plan.debounce_behaviour_contract").run(helpers)
require("tests.lua.ai.request_plan.token_budget_behaviour_contract").run(helpers)

return true
