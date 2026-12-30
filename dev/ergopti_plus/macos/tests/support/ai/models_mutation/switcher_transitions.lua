--- tests/support/ai/models_mutation/switcher_transitions.lua

--- ==============================================================================
--- MODULE: Model Transition Descriptions
--- DESCRIPTION:
--- The model switch and the "No Model" transition, described once: the calls each
--- one crosses, the names of its boundaries, and the log lines of a refusal.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local NEW = "[new/1/old-mlx/new/basic]"
M.NONE = "[/nil/old-mlx/old-ollama/basic]"
M.GATE = "profile_gate(<recovery capability>)"
M.NAMES = { "switch", "disable" }

-- The two model transitions, described once for the cases they share.
M.TRANSITIONS = {
	switch = {
		set = 'set_llm_model("actual:new")', show = 'set_llm_display_model_name("new")',
		save = "save" .. NEW, menu = "menu" .. NEW,
		failed = "Model-switch transition failed at '%s'; restoring the previous identity.",
		labels = {
			set = "Model-switch runtime model sync", show = "Model-switch display-model sync",
			save = "Model-switch preference save", menu = "Model-switch menu refresh",
		},
		save_boundary = "preference save",
		run = function(fx)
			helpers.assert_eq(fx.switcher.switch_model("new"), true)
			fx.clear()
			return fx.probes[#fx.probes].ok()
		end,
	},
	disable = {
		set = 'set_llm_model("")', show = 'set_llm_display_model_name("")',
		save = "save" .. M.NONE, menu = "menu" .. M.NONE,
		failed = "No Model transition failed at '%s'; restoring the previous identity.",
		labels = {
			set = "No Model runtime update", show = "No Model display update",
			save = "No Model preference commit", menu = "No Model menu refresh",
		},
		save_boundary = "preference commit",
		run = function(fx) return fx.switcher.disable_model() end,
	},
}

--- Names the log line of an unsettled rollback.
function M.unsettled_at(boundaries)
	return "ERROR Model-switch rollback remains unsettled at: " .. boundaries .. "."
end

--- Names the log line of a boundary that raised.
function M.raised(label, name) return "ERROR Callback '" .. label .. "' raised: " .. name .. " down" end

return M
