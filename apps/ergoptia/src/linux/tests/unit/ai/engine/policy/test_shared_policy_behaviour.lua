--- tests/unit/ai/engine/policy/test_shared_policy_behaviour.lua

--- ==============================================================================
--- MODULE: Shared AI Policy Behaviour (Linux)
--- DESCRIPTION:
--- Runs the shared behaviour contracts of the AI engine's policy modules
--- through the Linux driver's own assertions, runtime and module paths.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.ai.policy.remote_response_classifier_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.thinking_off_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.app_profile_overrides_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.temperature_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.process_limits_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.context_buffer_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.failure_class_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.trigger_policy_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.process_port_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.process_port_lifetime_contract").run(helpers)
require("tests.lua.ai.policy.config_guard_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.app_identity_behaviour_contract").run(helpers)
require("tests.lua.ai.policy.provider_config_policy_behaviour_contract").run(helpers)

return true
