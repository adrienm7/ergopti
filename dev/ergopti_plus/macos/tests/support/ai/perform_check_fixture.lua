--- tests/support/ai/perform_check_fixture.lua

--- ==============================================================================
--- MODULE: Prediction Check Test Support
--- DESCRIPTION:
--- Runs one test body against a fresh real prediction engine (through the shared
--- prediction pipeline) and records every boundary perform_check crosses: the
--- stages in the order they were reached, the exact arguments each port got, the
--- native timers and the log records. The module cache is restored afterwards.
---
--- FEATURES & RATIONALE:
--- 1. Ordered stages: a check abandoned at one boundary must not reach the next
---    one, which "no backend call" alone cannot tell apart from a later refusal.
--- 2. Re-entry hook: any stage can run test code while the engine waits for it,
---    the way a native call lets a reset or a newer request in.
--- 3. Fixed clock: the request floor and the chain timing read fx.now.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

-- The tag the engine's own records carry in the log.
local ENGINE_TAG = "llm.prediction_engine"

-- Every module the pipeline fixture or this one installs, so nothing outlives a test.
local OWNED_MODULES = {
	"core.logger.engine.logger",
	"core.events.timer_scheduler",
	"core.timing.engine.deferred_work",
	"core.ui.ui.tooltip",
	"metrics.engine",
	"shortcuts.engine.script_control",
	"hotstrings.engine.expander.utils",
	"ai.engine",
	"ai.engine.bridge",
	"ai.engine.api.parser",
	"ai.engine.api.common",
	"ai.engine.api.streaming_handler",
	"ai.engine.local_servers.warmup_controller",
	"ai.engine.prediction.prompt_builder",
	"ai.engine.prediction.app_filter",
	"ai.engine.prediction.engine",
	"ai.engine.prediction.selection_translation",
	"tests.support.ai.prediction_pipeline",
}

--- Wraps one function of a module table so the call is recorded as a stage.
--- @param fx table
--- @param owner table Module table the engine calls through.
--- @param key string Function name.
--- @param stage string Name recorded in fx.stages.
local function trace(fx, owner, key, stage)
	local real = owner[key]
	owner[key] = function(...)
		fx.stages[#fx.stages + 1] = stage
		fx.args[stage] = table.pack(...)
		local results
		if fx.answers[stage] ~= nil then
			results = table.pack(fx.answers[stage](...))
		else
			results = table.pack(real(...))
		end
		-- After the real work, as a native call that lets another event in returns.
		local hook = fx.hooks[stage]
		if hook then
			fx.hooks[stage] = nil
			hook()
		end
		return table.unpack(results, 1, results.n)
	end
end

--- Adds the queries every test shares to a loaded fixture.
--- @param fx table
local function add_queries(fx)
	--- Counts the engine's own records of one level that hold a text.
	--- @param level string
	--- @param text string|nil Any text when nil.
	--- @return number
	function fx.logged(level, text)
		local count = 0
		for _, record in ipairs(fx.logs) do
			if record.level == level and record.module == ENGINE_TAG and (text == nil or record.message:find(text, 1, true)) then
				count = count + 1
			end
		end
		return count
	end

	--- Counts how often one stage was reached.
	--- @param stage string
	--- @return number
	function fx.count(stage)
		local count = 0
		for _, reached in ipairs(fx.stages) do if reached == stage then count = count + 1 end end
		return count
	end

	--- Lists the native timers still armed.
	--- @return table timers
	function fx.armed_timers()
		local armed = {}
		for _, timer in ipairs(fx.hs.timer.__timers) do
			if timer.running then armed[#armed + 1] = timer end
		end
		return armed
	end

	--- Forgets what was recorded so far; the engine's own state is kept.
	function fx.forget()
		for index = #fx.stages, 1, -1 do fx.stages[index] = nil end
		for index = #fx.logs, 1, -1 do fx.logs[index] = nil end
		fx.args = {}
	end

	--- Answers the last request with predictions through the real handler.
	--- @param ... string Texts to offer.
	function fx.answer(...)
		local predictions = {}
		for _, text in ipairs({ ... }) do
			predictions[#predictions + 1] = { to_type = text, deletes = 0, chunks = {}, nw = text }
		end
		fx.on_success(predictions, 5, true)
	end
end

--- Runs a test body against one fresh engine.
--- @param options table|nil Pipeline options.
--- @param body function Receives the fixture.
function M.run(options, body)
	helpers.with_stub_scope(OWNED_MODULES, function()
		local loaded_options = { capture_debug = true, capture_info = true, render_success = true }
		for key, value in pairs(options or {}) do loaded_options[key] = value end
		local fx
		loaded_options.on_log = function(_, record)
			local hook = fx and fx.log_hook
			if not hook then return end
			-- One shot: a hook that resets the engine logs again itself.
			fx.log_hook = nil
			if hook(record) ~= true then fx.log_hook = hook end
		end
		local loaded = require("tests.support.ai.prediction_pipeline").load(loaded_options)
		loaded.logs = {}
		loaded.stages, loaded.args, loaded.hooks, loaded.answers = {}, {}, {}, {}
		loaded.notices, loaded.now = {}, 1000
		loaded.hs = rawget(_G, "hs")
		loaded.core = package.loaded["ai.engine"]
		loaded.tooltip = package.loaded["core.ui.ui.tooltip"]
		loaded.scheduler = package.loaded["core.events.timer_scheduler"]
		loaded.i18n = package.loaded["core.i18n.engine.i18n"]
		loaded.hs.timer.secondsSinceEpoch = function() return loaded.now end
		loaded.tooltip.show = function(text)
			loaded.notices[#loaded.notices + 1] = text
			return true
		end
		add_queries(loaded)
		trace(loaded, loaded.core, "find_profile", "lookup")
		trace(loaded, loaded.core, "get_current_model", "model")
		trace(loaded, loaded.core, "is_backend_ready", "ready")
		trace(loaded, package.loaded["ai.engine.prediction.app_filter"], "is_blocked", "filter")
		trace(loaded, loaded.tooltip, "set_llm_timeout", "timeout")
		trace(loaded, package.loaded["ai.engine.prediction.prompt_builder"], "build", "build")
		trace(loaded, loaded.core, "get_active_profile", "profile")
		trace(loaded, loaded.hs.timer, "secondsSinceEpoch", "clock")
		trace(loaded, loaded.core, "get_backend", "backend")
		trace(loaded, loaded.core, "request_settings", "settings")
		trace(loaded, loaded.tooltip, "show_loading", "loading")
		trace(loaded, loaded.tooltip, "set_chain_start", "chain")
		trace(loaded, loaded.handler, "build_callbacks", "callbacks")
		trace(loaded, loaded.core, "fetch_llm_prediction", "fetch")
		loaded.engine.set_llm_min_request_interval(0)
		fx = loaded
		fx.forget()
		body(fx)
	end)
end

return M
