--- tests/unit/ai/engine/test_shared_engine_behaviour.lua

--- ==============================================================================
--- MODULE: Shared AI Engine Behaviour (macOS)
--- DESCRIPTION:
--- Runs the shared behaviour contracts of the AI engine's agent, request plan,
--- settings and loose modules through the macOS driver's own assertions, runtime and
--- module paths; policy and prediction have their own files.
--- ==============================================================================

local helpers = require("tests.helpers")

for _, name in ipairs({
	"agent.agent_behaviour",
	"agent.learning_store_behaviour",
	"request_plan.live_behaviour",
	"request_plan.info_bar_behaviour",
	"request_plan.batching_behaviour",
	"request_plan.ports_behaviour",
	"request_plan.agent_behaviour",
	"request_plan.debounce_behaviour",
	"request_plan.token_budget_behaviour",
	"settings.profile_registry_codec_behaviour",
	"settings.profile_selector_behaviour",
	"settings.request_settings_behaviour",
	"settings.display_policy_behaviour",
	"settings.enable_admission_core_behaviour",
	"benchmark_core_behaviour",
	"benchmark_core_fidelity",
	"selector_caption_behaviour",
}) do
	require("tests.lua.ai." .. name .. "_contract").run(helpers)
end

return true
