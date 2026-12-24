--- tests/unit/ai/engine/agent/test_shared_agent_behaviour.lua

--- ==============================================================================
--- MODULE: Shared AI Agent Behaviour (macOS)
--- DESCRIPTION:
--- Runs the shared behaviour contracts of the AI engine's agent modules
--- through the macOS driver's own assertions, runtime and module paths.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.ai.agent.agent_behaviour_contract").run(helpers)
require("tests.lua.ai.agent.learning_store_behaviour_contract").run(helpers)

return true
