--- tests/unit/ai/engine/policy/test_shared_policy_behaviour.lua

--- ==============================================================================
--- MODULE: Shared AI Policy Behaviour (Linux)
--- DESCRIPTION:
--- Runs the shared behaviour contracts of the AI engine's policy modules
--- through the Linux driver's own assertions, runtime and module paths.
--- ==============================================================================

local helpers = require("tests.helpers")

for _, name in ipairs({
	"remote_response_classifier_behaviour",
	"thinking_off_behaviour",
	"app_profile_overrides_behaviour",
	"temperature_behaviour",
	"process_limits_behaviour",
	"context_buffer_behaviour",
	"failure_class_behaviour",
	"trigger_policy_behaviour",
	"process_port_behaviour",
	"process_port_lifetime",
	"config_guard_behaviour",
	"app_identity_behaviour",
	"provider_config_policy_behaviour",
}) do
	require("tests.lua.ai.policy." .. name .. "_contract").run(helpers)
end

return true
