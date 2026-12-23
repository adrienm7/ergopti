--- tests/unit/ai/engine/prediction/test_engine.lua

--- ==============================================================================
--- MODULE: llm.prediction_engine Unit Tests
--- DESCRIPTION:
--- Tests the pure, side-effect-free surface of the prediction engine: the
--- normalize_mods helper, configuration setters, and the initial state accessors.
--- The LLM pipeline itself (perform_check, HTTP calls, tooltip rendering) requires
--- a live macOS + MLX/Ollama environment and is deferred to integration testing.
---
--- FEATURES & RATIONALE:
--- 1. Dependency Isolation: Heavy dependencies (modules.llm, modules.keystats,
---    ui.tooltip, WarmupController, etc.) are stubbed via package.loaded before
---    the engine loads.
--- 2. Pure-Function Coverage: normalize_mods, is_visible, is_chain_pending,
---    get_predictions, and all set_* setters are exercised without any OS call.
--- 3. Loader Safety: Verifies that the module can load under the standard hs stub
---    environment after all dependencies are in place.
--- ==============================================================================

local helpers = require("tests.helpers")





-- ====================================================
-- ====================================================
-- ======= 1/ Dependency stubs pre-registration =======
-- ====================================================
-- ====================================================

-- Reset the hs stub and package cache for a clean load.
package.loaded["ai.engine.prediction.engine"] = nil
package.loaded["core.logger.engine.logger"] = nil
helpers.load_with_stubs("core.logger.engine.logger")

-- Stub modules.llm (core_llm) — only the surface prediction_engine uses at
-- module-load time and in setters is needed.
package.loaded["ai.engine"] = {
	DEFAULT_STATE        = {
		llm_enabled            = false,
		llm_temperature        = 0.1,
		llm_context_length     = 4000,
		llm_min_words          = 2,
		llm_max_words          = 0,
		llm_num_predictions    = 3,
		llm_pred_indent        = 0,
		llm_val_modifiers      = { "alt" },
		llm_nav_modifiers      = { "ctrl" },
		llm_show_info_bar      = true,
		llm_sequential_mode    = false,
		llm_debounce           = 0.3,
		llm_min_request_interval = 0,
		llm_auto_raise_temp    = false,
		llm_streaming          = false,
		llm_streaming_multi    = false,
		llm_instant_on_word_end = false,
	},
	get_current_model       = function() return "llama3" end,
	get_backend             = function() return "ollama" end,
	request_settings        = function() return { backend = "ollama", model = "llama3" } end,
	get_runtime_llm_enabled = function() return true end,
	set_llm_model_mlx       = function(_) return true end,
	set_llm_model_ollama    = function(_) return true end,
	pause_deferred_profile_warmup = function() return true end,
	set_runtime_llm_enabled = function(_) return true end,
	set_llm_streaming       = function(_) end,
	cancel_streaming        = function() return true end,
	-- Dispatch-path surface (exercised by the perform_check regression in §8).
	is_backend_ready        = function() return true end,
	get_active_profile      = function() return { label = "Test profile" } end,
	fetch_llm_prediction    = function(...) end,
}

-- Stub WarmupController — used as a module singleton, not instantiated.
package.loaded["ai.engine.local_servers.warmup_controller"] = {
	schedule_warmup_with_retry = function(_reason) return true end,
	init                       = function(_cfg) return true end,
	start                      = function() end,
	stop                       = function() return true end,
}
package.loaded["ai.engine.api.mlx"] = {
	resume_warmup = function() return true end,
	stop_warmup = function() return true end,
}
local ollama_daemon_starts = 0
local ollama_start_requests = {}
package.loaded["ai.engine.api.ollama"] = {
	ensure_running = function(options)
		ollama_daemon_starts = ollama_daemon_starts + 1
		if type(options) == "table" then
			ollama_start_requests[#ollama_start_requests + 1] = options
		end
		return true
	end,
	stop_warmup = function() return true end,
}
package.loaded["ai.engine.api.remote"] = {
	stop_warmup = function() return true end,
}

local runtime_llm_enabled_calls = {}
package.loaded["ai.engine"].set_runtime_llm_enabled = function(enabled)
	runtime_llm_enabled_calls[#runtime_llm_enabled_calls + 1] = enabled
	return true
end

local warmup_schedule_reasons = {}
package.loaded["ai.engine.local_servers.warmup_controller"].schedule_warmup_with_retry = function(reason)
	warmup_schedule_reasons[#warmup_schedule_reasons + 1] = reason
	return true
end

--- Reads one named production upvalue for identity assertions.
--- @param fn function Closure carrying the state.
--- @param target string Upvalue name.
--- @return any value
local function read_upvalue(fn, target)
	for index = 1, 80 do
		local name, value = debug.getupvalue(fn, index)
		if name == nil then break end
		if name == target then return value end
	end
	return nil
end

-- Stub PromptBuilder — build() (the real export shape) is called inside
-- perform_check. It returns (params, skip_reason, signature); a non-nil params
-- table drives the dispatch path exercised by §8.
local last_prompt_buffer = nil
package.loaded["ai.engine.prediction.prompt_builder"] = {
	build = function(buf, _cfg, _last_sig, _force)
		last_prompt_buffer = buf
		return {
			tail            = "wor",
			context_buffer  = "hello wor",
			max_tokens      = 64,
			req_temperature = 0.1,
			num_preds       = 3,
		}, nil, "sig-1"
	end,
}

-- Stub StreamingHandler — used as a module singleton. NOTE: intentionally mirrors
-- the REAL production surface, which has NO ngram_predict. A previous stub
-- defined ngram_predict here, masking the dangling prediction_engine call that
-- crashed every live request (the §8 regression locks this down).
package.loaded["ai.engine.api.streaming_handler"] = {
	init                 = function(_cfg) return true end,
	build_callbacks      = function(_cfg) return function() end, function() end, function() end end,
	reset_failure_count  = function() end,
	cancel_streaming     = function() return true end,
}

-- Stub AppFilter — the real export is is_blocked(state, apps, url_filter, secure_filter).
local focused_app_for_test = nil
package.loaded["ai.engine.prediction.app_filter"] = {
	is_blocked = function(_state, _apps, _url, _secure) return false end,
	focused_app_id = function() return focused_app_for_test end,
}

-- Stub api_common (required inline at module level). The request floor is the
-- engine's own setting (0 in these fixtures: "never defer").
package.loaded["ai.engine.api.common"] = {
	MIN_CALL_INTERVAL_SEC = 0.5,
	get_retry_policy      = function() return 2, 0.18, 5 end,
}

-- Stub lib.i18n — perform_check uses i18n.get() for the loading label.
package.loaded["core.i18n.engine.i18n"] = {
	t   = function(key) return key end,
	get = function(key) return key end,
}

-- Stub lib.keycodes.
package.loaded["platform.input.keycodes"] = {
	F16_LLM_CHAIN_SIGNAL = 106,
}

-- Stub ui.tooltip — set_navigate_callback and set_enter_validates are called
-- at module load time (lines 879-881 of prediction_engine.lua).
package.loaded["core.ui.ui.tooltip"] = {
	set_navigate_callback = function(_) end,
	set_enter_validates   = function(_) end,
	set_chain_start       = function(_) return true end,
	mark_chain_complete   = function() return true end,
	get_current_index     = function() return nil end,
	navigate              = function(_) end,
	show                  = function() end,
	hide                  = function() return true end,
	-- Dispatch-path surface (exercised by §8).
	set_llm_timeout       = function(_) end,
	reset_llm_timer       = function() return true end,
	show_loading          = function(...) return true end,
	show_predictions      = function(...) return true end,
	tint                  = function(_) return nil end,
}

-- Stub modules.keystats — get_live_stats() returns wpm_physical (the field the
-- adaptive debounce reads); log_llm_dismissed() is called on reset.
package.loaded["metrics.engine"] = {
	get_live_stats      = function() return { wpm_physical = 0 } end,
	log_llm_dismissed   = function(_, _preds) end,
}

-- Now load the prediction engine with all stubs registered.
local PE = require("ai.engine.prediction.engine")

--- Loads the production bridge against this file's production prediction engine.
--- Unrelated keymap dependencies are inert because this fixture invokes only the
--- direct configuration-forwarding surface.
--- @return table bridge Fresh production bridge instance.
local function load_real_setting_bridge()
	local noop = function() end
	local replacements = {
		["hotstrings.engine.expander.utils"] = {},
		["diagnostics.adapters.event_provenance"] = {STATUS_UNREADABLE = "unreadable"},
		["platform.input.synthetic_input"] = {current_action_epoch = function() return 0 end},
		["core.text.engine.utils"] = {},
		["platform.input.keycodes"] = {
			ESCAPE = 53,
			RETURN = 36,
			F16_LLM_CHAIN_SIGNAL = 106,
			to_name = function() return "f16" end,
		},
		["metrics.engine"] = {},
		["core.ui.ui.tooltip"] = {},
		["hotstrings.engine.expander.registry"] = {},
		["hotstrings.engine.catalogue.config"] = {},
		["hotstrings.engine.expander.expander"] = {},
		["core.events.timer_scheduler"] = {after = noop},
		["menu.engine.manifest_reader"] = {},
		["diagnostics.engine.hid_diagnostic_mailbox"] = {},
		["ai.engine.prediction.engine"] = PE,
	}
	local saved = {}
	for name, replacement in pairs(replacements) do
		saved[name] = package.loaded[name]
		package.loaded[name] = replacement
	end
	local saved_bridge = package.loaded["ai.engine.bridge"]
	package.loaded["ai.engine.bridge"] = nil
	local ok, bridge_or_error = xpcall(function()
		return require("ai.engine.bridge")
	end, debug.traceback)
	for name in pairs(replacements) do package.loaded[name] = saved[name] end
	package.loaded["ai.engine.bridge"] = saved_bridge
	if not ok then error(bridge_or_error, 0) end
	return bridge_or_error
end




-- ====================================
-- ====================================
-- ======= 2/ Module surface ===========
-- ====================================
-- ====================================

helpers.describe("prediction_engine — module surface", function()
	helpers.it("loads without error", function()
		helpers.assert_true(type(PE) == "table", "module must return a table")
	end)

	helpers.it("exports required public functions", function()
		for _, fn in ipairs({
			"init", "reset", "consume", "arm_chain",
			"perform_check", "stop_timer", "start_timer", "start_timer_word_end",
			"handle_chain_signal", "navigate",
			"is_visible", "is_chain_pending", "get_predictions", "get_current_index",
			"normalize_mods", "get_navigation_mods", "get_validation_mods",
			"get_llm_runtime_setting",
		}) do
			helpers.assert_eq(type(PE[fn]), "function", "missing export: " .. fn)
		end
	end)

	helpers.it("exports KEYCODE_LLM_CHAIN constant", function()
		helpers.assert_eq(type(PE.KEYCODE_LLM_CHAIN), "number")
	end)

	helpers.it("exports CHAIN_FALLBACK_SEC constant", function()
		helpers.assert_eq(type(PE.CHAIN_FALLBACK_SEC), "number")
	end)

	helpers.it("calls tooltip.hide_forced immediately on reset (e.g. after prediction apply)", function()
		local tt_hidden_forced = false
		local old_hide_forced = package.loaded["core.ui.ui.tooltip"].hide_forced
		package.loaded["core.ui.ui.tooltip"].hide_forced = function() tt_hidden_forced = true; return true end
		PE.reset()
		helpers.assert_true(tt_hidden_forced, "tooltip.hide_forced must be called on reset")
		package.loaded["core.ui.ui.tooltip"].hide_forced = old_hide_forced
	end)
end)




-- =============================================
-- =============================================
-- ======= 3/ normalize_mods pure logic ========
-- =============================================
-- =============================================

helpers.describe("prediction_engine — normalize_mods", function()
	helpers.it("wraps a string in a single-element table", function()
		local result = PE.normalize_mods("alt")
		helpers.assert_eq(type(result), "table")
		helpers.assert_eq(#result, 1)
		helpers.assert_eq(result[1], "alt")
	end)

	helpers.it("returns a table unchanged", function()
		local mods = { "cmd", "shift" }
		local result = PE.normalize_mods(mods)
		helpers.assert_eq(result, mods)
	end)

	helpers.it("returns empty table for nil", function()
		local result = PE.normalize_mods(nil)
		helpers.assert_eq(type(result), "table")
		helpers.assert_eq(#result, 0)
	end)

	helpers.it("returns empty table for false", function()
		local result = PE.normalize_mods(false)
		helpers.assert_eq(type(result), "table")
		helpers.assert_eq(#result, 0)
	end)

	helpers.it("handles multi-mod table", function()
		local result = PE.normalize_mods({ "cmd", "alt", "shift" })
		helpers.assert_eq(#result, 3)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 4/ Initial state accessors =======
-- ==========================================
-- ==========================================

helpers.describe("prediction_engine — initial state", function()
	helpers.it("is_visible returns false initially", function()
		helpers.assert_eq(PE.is_visible(), false)
	end)

	helpers.it("is_chain_pending returns false initially", function()
		helpers.assert_eq(PE.is_chain_pending(), false)
	end)

	helpers.it("get_predictions returns an empty table initially", function()
		local preds = PE.get_predictions()
		helpers.assert_eq(type(preds), "table")
		helpers.assert_eq(#preds, 0)
	end)
end)




-- ======================================================
-- ======================================================
-- ======= 4.1/ Ollama daemon recovery ownership ========
-- ======================================================
-- ======================================================

helpers.describe("prediction_engine - Ollama daemon recovery", function()
	helpers.it("restarts only the active runtime and parks recovery while paused", function()
		local core = package.loaded["ai.engine"]
		local scheduler = require("core.events.timer_scheduler")
		local original_backend = core.get_backend
		local original_runtime = core.get_runtime_llm_enabled
		local original_after = scheduler.after
		local original_cancel = scheduler.cancel
		local retry_callbacks = {}
		scheduler.after = function(_, callback)
			local handle = { timer = {} }
			retry_callbacks[#retry_callbacks + 1] = function()
				if handle.timer == nil then return end
				handle.timer = nil
				callback()
			end
			return handle, true
		end
		scheduler.cancel = function(handle)
			handle.timer = nil
			return true
		end
		local available = true
		PE.set_runtime_guard(function() return available end)
		local ok, err = xpcall(function()
			helpers.assert_true(PE.set_llm_enabled(true))
			ollama_daemon_starts = 0
			ollama_start_requests = {}
			warmup_schedule_reasons = {}

			helpers.assert_eq(type(PE.on_ollama_daemon_exit), "function",
				"the daemon supervisor must have a prediction-runtime recovery owner")
			helpers.assert_eq(PE.on_ollama_daemon_exit(), true)
			helpers.assert_eq(ollama_daemon_starts, 1)
			helpers.assert_eq(#warmup_schedule_reasons, 0,
				"warmup must wait for native daemon publication")
			helpers.assert_eq(type(ollama_start_requests[1].on_settled), "function")
			core.get_backend = function() error("backend identity temporarily unreadable") end
			ollama_start_requests[1].on_settled(false, "spawn refused")
			core.get_backend = original_backend
			helpers.assert_eq(#retry_callbacks, 1,
				"an unreadable settlement identity must retain intent behind an owned retry")
			helpers.assert_eq(#warmup_schedule_reasons, 0)
			retry_callbacks[1]()
			helpers.assert_eq(ollama_daemon_starts, 2)
			ollama_start_requests[2].on_settled(true, "published")
			helpers.assert_eq(warmup_schedule_reasons[#warmup_schedule_reasons],
				"ollama daemon exit")

			available = false
			helpers.assert_eq(PE.on_ollama_daemon_exit(), true,
				"a paused runtime must retain recovery intent without reviving the daemon")
			helpers.assert_eq(ollama_daemon_starts, 2)
			available = true
			PE.is_visible()
			helpers.assert_eq(ollama_daemon_starts, 3,
				"the first live runtime boundary after resume must settle parked recovery")
			helpers.assert_eq(ollama_start_requests[3].is_authorized(), true)
			available = false
			helpers.assert_eq(ollama_start_requests[3].is_authorized(), false)
			ollama_start_requests[3].on_settled(false, "startup quiesced")
			helpers.assert_eq(#retry_callbacks, 1,
				"pause during acquisition must park intent without arming a live retry")
			available = true
			PE.is_visible()
			helpers.assert_eq(ollama_daemon_starts, 4,
				"resume after an in-flight pause must acquire exactly one successor")
			helpers.assert_eq(ollama_start_requests[4].is_authorized(), true)
			core.get_backend = function() return "mlx" end
			helpers.assert_eq(ollama_start_requests[4].is_authorized(), false,
				"backend authority must stay live for every async startup boundary")
			ollama_start_requests[4].on_settled(false, "authority superseded")
			helpers.assert_eq(ollama_daemon_starts, 4)
			helpers.assert_eq(#retry_callbacks, 1,
				"a superseded backend must not arm an Ollama retry")
			helpers.assert_eq(warmup_schedule_reasons[#warmup_schedule_reasons],
				"ollama daemon exit")

			helpers.assert_eq(PE.on_ollama_daemon_exit(), true)
			helpers.assert_eq(ollama_daemon_starts, 4,
				"a backend switch must not resurrect Ollama")
		end, debug.traceback)
		core.get_backend = original_backend
		core.get_runtime_llm_enabled = original_runtime
		scheduler.after = original_after
		scheduler.cancel = original_cancel
		PE.set_runtime_guard(function() return true end)
		local disabled = PE.set_llm_enabled(false)
		if not ok then error(err, 0) end
		helpers.assert_true(disabled)
	end)

	for _, case in ipairs({
		{ name = "false", cancel = function() return false end },
		{ name = "nil", cancel = function() return nil end },
		{ name = "throw", cancel = function() error("recovery timer cancel raised") end },
	}) do
		helpers.it("retains recovery cleanup debt when timer cancel returns " .. case.name, function()
			local core = package.loaded["ai.engine"]
			local scheduler = require("core.events.timer_scheduler")
			local original_backend = core.get_backend
			local original_after = scheduler.after
			local original_cancel = scheduler.cancel
			local retry_callbacks = {}
			local retained_handle
			scheduler.after = function(_, callback)
				local handle = { timer = {} }
				retained_handle = handle
				retry_callbacks[#retry_callbacks + 1] = function()
					if handle.timer == nil then return end
					handle.timer = nil
					callback()
				end
				return handle, true
			end
			scheduler.cancel = case.cancel
			local ok, err = xpcall(function()
				core.get_backend = function() return "ollama" end
				helpers.assert_true(PE.set_llm_enabled(true))
				ollama_start_requests = {}
				helpers.assert_true(PE.on_ollama_daemon_exit())
				local starts_after_recovery_start = ollama_daemon_starts
				ollama_start_requests[1].on_settled(false, "spawn refused")
				helpers.assert_eq(#retry_callbacks, 1)
				helpers.assert_eq(PE.set_llm_enabled(false), false,
					"disable must expose an unsettled recovery-timer owner")
				helpers.assert_true(retained_handle.timer ~= nil,
					"a refused exact timer cancellation must retain the same handle")

				scheduler.cancel = function(handle)
					handle.timer = nil
					return true
				end
				helpers.assert_true(PE.set_llm_enabled(false),
					"a later disable must retry and settle the retained owner")
				retry_callbacks[1]()
				helpers.assert_eq(ollama_daemon_starts, starts_after_recovery_start,
					"a stale settled retry callback must never restart Ollama")
			end, debug.traceback)
			core.get_backend = original_backend
			scheduler.after = original_after
			scheduler.cancel = original_cancel
			PE.set_llm_enabled(false)
			if not ok then error(err, 0) end
		end)
	end
end)

helpers.describe("prediction_engine - Ollama restart bound (helper-exit-loop-breaker)", function()
	helpers.it("a daemon that exits right after each restart is restarted a bounded number of times", function()
		local core = package.loaded["ai.engine"]
		local scheduler = require("core.events.timer_scheduler")
		local original_backend = core.get_backend
		local original_after = scheduler.after
		local original_notifications = package.loaded["core.ui.engine.notifications"]
		local notices = {}
		package.loaded["core.ui.engine.notifications"] = {
			notify = function(title, body, kind) notices[#notices + 1] = { title, body, kind }; return true end,
		}
		local retries = {}
		scheduler.after = function(_, callback)
			local handle = { timer = {} }
			retries[#retries + 1] = function()
				if handle.timer == nil then return end
				handle.timer = nil
				callback()
			end
			return handle, true
		end
		local ok, err = xpcall(function()
			core.get_backend = function() return "ollama" end
			helpers.assert_true(PE.set_llm_enabled(true))
			ollama_daemon_starts = 0
			ollama_start_requests = {}
			-- An hour of a daemon that is published, then exits by itself at once, every time.
			for _ = 1, 200 do
				PE.on_ollama_daemon_exit()
				local request = ollama_start_requests[#ollama_start_requests]
				if request ~= nil and not request.settled then
					request.settled = true
					request.on_settled(true, "published")
				end
				for _, retry in ipairs(retries) do retry() end
				retries = {}
			end
			local bound = require("core.timing.engine.timings").count("llm", "ollama_daemon_restart_attempts")
			helpers.assert_eq(ollama_daemon_starts, bound, "the restarts stop at the bound")
			helpers.assert_eq(#notices, 1, "the user is told once")
			helpers.assert_eq(notices[1][3], "error")
			helpers.assert_true(PE.set_llm_enabled(false))
			helpers.assert_true(PE.set_llm_enabled(true))
			PE.on_ollama_daemon_exit()
			helpers.assert_eq(ollama_daemon_starts, bound + 1, "turning the AI off and on again allows a fresh restart")
		end, debug.traceback)
		core.get_backend = original_backend
		scheduler.after = original_after
		package.loaded["core.ui.engine.notifications"] = original_notifications
		PE.set_llm_enabled(false)
		if not ok then error(err, 0) end
	end)
end)




-- ==============================================
-- ==============================================
-- ======= 5/ Configuration setter smoke ========
-- ==============================================
-- ==============================================

helpers.describe("prediction_engine — configuration setters", function()
	helpers.it("set_llm_enabled accepts boolean", function()
		runtime_llm_enabled_calls = {}
		warmup_schedule_reasons = {}
		helpers.assert_true(PE.set_llm_enabled(true))
		helpers.assert_eq(PE.get_llm_enabled(), true)
		helpers.assert_eq(runtime_llm_enabled_calls[#runtime_llm_enabled_calls], true)
		helpers.assert_eq(warmup_schedule_reasons[#warmup_schedule_reasons], "set_llm_enabled")
		helpers.assert_true(PE.set_llm_enabled(false))
		helpers.assert_eq(PE.get_llm_enabled(), false)
		helpers.assert_eq(runtime_llm_enabled_calls[#runtime_llm_enabled_calls], false)
	end)

	helpers.it("set_llm_temperature does not throw", function()
		PE.set_llm_temperature(0.7)
	end)

	helpers.it("set_llm_num_predictions does not throw", function()
		PE.set_llm_num_predictions(5)
	end)

	for _, mode in ipairs({ "false", "nil", "throw" }) do
		helpers.it("does not publish or warm a model after core " .. mode,
			function()
				local core = package.loaded["ai.engine"]
				local original_setter = core.set_llm_model_ollama
				core.set_llm_model_ollama = function()
					if mode == "throw" then error("core model refusal") end
					if mode == "false" then return false end
					return nil
				end
				helpers.assert_true(PE.set_llm_enabled(true))
				warmup_schedule_reasons = {}
				helpers.assert_eq(PE.set_llm_model("refused-model"), false)
				helpers.assert_eq(warmup_schedule_reasons, {},
					"a refused core identity must not acquire a warmup successor")

				core.set_llm_model_ollama = function() return true end
				helpers.assert_true(PE.set_llm_model("refused-model"))
				helpers.assert_eq(warmup_schedule_reasons, { "set_llm_model" })
				core.set_llm_model_ollama = original_setter
				helpers.assert_true(PE.set_llm_enabled(false))
		end)
	end

	for _, mode in ipairs({ "false", "nil", "throw" }) do
		helpers.it("propagates model warmup " .. mode .. " until an exact retry",
			function()
				local warmup = package.loaded["ai.engine.local_servers.warmup_controller"]
				local original_schedule = warmup.schedule_warmup_with_retry
				helpers.assert_true(PE.set_llm_enabled(true))
				local schedule_calls = 0
				warmup.schedule_warmup_with_retry = function()
					schedule_calls = schedule_calls + 1
					if mode == "throw" then error("warmup scheduling refusal") end
					if mode == "false" then return false end
					return nil
				end
				local model = "warmup-refusal-" .. mode
				local test_ok, test_error = xpcall(function()
					helpers.assert_eq(PE.set_llm_model(model), false,
						"a retained warmup owner cannot be acknowledged as committed")
					helpers.assert_eq(schedule_calls, 1)

					warmup.schedule_warmup_with_retry = function()
						schedule_calls = schedule_calls + 1
						return true
					end
					helpers.assert_true(PE.set_llm_model(model),
						"reasserting the same model must retry its warmup acquisition")
					helpers.assert_eq(schedule_calls, 2)
				end, debug.traceback)

				warmup.schedule_warmup_with_retry = original_schedule
				PE.set_llm_enabled(false)
				if not test_ok then error(test_error, 0) end
			end)
	end

	for _, boundary in ipairs({ "reset", "backend", "core", "warmup" }) do
		helpers.it("preserves a nested model successor across reentrant " .. boundary,
			function()
				local core = package.loaded["ai.engine"]
				local warmup = package.loaded["ai.engine.local_servers.warmup_controller"]
				local original_reset = PE.reset
				local original_backend = core.get_backend
				local original_setter = core.set_llm_model_ollama
				local original_schedule = warmup.schedule_warmup_with_retry
				local reenter = true
				local nested_result = nil
				local nested_model = "nested-" .. boundary

				local function run_nested_once()
					if not reenter then return end
					reenter = false
					nested_result = PE.set_llm_model(nested_model)
				end

				helpers.assert_true(PE.set_llm_enabled(boundary == "warmup"))
				if boundary == "reset" then
					PE.reset = function(...)
						run_nested_once()
						if reenter then return true end
						return original_reset(...)
					end
				elseif boundary == "backend" then
					core.get_backend = function()
						run_nested_once()
						return "ollama"
					end
				elseif boundary == "core" then
					core.set_llm_model_ollama = function()
						run_nested_once()
						return true
					end
				else
					warmup.schedule_warmup_with_retry = function()
						run_nested_once()
						return true
					end
				end

				local test_ok, test_error = xpcall(function()
					helpers.assert_eq(PE.set_llm_model("outer-" .. boundary), false,
						"a stale outer model transition cannot report committed")
					helpers.assert_true(nested_result)
					helpers.assert_eq(read_upvalue(PE.set_llm_model, "active_model"), nested_model,
						"the nested model successor must remain authoritative")
				end, debug.traceback)

				PE.reset = original_reset
				core.get_backend = original_backend
				core.set_llm_model_ollama = original_setter
				warmup.schedule_warmup_with_retry = original_schedule
				PE.set_llm_enabled(false)
				PE.set_llm_model("llama3")
				if not test_ok then error(test_error, 0) end
			end)
	end

	-- F-M10: a wrong-typed config.toml / plist value (e.g. max_words = "five")
	-- reached `<=`/`>` in the prompt_builder and `> 0` in the menu, crashing both.
	-- The setters now check the shared value schema and keep the value in force.
	helpers.it("min/max setters keep numeric runtime values without publishing hs.settings", function()
		local original_set = hs.settings.set
		local writes = {}
		hs.settings.set = function(key, value)
			writes[#writes + 1] = {key = key, value = value}
			return original_set(key, value)
		end
		local ok, values_or_error = xpcall(function()
			PE.set_llm_max_words("five")
			local max_found, mx = PE.get_llm_runtime_setting("llm_max_words")

			PE.set_llm_min_words("seven")
			local min_found, mn = PE.get_llm_runtime_setting("llm_min_words")

			-- A numeric string is refused too (value-validation): the stored type is
			-- a number, and the setter fails fast instead of coercing.
			local string_refused = PE.set_llm_max_words("12") == false
			local admitted = PE.set_llm_max_words(12) == true
			local beyond_refused = PE.set_llm_max_words(10001) == false
			local numeric_found, numeric_max = PE.get_llm_runtime_setting("llm_max_words")
			return {
				max_found = max_found,
				max_value = mx,
				min_found = min_found,
				min_value = mn,
				numeric_found = numeric_found,
				numeric_max = numeric_max,
				string_refused = string_refused,
				admitted = admitted,
				beyond_refused = beyond_refused,
			}
		end, debug.traceback)
		hs.settings.set = original_set
		if not ok then error(values_or_error, 0) end

		local values = values_or_error
		helpers.assert_eq(values.max_found, true)
		local mx = values.max_value
		helpers.assert_eq(type(mx), "number")
		-- Exactly the comparison that crashed on the raw string.
		-- The comparison crashed pre-fix on a string. Asserting the TYPE is what the
		-- fix guarantees, and it is stronger than "this one comparison did not raise".
		helpers.assert_eq(type(mx), "number", "a coerced max must be a number, not a string")
		helpers.assert_eq(values.min_found, true)
		helpers.assert_eq(type(values.min_value), "number")
		helpers.assert_eq(values.numeric_found, true)
		helpers.assert_eq(values.numeric_max, 12)
		helpers.assert_true(values.string_refused, "a string is refused at the engine boundary")
		helpers.assert_true(values.admitted, "a declared whole number is admitted")
		helpers.assert_true(values.beyond_refused, "a value past the declared maximum is refused")
		helpers.assert_eq(writes, {},
			"SettingsManager is the sole native plist publisher for min/max words")
	end)

	helpers.it("runtime getter observes every engine-owned transactional setting", function()
		for _, case in ipairs({
			{key = "llm_debounce", setter = "set_llm_debounce", value = 0.42},
			{key = "llm_max_words", setter = "set_llm_max_words", value = 21},
			{key = "llm_min_words", setter = "set_llm_min_words", value = 5},
			{key = "llm_temperature", setter = "set_llm_temperature", value = 0.64},
			{key = "llm_context_length", setter = "set_llm_context_length", value = 812},
			{key = "llm_num_predictions", setter = "set_llm_num_predictions", value = 4},
			{key = "llm_show_info_bar", setter = "set_llm_show_info_bar", value = false},
			{key = "llm_sequential_mode", setter = "set_llm_sequential_mode", value = true},
			{key = "llm_auto_raise_temp", setter = "set_llm_auto_raise_temp", value = true},
			{key = "llm_streaming", setter = "set_llm_streaming", value = true},
			{key = "llm_streaming_multi", setter = "set_llm_streaming_multi", value = true},
			{key = "llm_pred_indent", setter = "set_llm_pred_indent", value = 2},
			{key = "llm_nav_modifiers", setter = "set_llm_nav_modifiers", value = {"ctrl"}},
			{key = "llm_val_modifiers", setter = "set_llm_val_modifiers", value = {"shift"}},
			{key = "llm_instant_on_word_end", setter = "set_llm_instant_on_word_end", value = true},
			{key = "llm_url_bar_filter_enabled", setter = "set_llm_url_bar_filter_enabled", value = false},
			{key = "llm_secure_field_filter_enabled", setter = "set_llm_secure_field_filter_enabled", value = false},
			{key = "llm_disabled_apps", setter = "set_llm_disabled_apps", value = {{name = "Terminal"}}},
		}) do
			PE[case.setter](case.value)
			local found, value = PE.get_llm_runtime_setting(case.key)
			helpers.assert_eq(found, true, "runtime owner missing " .. case.key)
			helpers.assert_eq(value, case.value, "runtime owner returned stale " .. case.key)
		end
		local found, value = PE.get_llm_runtime_setting("not_a_setting")
		helpers.assert_eq(found, false)
		helpers.assert_nil(value)
	end)

	helpers.it("real bridge propagates the real engine debounce refusal and throw", function()
		local bridge = load_real_setting_bridge()
		helpers.assert_true(PE.set_llm_enabled(true))
		helpers.assert_true(PE.start_timer_word_end())
		local inactivity_timer = hs.timer.__timers[#hs.timer.__timers]
		helpers.assert_true(inactivity_timer ~= nil and inactivity_timer.running == true,
			"the production engine must own one exact scheduled debounce timer")

		local old_found, old_debounce = PE.get_llm_runtime_setting("llm_debounce")
		helpers.assert_eq(old_found, true)
		local original_stop = inactivity_timer.stop
		inactivity_timer.stop = function() return false end
		local call_ok, refused = pcall(bridge.set_llm_debounce, 0.73)
		inactivity_timer.stop = original_stop
		local restored = PE.set_llm_debounce(old_debounce)
		helpers.assert_true(call_ok)
		helpers.assert_eq(refused, false,
			"the bridge must expose the engine timer's exact false refusal")
		helpers.assert_eq(restored, true)

		local original_temperature = PE.set_llm_temperature
		PE.set_llm_temperature = function() error("real engine boundary exploded") end
		local throw_ok, throw_error = pcall(bridge.set_llm_temperature, 0.8)
		PE.set_llm_temperature = original_temperature
		helpers.assert_eq(throw_ok, false)
		helpers.assert_true(tostring(throw_error):find(
			"real engine boundary exploded", 1, true) ~= nil)
		helpers.assert_true(PE.set_llm_enabled(false))
	end)

	helpers.it("set_llm_debounce updates the next one-shot without throwing", function()
		PE.set_llm_debounce(0.5)
	end)

	helpers.it("set_llm_val_modifiers normalizes a string", function()
		PE.set_llm_val_modifiers("cmd")
		local mods = PE.get_validation_mods()
		helpers.assert_eq(type(mods), "table")
	end)

	helpers.it("set_llm_nav_modifiers normalizes a table", function()
		PE.set_llm_nav_modifiers({ "ctrl", "shift" })
		local mods = PE.get_navigation_mods()
		helpers.assert_eq(type(mods), "table")
		helpers.assert_eq(#mods, 2)
	end)

	helpers.it("set_llm_disabled_apps does not throw", function()
		PE.set_llm_disabled_apps({ "com.apple.Terminal" })
	end)

	helpers.it("set_llm_streaming accepts boolean", function()
		PE.set_llm_streaming(true)
		PE.set_llm_streaming(false)
	end)

	helpers.it("set_preview_ai_enabled accepts boolean", function()
		PE.set_preview_ai_enabled(true)
		PE.set_preview_ai_enabled(false)
		PE.set_preview_ai_enabled(true)
	end)
end)




-- ==========================================
-- ==========================================
-- ======= 6/ consume() edge cases ==========
-- ==========================================
-- ==========================================

helpers.describe("prediction_engine — consume()", function()
	helpers.it("consume(1) returns nil pair when no predictions loaded", function()
		local pred, all = PE.consume(1)
		helpers.assert_nil(pred)
		-- When index is invalid, all_preds is also nil per the implementation contract.
		helpers.assert_nil(all)
	end)

	helpers.it("consume(99) does not throw", function()
		PE.consume(99)
	end)
end)




-- ==========================================
-- ==========================================
-- ======= 7/ stop_timer safety =============
-- ==========================================
-- ==========================================

helpers.describe("prediction_engine — timer safety", function()
	helpers.it("stop_timer does not throw when no request is in flight", function()
		PE.stop_timer()
	end)

	helpers.it("start_timer refuses to arm without a delay (word-boundary trigger)", function()
		-- Nothing arms inside a word: a completed word goes through
		-- start_timer_word_end, so a delay-less start is a caller bug.
		local ok, err = pcall(PE.start_timer)
		helpers.assert_eq(ok, false, "a delay-less start must raise")
		helpers.assert_contains(tostring(err), "start_timer needs a delay")
	end)

	helpers.it("start_timer with override does not throw (regression for timer replacement)", function()
		-- Called directly: a raise fails with the real error.
		PE.start_timer(10.0)
		helpers.assert_eq(type(PE.start_timer), "function", "and must leave the engine callable")
	end)

	helpers.it("start_timer_word_end does not throw", function()
		PE.start_timer_word_end()
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 8/ perform_check dispatch (no-prediction regression) ====
-- =================================================================
-- =================================================================
-- Regression for the silent "green dot but no prediction" bug: perform_check
-- called StreamingHandler.ngram_predict(buffer), a function the production
-- StreamingHandler never implemented — only this test file's stub provided it.
-- The dangling call threw inside the hs.timer.delayed callback (Hammerspoon
-- swallowed the error to its Console), so every request died after the prompt
-- builder accepted the signature and BEFORE the backend dispatch — no prediction
-- ever appeared even when the backend was ready.
--
-- The stubs above now mirror the real StreamingHandler surface (no ngram_predict),
-- so this test reproduces the crash before the fix and passes after it: with a
-- ready backend and a fresh buffer, perform_check MUST reach
-- core_llm.fetch_llm_prediction.

helpers.describe("prediction_engine — perform_check dispatch", function()
	helpers.it("dispatches a backend request when ready (no dependency on a removed ngram_predict)", function()
		local core = package.loaded["ai.engine"]
		local dispatched = false
		local prev_fetch = core.fetch_llm_prediction
		core.fetch_llm_prediction = function(...) dispatched = true end

		-- Guard: the real StreamingHandler exposes no ngram_predict — calling one
		-- would be the exact bug this test exists to catch.
		helpers.assert_nil(
			package.loaded["ai.engine.api.streaming_handler"].ngram_predict,
			"StreamingHandler must not require an ngram_predict helper"
		)

		PE.set_llm_enabled(true)
		PE.init({
			buffer = "stale cursor text",
			llm_buffer = "hello wor",
			mappings = {},
			DELAYS = { llm_prediction = 0 },
		})

		-- force_trigger = true bypasses the freshness and backend-floor guards so
		-- the call goes straight to dispatch.
		local ok, err = pcall(function() PE.perform_check(true) end)

		core.fetch_llm_prediction = prev_fetch
		PE.set_llm_enabled(false)

		helpers.assert_true(ok, "perform_check must not throw on the dispatch path: " .. tostring(err))
		helpers.assert_true(dispatched, "perform_check must dispatch fetch_llm_prediction when the backend is ready")
		helpers.assert_eq(last_prompt_buffer, "hello wor",
			"prompt construction must read only the independent LLM context")
	end)

	helpers.it("app-profile: the profile mapped to the focused application is the one the backend runs", function()
		local core = package.loaded["ai.engine"]
		local Overrides = require("ai.engine.policy.app_profile_overrides")
		local previous_fetch, previous_find = core.fetch_llm_prediction, core.find_profile
		local sent
		core.find_profile = function(id) return id == "formal" and { id = "formal", label = "Formal" } or nil end
		core.fetch_llm_prediction = function(...) sent = { profile = select(13, ...) } end
		local ok, err = xpcall(function()
			PE.set_llm_enabled(true)
			helpers.assert_true(PE.set_llm_app_profile_overrides(Overrides.encode({ ["com.slack.app"] = "formal" })))
			local found, text = PE.get_llm_runtime_setting("llm_app_profile_overrides")
			helpers.assert_true(found and text == Overrides.encode({ ["com.slack.app"] = "formal" }),
				"the transaction owner reads the stored text back")

			focused_app_for_test = "com.Slack.app"
			PE.init({ buffer = "hello wor", llm_buffer = "hello wor", mappings = {}, DELAYS = { llm_prediction = 0 } })
			PE.perform_check(true)
			helpers.assert_true(sent ~= nil and type(sent.profile) == "table" and sent.profile.id == "formal",
				"a request typed in the mapped application runs its profile")

			sent, focused_app_for_test = nil, "com.other.app"
			PE.init({ buffer = "hello wor ", llm_buffer = "hello wor ", mappings = {}, DELAYS = { llm_prediction = 0 } })
			PE.perform_check(true)
			helpers.assert_true(sent ~= nil, "the other application still gets its request")
			helpers.assert_nil(sent.profile, "and runs the menu's profile")

			helpers.assert_eq(PE.set_llm_app_profile_overrides("v1:***"), false, "an unreadable text is refused")
			local _, kept = PE.get_llm_runtime_setting("llm_app_profile_overrides")
			helpers.assert_eq(kept, Overrides.encode({ ["com.slack.app"] = "formal" }), "and leaves the map in force")
		end, debug.traceback)
		core.fetch_llm_prediction, core.find_profile = previous_fetch, previous_find
		PE.set_llm_app_profile_overrides("")
		PE.set_llm_enabled(false)
		focused_app_for_test = nil
		if not ok then error(err, 0) end
	end)

	helpers.it("(no-model-runtime) ready MLX cannot render, fetch, or warm without an active model", function()
		local core = package.loaded["ai.engine"]
		local tooltip = package.loaded["core.ui.ui.tooltip"]
		local warmup = package.loaded["ai.engine.local_servers.warmup_controller"]
		local previous_model = core.get_current_model
		local previous_backend = core.get_backend
		local previous_ready = core.is_backend_ready
		local previous_fetch = core.fetch_llm_prediction
		local previous_show_loading = tooltip.show_loading
		local previous_show_predictions = tooltip.show_predictions
		local previous_schedule = warmup.schedule_warmup_with_retry
		local shows, fetches, warmups = 0, 0, 0

		core.get_current_model = function() return "" end
		core.get_backend = function() return "mlx" end
		core.is_backend_ready = function() return true end
		core.fetch_llm_prediction = function() fetches = fetches + 1 end
		tooltip.show_loading = function() shows = shows + 1; return true end
		tooltip.show_predictions = function() shows = shows + 1; return true end
		warmup.schedule_warmup_with_retry = function() warmups = warmups + 1 end

		local ok, err = xpcall(function()
			PE.set_llm_enabled(true)
			warmups = 0
			PE.set_llm_model("")
			PE.init({
				buffer = "hello wor",
				llm_buffer = "hello wor",
				mappings = {},
				DELAYS = { llm_prediction = 0 },
			})
			PE.perform_check(true)
			helpers.assert_eq(shows, 0,
				"a stale MLX ready flag must not paint a loading or prediction surface")
			helpers.assert_eq(fetches, 0)
			helpers.assert_eq(warmups, 0,
				"No Model is a disabled identity, not an empty model to warm")
		end, debug.traceback)

		core.get_current_model = previous_model
		core.get_backend = previous_backend
		core.is_backend_ready = previous_ready
		core.fetch_llm_prediction = previous_fetch
		tooltip.show_loading = previous_show_loading
		tooltip.show_predictions = previous_show_predictions
		warmup.schedule_warmup_with_retry = previous_schedule
		PE.set_llm_enabled(false)
		if not ok then error(err, 0) end
	end)
end)


helpers.describe("prediction_engine — reset stays off the input I/O path", function()
	helpers.it("clears visible state synchronously but defers dismissal persistence", function()
		local core = package.loaded["ai.engine"]
		local streaming = package.loaded["ai.engine.api.streaming_handler"]
		local keystats = package.loaded["metrics.engine"]
		local scheduler = require("core.events.timer_scheduler")
		local previous_fetch = core.fetch_llm_prediction
		local previous_build = streaming.build_callbacks
		local previous_log = keystats.log_llm_dismissed
		local previous_after = scheduler.after
		local previous_cancel = scheduler.cancel
		local previous_on_settled = scheduler.onSettled
		local scheduled = {}
		local dismissal_calls = 0

		scheduler.after = function(_, callback)
			local handle = { timer = {}, fired = false, observers = {} }
			scheduled[#scheduled + 1] = function()
				if handle.fired then return end
				handle.fired = true
				handle.timer = nil
				for _, observer in ipairs(handle.observers) do observer() end
				handle.observers = {}
				callback()
			end
			return handle, true
		end
		scheduler.cancel = function(handle)
			if handle.timer == nil then return true end
			handle.timer = nil
			for _, observer in ipairs(handle.observers) do observer() end
			handle.observers = {}
			return true
		end
		scheduler.onSettled = function(handle, observer)
			if handle.timer == nil then observer(); return true end
			handle.observers[#handle.observers + 1] = observer
			return true
		end
		keystats.log_llm_dismissed = function()
			dismissal_calls = dismissal_calls + 1
		end
		streaming.build_callbacks = function(config)
			local function success(predictions)
				config.pending_predictions_ref.value = predictions
				config.predictions_visible_ref.value = true
			end
			return nil, success, function() end
		end
		core.fetch_llm_prediction = function(...)
			local on_success = select(7, ...)
			on_success({ { to_type = " completion", deletes = 0 } }, 1, true, false)
		end

		local ok, err = xpcall(function()
			PE.set_llm_enabled(true)
			PE.init({
				buffer = "hello wor",
				llm_buffer = "hello wor",
				mappings = {},
				DELAYS = { llm_prediction = 0 },
			})
			PE.perform_check(true)
			helpers.assert_true(PE.is_visible())

			PE.reset({ suppress_telemetry = true })
			helpers.assert_true(not PE.is_visible())
			helpers.assert_eq(#scheduled, 0,
				"a global pause reset may not acquire a deferred telemetry capability")
			helpers.assert_eq(dismissal_calls, 0)

			PE.perform_check(true)
			helpers.assert_true(PE.is_visible(),
				"positive control must republish a prediction before ordinary reset")
			PE.reset()
			helpers.assert_true(not PE.is_visible(),
				"stale predictions must be invalid immediately")
			helpers.assert_eq(dismissal_calls, 0,
				"reset must not persist telemetry in the caller's eventtap stack")
			helpers.assert_true(#scheduled > 0,
				"dismissal persistence must have a deferred continuation")
			for _, callback in ipairs(scheduled) do callback() end
			helpers.assert_eq(dismissal_calls, 1)
		end, debug.traceback)

		core.fetch_llm_prediction = previous_fetch
		streaming.build_callbacks = previous_build
		keystats.log_llm_dismissed = previous_log
		scheduler.after = previous_after
		scheduler.cancel = previous_cancel
		scheduler.onSettled = previous_on_settled
		PE.set_llm_enabled(false)
		if not ok then error(err, 0) end
	end)
end)





-- ====================================================================
-- ====================================================================
-- ======= 9/ Disabling the AI bubble is a teardown, not a hide =======
-- ====================================================================
-- ====================================================================

--- set_preview_ai_enabled(false) used to call a bare tooltip.hide(). That clears
--- the canvas and nothing else: predictions_visible stayed true, the pending set
--- stayed populated, and neither request counter moved — so an in-flight stream
--- still passed its own generation check and repainted the bubble the user had
--- just switched off. The teardown contract already existed in M.reset(); the
--- disable path simply did not use it.
helpers.describe("prediction_engine: turning the AI preview off tears the state down", function()

	helpers.it("hides forcibly rather than with the soft hide the dismiss contract forbids", function()
		local calls = {}
		local tt = package.loaded["core.ui.ui.tooltip"]
		local old_hide, old_forced = tt.hide, tt.hide_forced
		tt.hide        = function() calls[#calls + 1] = "hide"; return true end
		tt.hide_forced = function() calls[#calls + 1] = "hide_forced"; return true end

		PE.set_preview_ai_enabled(false)

		tt.hide, tt.hide_forced = old_hide, old_forced

		local saw_forced = false
		for _, c in ipairs(calls) do if c == "hide_forced" then saw_forced = true end end
		helpers.assert_true(saw_forced,
			"a soft hide clears the canvas without firing the cancel contract, so the engine "
			.. "still believes a prediction is on screen and an in-flight stream repaints it")
	end)

	helpers.it("leaves no prediction believed visible", function()
		PE.set_preview_ai_enabled(false)
		helpers.assert_eq(PE.is_visible(), false,
			"predictions_visible must be cleared by the disable, otherwise navigation and "
			.. "validation keystrokes keep being captured for a bubble that is gone")
	end)

	helpers.it("re-enabling does not resurrect the torn-down state", function()
		PE.set_preview_ai_enabled(false)
		PE.set_preview_ai_enabled(true)
		helpers.assert_eq(PE.is_visible(), false,
			"turning the preview back on must not make a previously pending set visible again")
	end)

end)





-- =================================================
-- =================================================
-- ======= 10/ Backend label acknowledgement =======
-- =================================================
-- =================================================

--- Drives the real panel, bridge and engine with inert external boundaries.
--- @param target string Backend selected while AI is off.
--- @param refuse_menu boolean Refuses the first API menu publication.
--- @param body function Assertions receiving the actual action and snapshots.
local function with_backend_label_composition(target, refuse_menu, body)
	local names = {
		"ai.engine", "core.i18n.engine.i18n", "core.logger.engine.logger", "menu.engine.manifest_menu",
		"ai.engine.local_servers.mlx_deps_checker", "ai.engine.ollama.deps_checker",
		"ai.ui.menu.runtime_install_offer", "ai.ui.menu.panels.backend_panel",
		"ai.ui.menu.models.mlx_repair_offer", "ai.engine.local_servers.mlx_bootstrap_diagnosis",
		"core.ui.engine.dialog_util", "core.ui.engine.notifications", "ai.engine.ollama.binary",
		"core.timing.engine.deferred_work", "ai.engine.api.backend_detector",
	}
	helpers.with_fresh_modules(names, function()
		local previous_label = read_upvalue(PE.set_llm_backend_name, "llm_backend_label")
		local previous_execute, previous_hs_execute = os.execute, hs.execute
		local record = { runtime = "mlx", persisted = "mlx", stops = 0,
			models = 0, installs = 0, commands = 0, menus = 0, errors = {} }
		local state = { llm_backend = "mlx", llm_enabled = false,
			llm_model_mlx = "mlx-model", llm_model_ollama = "ollama-model" }
		local function accepted() return true end
		local ok, err = xpcall(function()
			package.loaded["ai.engine"] = {
				DEFAULT_STATE = {},
				get_backend = function() return record.runtime end,
				set_backend = function(value) record.runtime = value; return true end,
				load_api_entries = accepted,
			}
			package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
			local logger = helpers.make_logger_stub()
			logger.error = function(_, message) record.errors[#record.errors + 1] = message end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["menu.engine.manifest_menu"] = { render_rows = function(rows) return rows end }
			local checker = require("tests.support.runtime_checker_stub")({
				check_and_install_deps = function() record.installs = record.installs + 1; return true end,
			})
			package.loaded["ai.engine.local_servers.mlx_deps_checker"] = checker
			package.loaded["ai.engine.ollama.deps_checker"] = checker
			os.execute = function() record.commands = record.commands + 1; return true end
			hs.execute = function() return "arm64" end
			local bridge = load_real_setting_bridge()
			bridge.set_llm_backend_name("MLX 🚀")
			local Panel = require("ai.ui.menu.panels.backend_panel")
			local _, rows = Panel.build({
				state = state, keymap = bridge, paused = false,
				models_mgr = { stop_mlx_server_if_needed = function(done, opts)
					helpers.assert_eq(opts.kind, "backend")
					record.stops = record.stops + 1
					return done()
				end },
				get_display_model_name = function(name) return name end,
				switch_model = function() record.models = record.models + 1; return true end,
				disable_model = accepted,
				save_prefs = function() record.persisted = state.llm_backend; return true end,
				reset_llm_health_status = accepted,
				WarmupCtrl = { warmup = accepted },
				update_menu = function()
					record.menus = record.menus + 1
					if refuse_menu then refuse_menu = false; return false end
					return true
				end,
			})
			local action = rows[target == "ollama" and 2 or 3].action
			helpers.assert_eq(type(action), "function", "off-state choice must remain actionable")
			body(action, record, state, function()
				return read_upvalue(PE.set_llm_backend_name, "llm_backend_label")
			end)
		end, debug.traceback)
		os.execute, hs.execute = previous_execute, previous_hs_execute
		PE.set_llm_backend_name(previous_label)
		if not ok then error(err, 0) end
	end)
end

helpers.describe("backend label: real panel bridge engine acknowledgement", function()
	for _, target in ipairs({ "ollama", "api" }) do
		helpers.it("commits " .. target .. " while AI is off through the real label setter", function()
			with_backend_label_composition(target, false, function(action, record, state, label)
				helpers.assert_eq(action(), true, "exact real setter acknowledgement must publish the choice")
				helpers.assert_eq(state.llm_backend, target)
				helpers.assert_eq(record.runtime, target)
				helpers.assert_eq(record.persisted, target)
				helpers.assert_eq(label(), target == "ollama" and "Ollama 🦙" or "API 🌐")
				helpers.assert_eq(record.stops, 1, "selection still requires the exact old server stop")
				helpers.assert_eq(record.installs, 0)
				helpers.assert_eq(record.commands, 0)
				helpers.assert_eq(record.errors, {})
			end)
		end)
	end

	helpers.it("acknowledges real label compensation before retrying a refused API successor", function()
		with_backend_label_composition("api", true, function(action, record, state, label)
			helpers.assert_eq(action(), false, "a real successor refusal must still be refused")
			helpers.assert_eq(state.llm_backend, "mlx")
			helpers.assert_eq(record.runtime, "mlx")
			helpers.assert_eq(record.persisted, "mlx")
			helpers.assert_eq(label(), "MLX 🚀", "the exact engine label must be compensated")
			helpers.assert_true(#record.errors > 0, "the rejected successor remains visible")
			record.errors = {}
			helpers.assert_eq(action(), true, "settled compensation must permit the next owned attempt")
			helpers.assert_eq(state.llm_backend, "api")
			helpers.assert_eq(record.runtime, "api")
			helpers.assert_eq(record.persisted, "api")
			helpers.assert_eq(label(), "API 🌐")
			helpers.assert_eq(record.commands, 0)
			helpers.assert_eq(record.installs, 0)
			helpers.assert_eq(record.errors, {})
		end)
	end)
end)
