--- tests/unit/ai/engine/mlx/test_warmup_gated_on_disable.lua

--- ==============================================================================
--- MODULE: Regression — api_mlx self-retry warmup stops on pause/disable (M-3)
--- DESCRIPTION:
--- api_mlx.warmup() has its own self-rescheduling retry chain (TimerScheduler.after
--- 2s) that is gated only on _is_ready/_load_failed/_warmup_in_flight. Before M-3,
--- calling pause_all() bumped warmup_controller._warmup_gen (stopping the scheduled
--- chain) but left api_mlx's own retry free to keep POSTing through the pause and
--- fire the "server ready" notification mid-pause.
---
--- Fix: api_mlx.stop_warmup() sets _warmup_stopped=true + bumps _warmup_gen; the
--- early check in M.warmup() short-circuits any pending retry. resume_warmup()
--- clears the flag. script_control.pause_all() calls stop_warmup(); resume_all()
--- calls resume_warmup() before re-arming warmup_controller.
---
--- THE DISABLE HALF WAS NEVER WIRED. stop_warmup() had exactly ONE production
--- caller — script_control.pause_all() — so only the PAUSE path was covered.
--- prediction_engine.set_llm_enabled(false) called M.reset(), which stops the
--- prediction timers and cancels streaming but never touched either warmup
--- driver. WarmupController's own chain went unnoticed because it self-guards on
--- _get_llm_enabled(); api_mlx's 2s self-retry has no such gate. With the MLX
--- backend and a large model, turning AI OFF in the tray menu therefore left the
--- 2s POST loop running indefinitely, and when the model finally loaded api_mlx
--- fired a user-facing "server ready" notification WHILE AI WAS DISABLED —
--- violating docs/memory project-macos-llm-runtime-enable-gate.
---
--- Fix: set_llm_enabled(false) now mirrors pause_all() — WarmupController.stop()
--- plus a pcall'd lazy api_mlx.stop_warmup(); the enable path mirrors
--- resume_all() with resume_warmup() before schedule_warmup_with_retry().
---
--- Tests:
---   1. api_mlx exports stop_warmup and resume_warmup.            (source)
---   2. M.warmup() has a _warmup_stopped guard.                   (source)
---   3. PAUSE/RESUME selects the exact MLX lifecycle endpoint.     (behavioural)
---   4. Exact owner APIs suppress their compatibility fallbacks.  (behavioural)
---   5. BEHAVIOURAL: set_llm_enabled(false) stops the self-retry POST loop.
---
--- Sections 1-2 are deliberately kept: they still encode the real pause-side
--- invariant. They were, however, a FALSE GREEN for the disable half — this file
--- was titled "stops on pause/disable" while only ever grepping script_control,
--- which has no bearing on set_llm_enabled. Section 3 closes that gap by
--- actually driving the retry chain across the gate.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Takes a selector unique to one production file rather than that file's
-- path, so moving or splitting a module cannot turn these invariants into
-- path errors.
local function read_src(selector)
	local src = helpers.read_driver_source(selector)
	return src
end





-- ======================================================================
-- ======================================================================
-- ======= 1/ api_mlx exports stop_warmup and resume_warmup (M-3) =======
-- ======================================================================
-- ======================================================================

helpers.describe("M-3: api_mlx self-retry gate (source — public API)", function()

	helpers.it("api_mlx.lua defines M.stop_warmup", function()
		local src = read_src("local function read_user_port_override") -- ai/engine/api/mlx.lua
		helpers.assert_true(src:find("function M%.stop_warmup", 1, false) ~= nil
			or src:find("M.stop_warmup", 1, true) ~= nil,
			"api_mlx must expose M.stop_warmup() so pause_all can stop the self-retry chain")
	end)

	helpers.it("api_mlx.lua defines M.resume_warmup", function()
		local src = read_src("local function read_user_port_override") -- ai/engine/api/mlx.lua
		helpers.assert_true(src:find("function M%.resume_warmup", 1, false) ~= nil
			or src:find("M.resume_warmup", 1, true) ~= nil,
			"api_mlx must expose M.resume_warmup() so resume_all can re-enable the retry chain")
	end)

	helpers.it("api_mlx.lua has a _warmup_stopped guard in M.warmup()", function()
		local src = read_src("local function read_user_port_override") -- ai/engine/api/mlx.lua
		helpers.assert_true(src:find("_warmup_stopped", 1, true) ~= nil,
			"M.warmup() must check _warmup_stopped to short-circuit mid-pause retries")
	end)
end)





-- ================================================================================
-- ================================================================================
-- ======= 2/ ScriptControl selects one exact lifecycle endpoint (M-3) =============
-- ================================================================================
-- ================================================================================

local SCRIPT_CONTROL_FIXTURE_MODULES = {
	"shortcuts.engine.script_control",
	"core.logger.engine.logger",
	"core.ui.engine.notifications",
	"core.i18n.engine.i18n",
	"platform.input.keycodes",
	"diagnostics.adapters.event_provenance",
	"platform.input.synthetic_input",
	"core.events.timer_scheduler",
	"platform.input.key_state",
	"gestures.engine.engine",
	"gestures.engine.actions",
	"ai.engine.api.mlx",
	"ai.engine.local_servers.warmup_controller",
	"ai.engine.api.ollama",
	"ai.engine.api.remote",
	"metrics.ui.wpm.menubar",
	"metrics.ui.wpm.widget",
	"keyboard.engine.runtime.onboarding",
	"core.ui.ui.tooltip",
	"metrics.engine",
}

--- Drives the real ScriptControl transaction over either the exact warmup-owner
--- API or its legacy compatibility surface. The explicit input drain proves no
--- owner is touched before PAUSE commits; counters make deleting or swapping one
--- endpoint observable without depending on implementation-local names.
local function exercise_script_control_warmup_transaction(use_exact_owner_api)
	return helpers.with_fresh_modules(SCRIPT_CONTROL_FIXTURE_MODULES, function()
		local calls = {}
		local function count(name)
			return function()
				calls[name] = (calls[name] or 0) + 1
				return true
			end
		end
		local function total_calls()
			local total = 0
			for _, value in pairs(calls) do total = total + value end
			return total
		end

		local idle_callback = nil
		local admission_fence = nil
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.ui.engine.notifications"] = { notify = function() end }
		package.loaded["platform.input.keycodes"] = {
			F13_KARABINER_RETURN = 106,
			F14_KARABINER_BACKSPACE = 107,
			F15_KARABINER_ESCAPE = 108,
			BACKSPACE = 51,
			RETURN = 36,
			ESCAPE = 53,
		}
		package.loaded["diagnostics.adapters.event_provenance"] = {}
		package.loaded["platform.input.key_state"] = {
			is_right_altgr_held = function() return false end,
			describe_held_modifiers = function() return "(none)" end,
		}
		package.loaded["platform.input.synthetic_input"] = {
			when_idle = function(callback)
				idle_callback = callback
				return true
			end,
			acquire_admission_fence = function()
				if admission_fence ~= nil then return nil end
				admission_fence = { active = true }
				return admission_fence
			end,
			release_admission_fence = function(token)
				if token ~= admission_fence or token.active ~= true then return false end
				token.active = false
				admission_fence = nil
				return true
			end,
			admission_open = function() return admission_fence == nil end,
		}
		package.loaded["core.events.timer_scheduler"] = {
			every = function() return { timer = nil }, true end,
			cancel = function() return true end,
		}
		package.loaded["gestures.engine.engine"] = {}
		package.loaded["gestures.engine.actions"] = {
			get_label = function(name) return name end,
			execute_single = function() return true end,
			SG_NAMES = { "none", "script_pause_toggle" },
			AX_NAMES = {},
		}

		local mlx_api = {
			stop_warmup = count("mlx_stop_fallback"),
			resume_warmup = count("mlx_resume"),
		}
		local warmup_controller = {
			stop = count("controller_stop_fallback"),
			schedule_warmup_with_retry = count("controller_schedule_fallback"),
		}
		if use_exact_owner_api then
			mlx_api.pause_warmup = count("mlx_pause_exact")
			warmup_controller.pause_warmup = count("controller_pause_exact")
			warmup_controller.resume_warmup = count("controller_resume_exact")
		end
		package.loaded["ai.engine.api.mlx"] = mlx_api
		package.loaded["ai.engine.local_servers.warmup_controller"] = warmup_controller
		package.loaded["ai.engine.api.ollama"] = {
			pause_warmup = function() return true end,
			resume_warmup = function() return true end,
		}
		package.loaded["ai.engine.api.remote"] = {
			pause_warmup = function() return true end,
			resume_warmup = function() return true end,
		}
		package.loaded["metrics.ui.wpm.menubar"] = {
			is_running = function() return false end,
			stop = function() return true end,
			resume_after_pause = function() return true end,
		}
		package.loaded["metrics.ui.wpm.widget"] = {
			is_running = function() return false end,
			stop = function() return true end,
			resume_after_pause = function() return true end,
		}
		package.loaded["keyboard.engine.runtime.onboarding"] = { stop = function() return true end }
		package.loaded["core.ui.ui.tooltip"] = { hide_forced = function() return true end }
		package.loaded["metrics.engine"] = { resync_context = function() return true end }

		local ScriptControl = helpers.load_with_stubs("shortcuts.engine.script_control")
		local pause_accepted = ScriptControl.pause_all()
		local before_drain = total_calls()
		local pending_before_drain = ScriptControl.is_pause_transition_pending()
		local paused_before_drain = ScriptControl.is_paused()
		if idle_callback then idle_callback() end
		local paused_after_drain = ScriptControl.is_paused()
		local resume_accepted = ScriptControl.resume_all()
		local paused_after_resume = ScriptControl.is_paused()
		local fence_released = admission_fence == nil
		ScriptControl.stop()

		return {
			calls = calls,
			pause_accepted = pause_accepted,
			before_drain = before_drain,
			pending_before_drain = pending_before_drain,
			paused_before_drain = paused_before_drain,
			paused_after_drain = paused_after_drain,
			resume_accepted = resume_accepted,
			paused_after_resume = paused_after_resume,
			fence_released = fence_released,
		}
	end)
end

helpers.describe("M-3: ScriptControl selects the exact warmup lifecycle endpoint", function()
	helpers.it("commits PAUSE/RESUME through exact APIs without invoking fallbacks", function()
		local result = exercise_script_control_warmup_transaction(true)
		helpers.assert_true(result.pause_accepted)
		helpers.assert_true(result.pending_before_drain)
		helpers.assert_eq(result.paused_before_drain, false)
		helpers.assert_eq(result.before_drain, 0,
			"the owner inventory must not run before SyntheticInput declares the boundary idle")
		helpers.assert_true(result.paused_after_drain,
			"delivering the exact input drain must commit PAUSED")
		helpers.assert_eq(result.calls.mlx_pause_exact, 1)
		helpers.assert_eq(result.calls.mlx_stop_fallback, nil,
			"api_mlx.stop_warmup is only a compatibility fallback when pause_warmup exists")
		helpers.assert_eq(result.calls.controller_pause_exact, 1)
		helpers.assert_eq(result.calls.controller_stop_fallback, nil)
		helpers.assert_true(result.resume_accepted)
		helpers.assert_eq(result.paused_after_resume, false)
		helpers.assert_eq(result.calls.mlx_resume, 1)
		helpers.assert_eq(result.calls.controller_resume_exact, 1)
		helpers.assert_eq(result.calls.controller_schedule_fallback, nil,
			"schedule_warmup_with_retry must not be called when resume_warmup owns the inverse")
		helpers.assert_true(result.fence_released)
	end)

	helpers.it("keeps the compatibility fallback reachable when exact owner APIs are absent", function()
		local result = exercise_script_control_warmup_transaction(false)
		helpers.assert_true(result.paused_after_drain)
		helpers.assert_eq(result.paused_after_resume, false)
		helpers.assert_eq(result.calls.mlx_stop_fallback, 1)
		helpers.assert_eq(result.calls.mlx_resume, 1)
		helpers.assert_eq(result.calls.controller_stop_fallback, 1)
		helpers.assert_eq(result.calls.controller_schedule_fallback, 1)
		helpers.assert_eq(result.calls.mlx_pause_exact, nil)
		helpers.assert_eq(result.calls.controller_pause_exact, nil)
		helpers.assert_eq(result.calls.controller_resume_exact, nil)
	end)
end)




-- ===============================================
-- ===============================================
-- ======= 3/ Behavioural Disable Gate ===========
-- ===============================================
-- ===============================================

-- Source greps cannot see this: they only prove script_control is wired, which
-- says nothing about set_llm_enabled. Here the real api_mlx retry chain is driven
-- across the gate — TimerScheduler.after QUEUES instead of firing, the HTTP client
-- counts POSTs and always answers non-200 (so warmup always reschedules itself),
-- and every queued callback is drained AFTER the gate closes.

-- Upper bound on drained callbacks. Without the fix every drained retry enqueues
-- two more, so an unbounded drain would never terminate.
local MAX_DRAINED_CALLBACKS = 50

helpers.describe("M-3: set_llm_enabled(false) stops the api_mlx self-retry chain (behavioural)", function()
	helpers.it("no warmup POST fires after the LLM enable gate closes", function()
		-- Save every module we are about to replace so the suite is left clean
		local saved = {}
		for _, name in ipairs({
			"core.network.adapters.http_client", "core.events.timer_scheduler", "ai.engine.api.mlx",
			"ai.engine.api.mlx_discovery", "ai.engine.prediction.engine",
			"ai.engine", "ai.engine.local_servers.warmup_controller", "ai.engine.prediction.prompt_builder",
			"ai.engine.api.streaming_handler", "ai.engine.prediction.app_filter", "ai.engine.api.common",
			"core.ui.ui.tooltip", "metrics.engine", "core.ui.engine.notifications", "platform.input.keycodes",
		}) do
			saved[name] = package.loaded[name] or false
		end

		-- Deferred timer queue: nothing runs until the drain below
		local timer_queue = {}
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, fn)
				local handle = { delay = delay, fn = fn, cancelled = false }
				timer_queue[#timer_queue + 1] = handle
				return handle, true
			end,
			every     = function(_, _) return { cancelled = false }, true end,
			cancel    = function(handle)
				if type(handle) == "table" then handle.cancelled = true; handle.timer = nil end
				return true
			end,
			cancelAll = function() end,
			now       = function() return 0 end,
			awake_time = function() return 0 end,
		}

		-- Counting HTTP client: always non-200 so warmup always self-reschedules
		local post_count = 0
		package.loaded["core.network.adapters.http_client"] = {
			new = function()
				return {
					post = function(_url, _headers, _payload, cb)
						post_count = post_count + 1
						if cb then cb({ ok = false, status = 500, body = "" }) end
						return true
					end,
					get      = function(_url, _headers, cb)
						if cb then cb({ ok = false, status = 500, body = "" }) end
						return true
					end,
					cancel   = function() return true end,
					isActive = function() return false end,
				}
			end,
		}

		-- Discovery already done, so warmup goes straight to the POST
		package.loaded["ai.engine.api.mlx_discovery"] = {
			init                     = function(_) end,
			reset                    = function() return true end,
			stop                     = function() return true end,
			resume                   = function() return true end,
			is_active                = function() return false end,
			set_base_url             = function(_) end,
			is_discovered            = function() return true end,
			discover                 = function(cb) if cb then cb() end; return true end,
			mark_undiscovered        = function() end,
			set_expected_model_id    = function(_) end,
			get_completions_endpoint = function() return "http://127.0.0.1:3460/v1/completions" end,
			get_chat_endpoint        = function() return "http://127.0.0.1:3460/v1/chat/completions" end,
			get_server_model_id      = function() return "some-model" end,
			get_model_hf_path        = function() return nil end,
			read_active_model_arg    = function() return nil end,
		}

		-- Silence the "server ready" notification path
		package.loaded["core.ui.engine.notifications"] = { notify = function() end }

		-- Load the REAL api_mlx against those adapters
		package.loaded["ai.engine.api.mlx"] = nil
		local ApiMlx = require("ai.engine.api.mlx")

		-- Minimal prediction_engine dependency set
		package.loaded["ai.engine"] = {
			DEFAULT_STATE = {
				llm_enabled = false, llm_temperature = 0.1, llm_context_length = 4000,
				llm_min_words = 2, llm_max_words = 0, llm_num_predictions = 3,
				llm_pred_indent = 0, llm_val_modifiers = { "alt" }, llm_nav_modifiers = { "ctrl" },
				llm_show_info_bar = false, llm_sequential_mode = false, llm_debounce = 0.3, llm_min_request_interval = 0,
				llm_auto_raise_temp = true, llm_streaming = false, llm_streaming_multi = false,
				llm_instant_on_word_end = false,
			},
			get_current_model       = function() return "some-model" end,
			get_backend             = function() return "mlx" end,
			set_llm_model_mlx       = function(_) end,
			set_llm_model_ollama    = function(_) end,
			set_runtime_llm_enabled = function(_) end,
			set_llm_streaming       = function(_) end,
			cancel_streaming        = function() return true end,
			is_backend_ready        = function() return false end,
			get_active_profile      = function() return nil end,
			fetch_llm_prediction    = function(...) end,
		}
		package.loaded["ai.engine.local_servers.warmup_controller"] = {
			schedule_warmup_with_retry = function(_) end,
			init = function(_) return true end, start = function() end, stop = function() end,
		}
		package.loaded["ai.engine.prediction.prompt_builder"]    = { build = function() return nil, "stubbed", nil end }
		package.loaded["ai.engine.api.streaming_handler"] = {
			init = function(_) return true end,
			build_callbacks = function(_) return function() end, function() end, function() end end,
			reset_failure_count = function() end, cancel_streaming = function() return true end,
		}
		package.loaded["ai.engine.prediction.app_filter"] = { is_blocked = function() return false end }
		package.loaded["ai.engine.api.common"] = {
			MIN_CALL_INTERVAL_SEC = 0.5,
			get_retry_policy = function() return 2, 0.18, 5 end,
		}
		package.loaded["platform.input.keycodes"] = { F16_LLM_CHAIN_SIGNAL = 106 }
		package.loaded["core.ui.ui.tooltip"] = {
			set_navigate_callback = function(_) end, set_enter_validates = function(_) end,
			set_chain_start = function(_) return true end, mark_chain_complete = function() return true end,
			get_current_index = function() return nil end, navigate = function(_) end,
			show = function() end, hide = function() return true end, hide_forced = function() return true end,
			set_llm_timeout = function(_) end, reset_llm_timer = function() end,
			show_loading = function() return true end, show_predictions = function() return true end,
			tint = function(_) return nil end,
		}
		package.loaded["metrics.engine"] = {
			get_live_stats = function() return { wpm_physical = 0 } end,
			log_llm_dismissed = function(_, _p) end,
		}

		package.loaded["ai.engine.prediction.engine"] = nil
		local PredictionEngine = require("ai.engine.prediction.engine")

		-- Arrange: a live, non-stopped warmup chain
		ApiMlx.reset_endpoints()
		ApiMlx.resume_warmup()
		PredictionEngine.set_llm_enabled(true)

		ApiMlx.warmup("some-model", nil)
		local initial_posts   = post_count
		local scheduled_after = #timer_queue

		-- Act: close the gate, THEN let every already-queued callback fire
		PredictionEngine.set_llm_enabled(false)

		local drained = 0
		local i = 1
		while i <= #timer_queue and drained < MAX_DRAINED_CALLBACKS do
			local handle = timer_queue[i]
			i = i + 1
			drained = drained + 1
			if handle and handle.fn then handle.fn() end
		end

		local observed = post_count

		-- Restore before asserting so a red assertion never leaves the suite poisoned
		for name, mod in pairs(saved) do package.loaded[name] = mod or nil end
		package.loaded["ai.engine.api.mlx"]           = nil
		package.loaded["ai.engine.prediction.engine"] = nil

		-- Arrangement guards: without these a broken setup (no POST, no retry armed)
		-- would satisfy the real assertion below for entirely the wrong reason
		helpers.assert_eq(initial_posts, 1,
			"the initial warmup must issue exactly one POST — otherwise the assertion below is meaningless")
		helpers.assert_true(scheduled_after > 0,
			"the non-200 response must have scheduled a 2s self-retry — otherwise there is no retry chain left to gate")

		helpers.assert_eq(observed, 1,
			"no warmup POST may fire after set_llm_enabled(false) — set_llm_enabled must call api_mlx.stop_warmup() " ..
			"exactly as script_control.pause_all() does, otherwise the 2s self-retry keeps POSTing while AI is off " ..
			"and eventually fires the user-facing 'server ready' notification with the LLM disabled (M-3)")
	end)
end)
