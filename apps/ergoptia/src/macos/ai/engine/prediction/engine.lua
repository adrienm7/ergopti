--- ai/engine/prediction/engine.lua

--- ==============================================================================
--- MODULE: LLM Prediction Engine
--- DESCRIPTION:
--- Owns the full lifecycle of AI-assisted text predictions: request dispatch,
--- streaming ingestion, deduplication, display, and state management. Extracted
--- from modules/keymap/llm_bridge so all LLM-specific logic is consolidated
--- under ai/data/ and the keymap bridge can focus on hotstring preview and
--- keystroke routing. App exclusion logic is also handled here as a private
--- helper, keeping it alongside the prediction pipeline that consumes it.
---
--- KEY RESPONSIBILITIES:
--- 1. State ownership: pending predictions, visibility flag, request counters,
---    inactivity / chain timers, and all LLM configuration.
--- 2. LLM pipeline: sends async requests, streams results progressively,
---    deduplicates candidates, and manages the auto-dismiss countdown.
--- 3. Chain trigger: after a prediction is accepted, arms F16 detection so the
---    next LLM request fires as soon as the HID queue drains.
--- 4. Public API surface: exposed to the keymap bridge and menu modules via
---    typed setters and query helpers; no shared mutable globals.
--- ==============================================================================

local M = {}

local hs = hs

local core_llm         = require("ai.engine")
local WarmupController = require("ai.engine.local_servers.warmup_controller")
local PromptBuilder    = require("ai.engine.prediction.prompt_builder")
local StreamingHandler = require("ai.engine.api.streaming_handler")
local ApiCommon        = require("ai.engine.api.common")
local AppFilter        = require("ai.engine.prediction.app_filter")
local InfoBar = require("ai.engine.request_plan.info_bar")
local PredictionTooltipPort = require("ai.adapters.prediction_tooltip_port")
local LivePlan = require("ai.engine.request_plan.live")
local AppProfileOverrides = require("ai.engine.policy.app_profile_overrides")
local Rewrite          = require("ai.engine.prediction.rewrite")
local RequestSettings  = require("ai.engine.settings.request_settings")
local PromptAction     = require("ai.engine.prediction.prompt_action")
local Logger           = require("core.logger.engine.logger")
local InitGuard = require("core.lifecycle.engine.init_guard")
local Timings          = require("core.timing.engine.timings")
local TimerScheduler   = require("core.events.timer_scheduler")
local RelaunchBreaker  = require("core.process.engine.relaunch_breaker")
local Storage          = require("core.fs.adapters.storage")
local FileSystem       = require("core.fs.adapters.file_system")
local JsonCodec        = require("core.fs.adapters.json_codec")
local Paths            = require("core.fs.engine.paths")
local i18n             = require("core.i18n.engine.i18n")
local Keycodes         = require("platform.input.keycodes")
local tooltip          = require("core.ui.ui.tooltip")
local keystats        = require("metrics.engine")
local ConfigKeys = require("settings.engine.keys")

local LOG    = "llm.prediction_engine"
local _state = nil  -- Shared keymap core state; injected via M.init()
local _runtime_guard = function() return true end
local _ollama_daemon_recovery_pending = false
local _ollama_daemon_recovery_inflight = false
local _ollama_daemon_recovery_generation = 0
local _ollama_daemon_recovery_timer = nil
-- Bounds the automatic restarts of the managed daemon; built on first use, reset when recovery retires.
local _ollama_restart_breaker = nil
local recover_ollama_daemon


local function runtime_guard_available()
	local ok, available = pcall(_runtime_guard)
	return ok and available == true
end

local function runtime_available()
	local available = runtime_guard_available()
	if available and _ollama_daemon_recovery_pending
		and type(recover_ollama_daemon) == "function"
		and recover_ollama_daemon() ~= true then
		return false
	end
	return available
end






--- ===================================
--- ===================================
--- ======= 1/ Module Constants =======
--- ===================================
--- ===================================

-- ── macOS key code ────────────────────────────────────────────────────────────

-- Synthetic "typing complete" signal sent by apply_prediction after all HID events.
-- Uses F16 — distinct from the F15 script-control kill-switch, so manually pressing
-- F15 cannot accidentally fire an LLM chain. Exported so the keymap bridge can
-- detect it without duplicating the constant.
local KEYCODE_LLM_CHAIN = Keycodes.F16_LLM_CHAIN_SIGNAL

local SPINNER_FPS = 6  -- Frames per second for the streaming progress spinner

-- Hard floor on the requested prediction count. A configured 0 (or a fraction that
-- floors to 0) would ask the backend for nothing at all and make the shared
-- prompt_builder's diversity/greedy branches meaningless.
local MIN_NUM_PREDICTIONS = 1

-- ── Timing constants ──────────────────────────────────────────────────────────

local CHAIN_FALLBACK_SEC  = Timings.sec("llm", "chain_fallback_ms")   -- Fire chain LLM if the F16 signal is somehow missed
local OLLAMA_RECOVERY_RETRY_SEC = Timings.sec("llm", "warmup_retry_base_ms")

-- Reference to the LLM engine defaults, used once at module load to seed Section 2
local LLM_DEFAULTS = core_llm.DEFAULT_STATE

-- ── Live mode ─────────────────────────────────────────────────────────────────

--- Reads the live-mode timing shared by the three drivers. A missing or
--- malformed file stops the engine from loading: live mode would otherwise run
--- with made-up numbers that no other driver uses.
--- @return table { debounce_sec = number, min_words = number }
local function load_live_config()
	local path = Paths.shared("ai/data/live.json")
	local raw = path and FileSystem.read(path) or nil
	local decoded = raw and JsonCodec.decode(raw) or nil
	local config, reason = LivePlan.config(decoded)
	if not config then
		error("prediction_engine: " .. tostring(path) .. " is unusable: " .. tostring(reason))
	end
	return { debounce_sec = config.debounce_ms / 1000, min_words = config.min_words }
end
local LIVE_CONFIG = load_live_config()

-- The notices of the live-mode transitions a user asked for
local LIVE_ON_KEY  = "llm.live.on"
local LIVE_OFF_KEY = "llm.live.off"






--- ================================
--- ================================
--- ======= 2/ Mutable State =======
--- ================================
--- ================================

-- ── Prediction pipeline ───────────────────────────────────────────────────────

-- Predictions currently loaded in the tooltip (empty when nothing is shown)
local pending_predictions = {}

-- Live mode: nil when off, else { profile_id = string, num_predictions = number|nil }
-- (nil count = the AI menu's). While on, the automatic typing trigger runs this
-- prompt instead of the menu's profile. Never persisted: off at every start.
local _live = nil

-- True while predictions are on screen and waiting for user interaction
local predictions_visible = false

-- True from the moment a typing pause arms the debounce, a prediction request
-- leaves or a chain is pending, until a reset or a user-activity revocation.
-- The pointer path reads it on every mouse event, so it stays a plain upvalue;
-- a stale true costs one extra revocation, never a missed one.
local _work_pending = false

-- Incremented each time a new LLM request is triggered; stale async callbacks
-- capture this value at request time and discard themselves when it changes
local llm_request_counter = 0

-- Tracks the currently active streaming fetch; finer-grained than llm_request_counter
-- because it resets on every individual fetch call, not only on new user input
local fetch_request_counter = 0

-- What the request in flight or the tooltip shown belongs to: { kind, fetch }.
-- kind is "automatic" (a prediction the typing pause asked for) or "explicit"
-- (an action the user asked for: a forced prediction, an answer surface); it
-- holds only while `fetch` is still the current fetch_request_counter, so any
-- reset or newer request retires it without a separate clean-up
local _activity = nil

-- Diagnostic watermark only: callback authority remains the fetch counter above
-- Cleared at the terminal callback or before logging an explicit revocation
local _request_log_id = nil

--- Retires the diagnostic for one exact dispatch without changing its authority.
--- @param request_id number|nil Existing fetch identifier.
--- @return number|nil Retired dispatch identifier.
local function retire_request_log(request_id)
	if request_id == nil or _request_log_id ~= request_id then return end
	_request_log_id = nil
	return request_id
end

--- Logs retirement only after the caller committed its ownership transition.
--- @param request_id number|nil Retired dispatch identifier.
--- @param reason string Revocation reason.
local function log_request_cancellation(request_id, reason)
	if request_id == nil then return end
	Logger.info(LOG, "LLM request cancelled (request=%d, reason=%s).", request_id, reason)
end

-- The last buffer+tail string sent to the LLM; prevents re-sending unchanged input
local last_buffer_signature = nil

-- ── Timers ────────────────────────────────────────────────────────────────────

-- Fires perform_check() after inactivity_debounce_sec of silence
local _inactivity_timer = nil
local timer_running
local stop_inactivity_timer
local _inactivity_generation = 0

-- Holds the profile name to forward when the rate-limit deferral re-arms the
-- inactivity timer; cleared by the timer callback after each deferred fire
local _deferred_profile_name = nil

-- Fallback: fires perform_check() if the F16 chain signal is somehow missed
local _chain_trigger_timer = nil
-- Next-runloop dispatch created after the owned F16 signal arrives.
local _chain_dispatch_timer = nil
-- Fences fallback and dispatch callbacks across reset/re-arm transitions.
local _chain_generation = 0

-- Deferred dismissal telemetry is a native capability too. It is normally
-- best-effort, but a global PAUSE must fence and settle every predecessor.
local _deferred_telemetry_generation = 0
local _deferred_telemetry_handles = {}

-- True between an accepted prediction and the F16 chain trigger that follows it
local chain_pending = false

-- Minimum gap between two automatic backend calls: protects paid APIs from
-- per-keystroke bursts and caps energy on local backends. The user sets it
-- (llm.trigger.min_request_interval_ms, shared with Linux); an explicit request
-- is never held. It is one value for every backend.
local request_floor_sec = LLM_DEFAULTS.llm_min_request_interval
-- The debounce and rate-floor decisions (_shared/ai/engine/request_plan): this
-- engine feeds the plan events and the clock, and owns the native timers and
-- the backend calls. The plan also holds when the last request went out.
local _plan = require("ai.engine.request_plan.debounce").new(function()
	return request_floor_sec * 1000
end)

-- The explicit requests with no fetch counter of their own (the tone step).
local _explicit = { tone_in_flight = false }

--- Asks the plan what pressing an explicit shortcut does while its previous
--- request may be in flight (a mashed shortcut): the new request is never
--- delayed, and the one in flight is cancelled at the backend. The caller has
--- already retired the old request's callbacks (fetch counter or generation),
--- so a cancellation that answers synchronously reaches nothing current.
--- @param key string The shortcut's identity, for the plan and the log.
--- @param in_flight boolean Whether a request of that shortcut may still run.
--- @return boolean superseded True when the request in flight was cancelled.
local function explicit_supersedes(key, in_flight)
	local ok, decisions = pcall(_plan.on_explicit, _plan, { key = key, in_flight = in_flight })
	if not ok then
		Logger.error(LOG, "Explicit request decision refused: %s", tostring(decisions))
		return false
	end
	if decisions[1].action ~= "supersede" then return false end
	Logger.info(LOG, "%s requested again: the request in flight is superseded.", key)
	local cancel_ok, cancel_err = xpcall(core_llm.cancel_streaming, debug.traceback)
	if not cancel_ok then
		Logger.error(LOG, "The superseded request could not be cancelled: %s", tostring(cancel_err))
	end
	return true
end

-- ── LLM engine configuration ─────────────────────────────────────────────────
-- Stub values that prevent crashes during the brief startup window before the
-- menu loads and calls the set_* setters. NOT the user-configured values.

local is_llm_enabled          = LLM_DEFAULTS.llm_enabled
local active_model            = core_llm.get_current_model()  -- Backend-aware; overridden by set_llm_model
local llm_display_name        = core_llm.get_current_model()  -- Human-readable label shown in the info bar
local llm_backend_label       = nil                           -- "Ollama 🦙", "MLX 🚀", or a custom label
local _model_transition_generation = 0
local temperature             = LLM_DEFAULTS.llm_temperature
local LlmContextLimit = require("ai.engine.context_limit")
local context_window_chars    = LLM_DEFAULTS.llm_context_length
local min_words               = tonumber(Storage.get("llm_min_words")) or LLM_DEFAULTS.llm_min_words
local max_words               = tonumber(Storage.get("llm_max_words")) or LLM_DEFAULTS.llm_max_words
local num_predictions         = LLM_DEFAULTS.llm_num_predictions
local prediction_indent       = LLM_DEFAULTS.llm_pred_indent
local validation_mods         = LLM_DEFAULTS.llm_val_modifiers
local navigation_mods         = LLM_DEFAULTS.llm_nav_modifiers
local show_info_bar           = LLM_DEFAULTS.llm_show_info_bar
local sequential_mode         = LLM_DEFAULTS.llm_sequential_mode
local inactivity_debounce_sec = LLM_DEFAULTS.llm_debounce
local excluded_apps              = {}
-- The application-to-profile map (llm.app_profile_overrides) and the stored text it came from
local app_profile_overrides      = {}
local app_profile_overrides_text = ""
-- The mapped profiles already reported missing
local missing_override_profiles = {}
local is_ai_preview_enabled      = true
-- Privacy gates, sourced from defaults.json like every other shared scalar. These
-- were hardcoded to true here while the shared value said false and Windows read
-- the shared value, so the same setting shipped with opposite defaults on the two
-- drivers. Canonical posture: password/secure fields blocked, URL bars allowed —
-- a credential is not a URL.
local url_bar_filter_enabled      = LLM_DEFAULTS.llm_disable_url_bars
local secure_field_filter_enabled = LLM_DEFAULTS.llm_disable_password_fields
local auto_raise_temperature  = LLM_DEFAULTS.llm_auto_raise_temp
local is_streaming_enabled       = LLM_DEFAULTS.llm_streaming
local is_streaming_multi_enabled = LLM_DEFAULTS.llm_streaming_multi  -- Show each variant as it streams in
local instant_on_word_end        = LLM_DEFAULTS.llm_instant_on_word_end  -- Bypass debounce at word boundaries
-- Inline mode (llm.trigger.inline_autotype): a finished prediction is typed
-- through the acceptance path instead of offered, as on Windows.
local inline_autotype            = LLM_DEFAULTS.llm_inline_autotype
-- What an automatic prediction does while a hotstring tooltip shows
-- (llm.trigger.while_hotstring_tooltip); nil reads the manifest default.
local while_hotstring_tooltip    = nil


--- Schedules one dismissal-telemetry callback behind an exact lifecycle fence.
--- @param callback function Deferred telemetry callback.
--- @return table handle Scheduler handle.
--- @return boolean committed True only when the native timer committed.
local function schedule_deferred_telemetry(callback)
	local generation = _deferred_telemetry_generation
	local owner = {
		handle = nil,
		authorized = true,
		committed = false,
		installing = true,
		native_settled = false,
		callback_pending = false,
		callback_running = false,
		callback_consumed = false,
	}
	_deferred_telemetry_handles[owner] = true

	local function release_owner()
		if owner.installing == true or owner.native_settled ~= true
			or owner.callback_running == true then
			return false
		end
		if owner.authorized == true and owner.committed == true
			and owner.callback_consumed ~= true then
			return false
		end
		_deferred_telemetry_handles[owner] = nil
		return true
	end

	local function deliver_callback()
		if owner.callback_pending ~= true or owner.callback_consumed == true
			or owner.native_settled ~= true then
			return false
		end
		if owner.committed ~= true then return false end
		if owner.authorized ~= true
			or generation ~= _deferred_telemetry_generation then
			release_owner()
			return false
		end
		owner.callback_consumed = true
		owner.callback_pending = false
		owner.callback_running = true
		local ok, detail = xpcall(callback, debug.traceback)
		owner.callback_running = false
		if not ok then
			Logger.error(LOG, "Prediction telemetry callback raised: %s", tostring(detail))
		end
		release_owner()
		return ok == true
	end

	local function timer_callback()
		if owner.callback_pending == true or owner.callback_consumed == true then
			return false
		end
		owner.callback_pending = true
		if owner.installing == true then return true end
		return deliver_callback()
	end

	local schedule_ok, handle_or_error, committed = xpcall(function()
		return TimerScheduler.after(0, timer_callback)
	end, debug.traceback)
	owner.installing = false
	if schedule_ok == true and type(handle_or_error) == "table" then
		owner.handle = handle_or_error
		local observer_ok, observer_result = xpcall(function()
			return TimerScheduler.onSettled(handle_or_error, function()
				owner.native_settled = true
				deliver_callback()
				release_owner()
			end)
		end, debug.traceback)
		if not observer_ok or observer_result ~= true then
			owner.authorized = false
			owner.committed = false
			local cancel_ok, settled = xpcall(function()
				return TimerScheduler.cancel(handle_or_error)
			end, debug.traceback)
			if cancel_ok == true and settled == true then
				owner.native_settled = true
				release_owner()
			end
			Logger.error(LOG,
				"Prediction telemetry settlement observer was not accepted: %s",
				tostring(observer_result))
			return handle_or_error, false
		end
	end
	if schedule_ok ~= true or type(handle_or_error) ~= "table"
		or committed ~= true or owner.authorized ~= true then
		owner.authorized = false
		owner.committed = false
		if owner.handle ~= nil then
			local cancel_ok, settled = xpcall(function()
				return TimerScheduler.cancel(owner.handle)
			end, debug.traceback)
			if cancel_ok == true and settled == true then
				owner.native_settled = true
				release_owner()
			end
		else
			owner.native_settled = true
			release_owner()
		end
		return handle_or_error, false
	end
	owner.committed = true
	deliver_callback()
	return owner.handle, true
end


--- Fences and settles every deferred telemetry timer without replay.
--- @return boolean settled True only after every exact timer settled.
local function settle_deferred_telemetry()
	_deferred_telemetry_generation = _deferred_telemetry_generation + 1
	local snapshot = {}
	for owner in pairs(_deferred_telemetry_handles) do
		snapshot[#snapshot + 1] = owner
	end
	local all_settled = true
	for _, owner in ipairs(snapshot) do
		owner.authorized = false
		owner.committed = false
		if owner.installing == true or owner.callback_running == true then
			all_settled = false
		elseif owner.native_settled == true then
			_deferred_telemetry_handles[owner] = nil
		elseif owner.handle == nil then
			owner.native_settled = true
			_deferred_telemetry_handles[owner] = nil
		else
			local ok, result = xpcall(function()
				return TimerScheduler.cancel(owner.handle)
			end, debug.traceback)
			if ok and result == true then
				owner.native_settled = true
				_deferred_telemetry_handles[owner] = nil
			else
				all_settled = false
				Logger.error(LOG,
					"Prediction telemetry timer remains owned: %s", tostring(result))
			end
		end
	end
	-- A native stop/running probe may synchronously re-enter an ordinary reset
	-- and publish a fresh telemetry owner. Preserve that successor and make the
	-- outer PAUSE retry instead of certifying a snapshot that is already stale.
	if next(_deferred_telemetry_handles) ~= nil then all_settled = false end
	return all_settled
end

--- Stable dependency identity for WarmupController. A retry after a later child
--- refuses must present the same function object, not a fresh closure that the
--- controller correctly treats as an ownership replacement attempt.
--- @return boolean enabled
local function get_runtime_llm_enabled()
	return is_llm_enabled
end

--- Returns whether Ollama still owns the enabled runtime identity.
--- @return boolean|nil active Nil means the identity could not be read safely.
--- @return string reason Stable diagnostic reason.
local function ollama_runtime_active()
	if is_llm_enabled ~= true then return false, "prediction runtime disabled" end
	if type(core_llm.get_runtime_llm_enabled) == "function" then
		local gate_ok, gate = xpcall(core_llm.get_runtime_llm_enabled, debug.traceback)
		if not gate_ok or type(gate) ~= "boolean" then
			return nil, "runtime LLM gate unreadable: " .. tostring(gate)
		end
		if gate ~= true then return false, "runtime LLM gate disabled" end
	end
	local backend_ok, backend = xpcall(core_llm.get_backend, debug.traceback)
	if not backend_ok or type(backend) ~= "string" then
		return nil, "backend identity unreadable: " .. tostring(backend)
	end
	if backend ~= "ollama" then return false, "backend is " .. backend end
	return true, "active Ollama runtime"
end

--- The breaker every automatic restart of the Ollama daemon goes through: a daemon
--- that fails to start or exits at once is restarted a bounded number of times,
--- then the user is told once and recovery stops (exit-loop audit 2026-12-20).
--- @return table breaker
local function ollama_restart_breaker()
	if _ollama_restart_breaker ~= nil then return _ollama_restart_breaker end
	_ollama_restart_breaker = RelaunchBreaker.new({
		label = "The Ollama daemon",
		max_attempts = Timings.count("llm", "ollama_daemon_restart_attempts"),
		-- The recovery retry timer already spaces the attempts (OLLAMA_RECOVERY_RETRY_SEC); the breaker counts them.
		backoff_ms = 0,
		stable_ms = Timings.ms("llm", "ollama_daemon_stable_ms"),
		now_ms = function() return TimerScheduler.now_ns() / 1e6 end,
		logger = Logger,
		tag = LOG,
		on_trip = function()
			local ok, sent = pcall(require("core.ui.engine.notifications").notify,
				i18n.get("llm.server_ollama_restart_stopped_title"),
				i18n.get("llm.server_ollama_restart_stopped_body"), "error")
			if not ok or sent == false then
				Logger.error(LOG, "The Ollama restart stop could not be shown: %s.", tostring(sent))
			end
		end,
	})
	return _ollama_restart_breaker
end

--- Cancels the exact daemon-recovery retry owner.
--- @return boolean settled
local function cancel_ollama_recovery_timer()
	local owned = _ollama_daemon_recovery_timer
	if type(owned) ~= "table" or owned.timer == nil then
		_ollama_daemon_recovery_timer = nil
		return true
	end
	local ok, settled = xpcall(function()
		return TimerScheduler.cancel(owned)
	end, debug.traceback)
	if _ollama_daemon_recovery_timer ~= owned then return true end
	if not ok or settled ~= true then
		Logger.error(LOG, "Ollama recovery retry timer remains owned: %s.", tostring(settled))
		return false
	end
	_ollama_daemon_recovery_timer = nil
	return true
end

--- Retires logical recovery after disable or backend supersession.
--- @param reason string Stable diagnostic reason.
--- @return boolean settled
local function retire_ollama_daemon_recovery(reason)
	_ollama_daemon_recovery_generation = _ollama_daemon_recovery_generation + 1
	_ollama_daemon_recovery_pending = false
	_ollama_daemon_recovery_inflight = false
	if cancel_ollama_recovery_timer() ~= true then return false end
	-- A disable or a backend change is the user's new request: the next daemon starts with no early exits.
	_ollama_restart_breaker = nil
	Logger.debug(LOG, "Ollama daemon recovery superseded: %s.", tostring(reason))
	return true
end

--- Arms one exact bounded-delay retry without overlapping native startup.
--- @param generation number Recovery generation.
--- @param reason string Failure reason that caused the retry.
--- @return boolean committed
local function arm_ollama_recovery_retry(generation, reason)
	if generation ~= _ollama_daemon_recovery_generation
		or _ollama_daemon_recovery_pending ~= true then return true end
	if type(_ollama_daemon_recovery_timer) == "table"
		and _ollama_daemon_recovery_timer.timer ~= nil then return true end
	local candidate
	local authorized = false
	local delivery_attempted = false
	local ok, handle, committed = xpcall(function()
		return TimerScheduler.after(OLLAMA_RECOVERY_RETRY_SEC, function()
			delivery_attempted = true
			if authorized ~= true or generation ~= _ollama_daemon_recovery_generation
				or _ollama_daemon_recovery_timer ~= candidate then return end
			_ollama_daemon_recovery_timer = nil
			recover_ollama_daemon()
		end)
	end, debug.traceback)
	candidate = handle
	if type(candidate) == "table" and candidate.timer ~= nil
		and _ollama_daemon_recovery_timer == nil then
		_ollama_daemon_recovery_timer = candidate
	end
	if not ok or committed ~= true or type(candidate) ~= "table"
		or candidate.timer == nil or delivery_attempted == true
		or _ollama_daemon_recovery_timer ~= candidate then
		if _ollama_daemon_recovery_timer == candidate then
			cancel_ollama_recovery_timer()
		end
		Logger.error(LOG, "Ollama recovery retry timer did not commit after %s: %s.",
			tostring(reason), tostring(handle))
		return false
	end
	authorized = true
	Logger.warn(LOG, "Ollama daemon restart failed (%s); retrying in %.0f seconds.",
		tostring(reason), OLLAMA_RECOVERY_RETRY_SEC)
	return true
end

--- Settles a daemon-exit recovery only after the native daemon is published.
--- A global pause retains the intent; disable/backend replacement retires it.
--- @return boolean committed True when recovery is owned, parked or superseded.
recover_ollama_daemon = function()
	if _ollama_daemon_recovery_pending ~= true then return true end
	if runtime_guard_available() ~= true then return true end
	if _ollama_daemon_recovery_inflight == true then return true end
	if type(_ollama_daemon_recovery_timer) == "table"
		and _ollama_daemon_recovery_timer.timer ~= nil then return true end
	local active, reason = ollama_runtime_active()
	if active == nil then
		Logger.error(LOG, "Ollama daemon recovery identity check failed: %s.", tostring(reason))
		return false
	end
	if active ~= true then return retire_ollama_daemon_recovery(reason) end

	local api = package.loaded["ai.engine.api.ollama"]
	if type(api) ~= "table" or type(api.ensure_running) ~= "function" then
		Logger.error(LOG, "Ollama daemon recovery owner is unavailable.")
		return false
	end
	local generation = _ollama_daemon_recovery_generation
	local breaker = ollama_restart_breaker()
	local admitted, refusal = breaker.admit()
	if not admitted then
		if refusal == RelaunchBreaker.TRIPPED then
			-- The breaker logged its one error and told the user; recovery stops until a disable or backend change.
			_ollama_daemon_recovery_pending = false
			return cancel_ollama_recovery_timer()
		end
		-- Backing off, or the last admitted restart has not reported its end yet: the retry asks again.
		return arm_ollama_recovery_retry(generation, "the previous restart has not reported its end")
	end
	_ollama_daemon_recovery_inflight = true
	local callback_ran = false
	local terminal_owned = false
	local function is_authorized()
		if generation ~= _ollama_daemon_recovery_generation
			or _ollama_daemon_recovery_pending ~= true
			or runtime_guard_available() ~= true then return false end
		local current = ollama_runtime_active()
		return current == true
	end
	local function on_settled(committed, detail)
		if callback_ran then return end
		callback_ran = true
		if generation ~= _ollama_daemon_recovery_generation then return end
		_ollama_daemon_recovery_inflight = false
		if runtime_guard_available() ~= true then
			Logger.debug(LOG, "Ollama daemon recovery parked after startup settlement.")
			-- A parked recovery is not a failed restart; a published daemon keeps its admitted run.
			if committed ~= true then breaker.abandon() end
			terminal_owned = true
			return
		end
		local current, current_reason = ollama_runtime_active()
		if current == nil then
			Logger.error(LOG, "Ollama daemon recovery settlement identity is unreadable: %s.",
				tostring(current_reason))
			-- The retry asks the breaker again: a failed start counts, a published daemon frees its slot.
			if committed ~= true then breaker.exited(false, tostring(current_reason)) else breaker.abandon() end
			terminal_owned = arm_ollama_recovery_retry(generation, tostring(current_reason))
			return
		end
		if current == false then
			terminal_owned = retire_ollama_daemon_recovery(current_reason)
			return
		end
		if committed ~= true then
			if breaker.exited(false, tostring(detail)) then
				_ollama_daemon_recovery_pending = false
				terminal_owned = true
				return
			end
			terminal_owned = arm_ollama_recovery_retry(generation, tostring(detail))
			return
		end
		local warmup_ok, scheduled = xpcall(function()
			return WarmupController.schedule_warmup_with_retry("ollama daemon exit")
		end, debug.traceback)
		if not warmup_ok or scheduled ~= true then
			Logger.error(LOG, "Ollama daemon recovery warmup did not commit: %s.", tostring(scheduled))
			terminal_owned = arm_ollama_recovery_retry(generation, "warmup scheduling refused")
			return
		end
		_ollama_daemon_recovery_pending = false
		terminal_owned = true
		Logger.warn(LOG, "Ollama daemon recovery committed; readiness warmup scheduled.")
	end
	local start_ok, accepted = xpcall(function()
		return api.ensure_running({
			is_authorized = is_authorized,
			on_settled = on_settled,
		})
	end, debug.traceback)
	if not start_ok or accepted ~= true then
		_ollama_daemon_recovery_inflight = false
		if callback_ran == true then return terminal_owned end
		if breaker.exited(false, tostring(accepted)) then
			_ollama_daemon_recovery_pending = false
			return true
		end
		return arm_ollama_recovery_retry(generation, tostring(accepted))
	end
	return true
end




-- ==========================================
-- ==========================================
-- ======= 3/ Configuration Setters =========
-- ==========================================
-- ==========================================


-- ==============================
-- ===== 3.1) AI Preview ========
-- ==============================

--- @param v boolean
--- @return boolean committed True once the flag and, when disabling, the teardown settled.
function M.set_preview_ai_enabled(v)
	is_ai_preview_enabled = (v == true)
	Logger.debug(LOG, "AI preview: %s.", is_ai_preview_enabled and "on" or "off")
	-- Disabling is a state TEARDOWN, not a UI hide. A bare tooltip.hide() clears
	-- the canvas and nothing else: predictions_visible stayed true, the pending
	-- set stayed populated, and neither request counter moved — so an in-flight
	-- stream still passed its own generation check and repainted the bubble the
	-- user had just switched off. M.reset() is the contract that actually holds:
	-- it clears the state, bumps both counters so late callbacks discard
	-- themselves, stops the chain timer and hides forcibly. Its refusal is
	-- returned: a caller acknowledging the switch must not claim a teardown
	-- that did not settle.
	if not v then return M.reset() == true end
	return true
end

--- @param color table|nil RGBA table, or nil to restore the module default.
function M.set_preview_ai_color(color)
	tooltip.set_accent_color("ai_prediction", color)
end



--- ===========================
--- ===== 3.2) LLM Config =====
--- ===========================

--- @return boolean committed True after the runtime prediction gate is applied.
function M.set_llm_enabled(enabled)
	is_llm_enabled = (enabled == true)
	local committed = true

	local function settle(label, fn, ...)
		if type(fn) ~= "function" then
			Logger.error(LOG, "LLM settlement '%s' is unavailable.", tostring(label))
			committed = false
			return false
		end
		local args = { ... }
		local ok, result = xpcall(function()
			return fn(table.unpack(args))
		end, debug.traceback)
		if not ok or result ~= true then
			Logger.error(LOG, "LLM settlement '%s' did not commit (result: %s).",
				tostring(label), tostring(result))
			committed = false
			return false
		end
		return true
	end

	settle("runtime gate", core_llm.set_runtime_llm_enabled, is_llm_enabled)
	Logger.info(LOG, "LLM %s.", is_llm_enabled and "enabled" or "disabled")
	-- The keys bound to an AI action follow the switch. Only a gate that is
	-- loaded has layers to tell, so this never loads it (and its listeners).
	local ai_actions = rawget(package.loaded, "shortcuts.engine.ai_actions")
	if ai_actions ~= nil then ai_actions.notify() end
	if not is_llm_enabled then
		-- Turning the AI off ends live mode too: turning it back on must not
		-- resume a translation the user no longer sees announced
		M.stop_live_prompt("AI disabled", true)
		-- The agent's automatic mode is disarmed too: its pause and requests go
		local agent_runner = rawget(package.loaded, "ai.engine.agent.runner")
		if agent_runner ~= nil then agent_runner.cancel_typing("AI off") end
		settle("Ollama daemon recovery retirement", retire_ollama_daemon_recovery,
			"prediction runtime disabled")
		settle("prediction reset", M.reset)
		-- Stop BOTH warmup drivers, exactly as script_control.pause_all() does.
		-- M.reset() only stops the prediction timers and cancels streaming; it never
		-- touches warmup. WarmupController's chain self-guards on _get_llm_enabled(),
		-- but api_mlx's own 2s self-retry is gated solely on _warmup_stopped — so
		-- without stop_warmup() it keeps POSTing after the user turned AI off and
		-- fires the "server ready" notification while AI is disabled (M-3).
		settle("warmup-controller stop", WarmupController.stop)
		local ok_api, api = pcall(require, "ai.engine.api.mlx")
		if ok_api and api and type(api.stop_warmup) == "function" then
			settle("MLX warmup stop", api.stop_warmup)
		else
			committed = false
		end
		-- Ollama needs the same invalidation: its warmup POST triggers the model load
		-- and can stay in flight for tens of seconds, so without this the response
		-- lands after the gate closed, flips _is_ready and fires the "server ready"
		-- notification while AI is off. Only the MLX leg was stopped (M-3's sibling).
		local ok_ol, ollama = pcall(require, "ai.engine.api.ollama")
		if ok_ol and ollama and type(ollama.stop_warmup) == "function" then
			settle("Ollama warmup stop", ollama.stop_warmup)
		else
			committed = false
		end
		-- Remote warmup may still own a Keychain token read before it owns an HTTP
		-- request. Disable must revoke that waiter too and consume any pause-resume
		-- intent, otherwise leaving PAUSED resurrects a provider the user disabled.
		local ok_remote, remote = pcall(require, "ai.engine.api.remote")
		if ok_remote and remote and type(remote.stop_warmup) == "function" then
			settle("Remote warmup stop", remote.stop_warmup)
		else
			committed = false
		end
		return committed
	end
	-- _warmup_stopped is owned by script_control.pause_all(); resume_all() clears it
	-- and re-arms both drivers itself. Clearing it here would revive the 2 s POST loop
	-- MID-PAUSE and fire the "server ready" notification while the driver is
	-- suspended — the same violation this function fixes on the disable side. Read
	-- through package.loaded rather than require() to avoid a circular dependency,
	-- exactly as perform_check does.
	local sc = package.loaded["shortcuts.engine.script_control"]
	if sc and type(sc.is_paused) == "function" and sc.is_paused() then
		Logger.debug(LOG, "set_llm_enabled(true) while paused — warmup stays parked until resume.")
		return committed
	end
	if not committed then return false end

	-- Symmetric to the disable-side pair: resume_warmup() clears the
	-- _warmup_stopped short-circuit BEFORE the controller re-arms, otherwise the
	-- scheduled warmup would immediately self-discard in M.warmup()'s guard
	local ok_api, api = pcall(require, "ai.engine.api.mlx")
	if ok_api and api and type(api.resume_warmup) == "function" then
		settle("MLX warmup resume", api.resume_warmup)
	else
		committed = false
	end
	settle("warmup-controller schedule", WarmupController.schedule_warmup_with_retry,
		"set_llm_enabled")
	return committed
end

--- @return boolean
function M.get_llm_enabled() return is_llm_enabled end

--- Updates the dormant engine identity after its core owner was configured.
--- This avoids dispatching a remote model identity to a local backend setter.
--- @param model_name string Active engine model identifier.
--- @return boolean settled No request or warmup is acquired.
function M.set_llm_configuration_model(model_name)
	if is_llm_enabled ~= false or type(model_name) ~= "string" then return false end
	if M.reset() ~= true then return false end
	active_model = model_name
	_model_transition_generation = _model_transition_generation + 1
	return true
end

function M.set_llm_model(model_name)
	_model_transition_generation = _model_transition_generation + 1
	local my_transition_generation = _model_transition_generation
	local changed = active_model ~= model_name
	if changed then
		-- Model identity owns every pending debounce and backend request.
		-- Tear those down before publishing the new identity so a completion from
		-- the old model cannot appear under the new menu selection.
		if M.reset() ~= true then return false end
		if _model_transition_generation ~= my_transition_generation then return false end
	end
	local backend = core_llm.get_backend()
	if _model_transition_generation ~= my_transition_generation then return false end
	local setter = backend == "mlx" and core_llm.set_llm_model_mlx
		or core_llm.set_llm_model_ollama
	local setter_ok, committed = xpcall(setter, debug.traceback, model_name)
	if setter_ok ~= true or committed ~= true then
		Logger.error(LOG, "Model setter refused '%s' for backend %s: %s.",
			tostring(model_name), tostring(backend), tostring(committed))
		return false
	end
	if _model_transition_generation ~= my_transition_generation then return false end
	active_model = model_name
	Logger.info(LOG, "Model set: '%s' (backend: %s).", tostring(model_name), tostring(backend))
	-- Trigger a warmup only when LLM is already enabled (avoids spurious requests
	-- during startup when set_llm_model fires before set_llm_enabled(true))
	if is_llm_enabled and type(model_name) == "string" and model_name ~= "" then
		local warmup_ok, accepted = xpcall(
			WarmupController.schedule_warmup_with_retry, debug.traceback,
			"set_llm_model")
		if _model_transition_generation ~= my_transition_generation then return false end
		if warmup_ok ~= true or accepted ~= true then
			Logger.error(LOG, "Model warmup scheduling was refused: %s.",
				tostring(accepted))
			return false
		end
	end
	return true
end

function M.set_llm_display_model_name(name)
	llm_display_name = name
	Logger.debug(LOG, "Model display name: '%s'.", tostring(name))
end

function M.set_llm_backend_name(label)
	llm_backend_label = label
	Logger.debug(LOG, "Backend label: '%s'.", tostring(label))
	return true
end

function M.set_llm_context_length(l)
	if not LlmContextLimit.valid(l) then
		Logger.error(LOG, "LLM context length refused: expected a finite value no greater than %d.",
			LlmContextLimit.MAX_CHARS)
		return false
	end
	context_window_chars = tonumber(l)
	Logger.debug(LOG, "Context window: %s chars.", tostring(context_window_chars))
	return true
end

function M.set_llm_temperature(t)
	-- Reaches `temperature <= GREEDY_TEMP_THRESHOLD` in the shared prompt_builder
	-- on the single-prediction path, which throws on a string: the shared value
	-- schema's declaration is checked first.
	local ValueCheck = require("settings.engine.value_check")
	local checked = ValueCheck.check_value(ValueCheck.declaration(require("settings.engine.keys").KEY.LLM_GENERATION_TEMPERATURE), t)
	if not checked.ok then
		-- Fails fast instead of coercing: the value keeps what was in force.
		Logger.error(LOG, "Temperature '%s' refused (%s).", tostring(t), checked.reason)
		return false
	end
	temperature = t
	Logger.debug(LOG, "Temperature: %s.", tostring(temperature))
	return true
end

function M.set_llm_num_predictions(n)
	-- Reaches `num_predictions > 1` in the shared prompt_builder — on the DEFAULT
	-- path, since llm_auto_raise_temp ships enabled — which throws on a string.
	-- Floor + clamp because a fractional or zero count would also make
	-- compute_temperature and the streaming batch logic behave nonsensically.
	local ValueCheck = require("settings.engine.value_check")
	local checked = ValueCheck.check_value(ValueCheck.declaration(require("settings.engine.keys").KEY.LLM_PROFILES_NUM_PREDICTIONS), n)
	if not checked.ok then
		-- Fails fast instead of coercing: the value keeps what was in force.
		Logger.error(LOG, "Prediction count '%s' refused (%s).", tostring(n), checked.reason)
		return false
	end
	num_predictions = math.max(MIN_NUM_PREDICTIONS, n)
	Logger.debug(LOG, "Prediction count: %s.", tostring(num_predictions))
	return true
end

function M.set_llm_pred_indent(v)
	prediction_indent = v
	Logger.debug(LOG, "Prediction indent: %s.", tostring(v))
end

function M.set_llm_show_info_bar(v)
	show_info_bar = (v == true)
	Logger.debug(LOG, "Info bar: %s.", show_info_bar and "visible" or "hidden")
end

function M.set_llm_sequential_mode(v)
	sequential_mode = (v == true)
	Logger.debug(LOG, "Sequential mode: %s.", sequential_mode and "on" or "off")
end

function M.set_llm_auto_raise_temp(v)
	auto_raise_temperature = (v == true)
	Logger.debug(LOG, "Auto temperature raise: %s.", auto_raise_temperature and "on" or "off")
end

function M.set_llm_streaming(v)
	is_streaming_enabled = (v == true)
	core_llm.set_llm_streaming(v)
	Logger.debug(LOG, "Streaming: %s.", is_streaming_enabled and "on" or "off")
end

function M.set_llm_streaming_multi(v)
	is_streaming_multi_enabled = (v == true)
	Logger.debug(LOG, "Streaming multi: %s.", is_streaming_multi_enabled and "on" or "off")
end

function M.set_llm_inline_autotype(v)
	inline_autotype = (v == true)
	Logger.debug(LOG, "Inline auto-type: %s.", inline_autotype and "on" or "off")
end

function M.set_llm_instant_on_word_end(v)
	instant_on_word_end = (v == true)
	Logger.debug(LOG, "Instant on word end: %s.", instant_on_word_end and "on" or "off")
end

--- The manifest's values and default of llm.trigger.while_hotstring_tooltip.
--- @return table|nil entry
local function while_hotstring_tooltip_entry()
	local ok, entry = pcall(function()
		return require("menu.engine.manifest_reader").find_entry_by_path(ConfigKeys.KEY.LLM_TRIGGER_WHILE_HOTSTRING_TOOLTIP)
	end)
	return ok and type(entry) == "table" and entry or nil
end

--- Sets what an automatic prediction does while a hotstring tooltip shows.
--- @param v string "wait" or "both" (the manifest's values).
--- @return boolean accepted False, with the previous value kept, for anything else.
function M.set_llm_while_hotstring_tooltip(v)
	local entry = while_hotstring_tooltip_entry()
	for _, accepted in ipairs(entry and entry.enum_values or {}) do
		if accepted == v then
			while_hotstring_tooltip = v
			if type(tooltip.set_shared_hotstring_stack) == "function" then
				tooltip.set_shared_hotstring_stack(v == "both")
			end
			Logger.debug(LOG, "AI prediction while a hotstring tooltip shows: %s.", v)
			return true
		end
	end
	Logger.error(LOG, "Refused AI prediction choice while a hotstring tooltip shows: %s.", tostring(v))
	return false
end

--- The choice in force: the menu's, the manifest default before it publishes one.
--- @return string|nil
local function current_while_hotstring_tooltip()
	if while_hotstring_tooltip ~= nil then return while_hotstring_tooltip end
	local entry = while_hotstring_tooltip_entry()
	return entry and entry.default or nil
end

--- Whether suggestions are shown together with the hotstring rows ("both").
--- @return boolean
function M.shows_with_hotstring_rows()
	return current_while_hotstring_tooltip() == "both"
end

--- Applies the stored per-application profile overrides.
--- @param text any The v1 text of llm.app_profile_overrides ("" for none).
--- @return boolean applied False when the text is unreadable, which leaves the map in force.
function M.set_llm_app_profile_overrides(text)
	local overrides, reason = AppProfileOverrides.decode(text)
	if overrides == nil then
		Logger.error(LOG, "Application profile overrides refused: %s.", tostring(reason))
		return false
	end
	app_profile_overrides = overrides
	app_profile_overrides_text = text or ""
	Logger.debug(LOG, "Application profile overrides: %d configured.", #AppProfileOverrides.rows(overrides))
	return true
end

function M.set_llm_disabled_apps(apps)
	excluded_apps = apps
	Logger.debug(LOG, "Excluded apps: %d configured.", type(apps) == "table" and #apps or 0)
end

function M.set_llm_url_bar_filter_enabled(v)
	url_bar_filter_enabled = (v ~= false)
	Logger.debug(LOG, "URL bar filter: %s.", url_bar_filter_enabled and "on" or "off")
end

function M.set_llm_secure_field_filter_enabled(v)
	secure_field_filter_enabled = (v ~= false)
	Logger.debug(LOG, "Secure field filter: %s.", secure_field_filter_enabled and "on" or "off")
end

--- Accepts either a string ("alt") or a table ({"alt", "cmd"}) for convenience,
--- since the menu may pass either form depending on the number of modifiers configured.
function M.set_llm_val_modifiers(mods)
	validation_mods = type(mods) == "string" and { mods } or mods or {}
	Logger.debug(LOG, "Validation modifiers: [%s].", table.concat(validation_mods, ", "))
end

function M.set_llm_nav_modifiers(mods)
	navigation_mods = type(mods) == "string" and { mods } or mods or {}
	Logger.debug(LOG, "Navigation modifiers: [%s].", table.concat(navigation_mods, ", "))
end

function M.set_llm_min_words(w)
	-- Coerce + fail closed: a value from config.toml / a half-written plist can be a
	-- string, which later reaches `<=`/`>` comparisons in the shared prompt_builder
	-- and `> 0` in the menu — both crash on a non-number. SettingsManager remains
	-- the sole native plist publisher; this setter owns runtime state only.
	local ValueCheck = require("settings.engine.value_check")
	local checked = ValueCheck.check_value(ValueCheck.declaration(require("settings.engine.keys").KEY.LLM_GENERATION_MIN_WORDS), w)
	if not checked.ok then
		-- Fails fast instead of coercing: the value keeps what was in force.
		Logger.error(LOG, "Min words '%s' refused (%s).", tostring(w), checked.reason)
		return false
	end
	min_words = w
	Logger.debug(LOG, "Min words: %s.", tostring(min_words))
	return true
end

function M.set_llm_max_words(w)
	local ValueCheck = require("settings.engine.value_check")
	local checked = ValueCheck.check_value(ValueCheck.declaration(require("settings.engine.keys").KEY.LLM_GENERATION_MAX_WORDS), w)
	if not checked.ok then
		-- Fails fast instead of coercing: the value keeps what was in force.
		Logger.error(LOG, "Max words '%s' refused (%s).", tostring(w), checked.reason)
		return false
	end
	max_words = w
	Logger.debug(LOG, "Max words: %s (0 = unlimited).", tostring(max_words))
	return true
end

--- Reads the actual engine-owned runtime value for one transactional menu key.
--- The boolean discriminator keeps a valid false value distinct from an unknown key.
--- @param key string Canonical preference key.
--- @return boolean found True when this engine owns the requested runtime value.
--- @return any value Current runtime value.
function M.get_llm_runtime_setting(key)
	if key == "llm_model" then return true, active_model end
	if key == "llm_display_model_name" then return true, llm_display_name end
	if key == "llm_backend_name" then return true, llm_backend_label end
	if key == "llm_debounce" then return true, inactivity_debounce_sec end
	if key == "llm_min_request_interval" then return true, request_floor_sec end
	if key == "llm_max_words" then return true, max_words end
	if key == "llm_min_words" then return true, min_words end
	if key == "llm_temperature" then return true, temperature end
	if key == "llm_context_length" then return true, context_window_chars end
	if key == "llm_num_predictions" then return true, num_predictions end
	if key == "llm_show_info_bar" then return true, show_info_bar end
	if key == "llm_sequential_mode" then return true, sequential_mode end
	if key == "llm_auto_raise_temp" then return true, auto_raise_temperature end
	if key == "llm_streaming" then return true, is_streaming_enabled end
	if key == "llm_streaming_multi" then return true, is_streaming_multi_enabled end
	if key == "llm_pred_indent" then return true, prediction_indent end
	if key == "llm_nav_modifiers" then return true, navigation_mods end
	if key == "llm_val_modifiers" then return true, validation_mods end
	if key == ConfigKeys.COMMAND.LLM_INSTANT_ON_WORD_END then return true, instant_on_word_end end
	if key == ConfigKeys.COMMAND.LLM_INLINE_AUTOTYPE then return true, inline_autotype end
	if key == ConfigKeys.COMMAND.LLM_WHILE_HOTSTRING_TOOLTIP then return true, current_while_hotstring_tooltip() end
	if key == "llm_url_bar_filter_enabled" then return true, url_bar_filter_enabled end
	if key == "llm_secure_field_filter_enabled" then
		return true, secure_field_filter_enabled
	end
	if key == "llm_disabled_apps" then return true, excluded_apps end
	if key == "llm_app_profile_overrides" then return true, app_profile_overrides_text end
	return false, nil
end


-- =====================================
-- ===== 3.3) Debounce / Timer =========
-- =====================================

--- Updates the inactivity debounce interval after settling any active one-shot.
function M.set_llm_debounce(seconds)
	-- Coerce for the same reason as the other numeric setters: the value is fed
	-- straight to setDelay() and to the adaptive-debounce arithmetic, and a string
	-- from config.toml would blow up inside the timer callback where nothing logs
	-- The declaration is in milliseconds (-1 = never); the engine keeps seconds.
	local declared_ms = type(seconds) == "number" and seconds ~= -1 and math.floor(seconds * 1000 + 0.5) or seconds
	if type(seconds) == "number" and seconds ~= seconds then declared_ms = seconds end
	local ValueCheck = require("settings.engine.value_check")
	local checked = ValueCheck.check_value(ValueCheck.declaration(require("settings.engine.keys").KEY.LLM_TRIGGER_DEBOUNCE_MS), declared_ms)
	if not checked.ok then
		-- Fails fast instead of coercing: the value keeps what was in force.
		Logger.error(LOG, "Debounce '%s' refused (%s).", tostring(seconds), checked.reason)
		return false
	end
	if _inactivity_timer and stop_inactivity_timer() ~= true then
		Logger.error(LOG, "Debounce update rejected because the active timer could not be stopped.")
		return false
	end
	inactivity_debounce_sec = seconds
	Logger.debug(LOG, "Inactivity timer delay updated: %.3fs.", inactivity_debounce_sec)
	return true
end

--- Updates the minimum time between two automatic requests. It applies to the
--- next dispatch; no timer is armed with it, so there is nothing to settle.
--- @param seconds number|string A finite non-negative number of seconds (0 = no floor).
--- @return boolean accepted False, with the previous value kept, for anything else.
function M.set_llm_min_request_interval(seconds)
	local value = tonumber(seconds)
	if value == nil or value ~= value or value < 0 or value == math.huge then
		Logger.error(LOG, "Request interval refused: %s is not a finite non-negative number of seconds.", tostring(seconds))
		return false
	end
	request_floor_sec = value
	Logger.debug(LOG, "Request interval updated: %.3fs.", request_floor_sec)
	return true
end






--- ==================================
--- ==================================
--- ======= 4/ Private Helpers =======
--- ==================================
--- ==================================

--- Guards functions that require _state. Logs an error and returns false if it is nil.
--- @param func_name string Name of the calling function (for the error log).
--- @return boolean True if _state is ready, false if it is nil.
local function require_state(func_name)
	return InitGuard.ready(Logger, LOG, _state, func_name, "M.init()", "shared state not initialized")
end

--- Normalizes a modifier input (string or table) to a plain array of strings.
--- @param mod_input string|table The raw modifier value from the configuration.
--- @return table A flat array of modifier name strings.
local function normalize_mods(mod_input)
	if type(mod_input) == "string" then return { mod_input } end
	return mod_input or {}
end

--- Builds the short backend label shown in the info bar.
--- Falls back to a generic emoji name if no custom label is configured.
--- @return string The display label, or an empty string.
local function resolve_backend_label()
	if llm_backend_label and llm_backend_label ~= "" then return llm_backend_label end
	local backend = core_llm.get_backend()
	if backend == "mlx"    then return "MLX 🚀" end
	if backend == "ollama" then return "Ollama 🦙" end
	return ""
end

--- Formats the validation modifier shortcut for tooltip display.
--- Returns "none" to suppress the hint, or a zero-width space to hide it invisibly.
--- @param mods table The normalized validation modifier array.
--- @return string Formatted shortcut string (e.g. "alt", "cmd+shift", or invisible).
local function format_validation_shortcut(mods)
	if #mods == 1 and mods[1] == "none" then return "none" end
	-- Zero-width space: renders as invisible but keeps the slot present in the layout
	if #mods == 0 then return "\226\128\139" end
	return table.concat(mods, "+")
end

--- Assembles the info-bar text displayed beneath the prediction list.
--- Returns nil when model_name is absent, which hides the info bar entirely.
--- @param model_name string Display name of the active model.
--- @param elapsed_ms number|nil Round-trip latency in milliseconds, or nil.
--- @param backend string|nil Short backend label (e.g. "MLX 🚀"), or nil.
--- @param profile_name string|nil Active profile label, or nil.
--- @return string|nil The formatted info string, or nil.
local function build_info_bar_text(model_name, elapsed_ms, backend, profile_name)
	if not model_name or model_name == "" then return nil end

	-- The pieces and the short prompt name are the shared plan's; the separator is macOS's.
	local pieces = InfoBar.parts({
		model = model_name, backend = backend, profile_label = profile_name, require_model = true,
	})
	if not pieces then return nil end
	local text = table.concat(pieces, " — ")
	-- elapsed_ms intentionally discarded — tooltip_llm owns the timing zone to avoid duplication
	local _ = elapsed_ms
	return text
end

--- Syncs the user-configured dismiss delay into the tooltip engine and resets the countdown.
--- Called after the final prediction batch arrives so the timer starts with the correct duration.
--- A delay of 0 keeps the tooltip on screen indefinitely.
local function reset_llm_dismiss_timer()
	if not runtime_available() then return false end
	local delay = (_state and _state.DELAYS and _state.DELAYS.llm_prediction) or 0
	local timeout_ok, timeout_err = pcall(tooltip.set_llm_timeout, delay)
	if not timeout_ok then
		Logger.error(LOG, "LLM dismiss timeout update raised — timer not committed: %s", tostring(timeout_err))
		return false
	end
	local reset_ok, reset_result = pcall(tooltip.reset_llm_timer)
	if not reset_ok then
		Logger.error(LOG, "LLM dismiss timer reset raised — timer not committed: %s", tostring(reset_result))
		return false
	end
	if reset_result ~= true then
		Logger.error(LOG, "LLM dismiss timer reset did not commit (result: %s).", tostring(reset_result))
		return false
	end
	Logger.debug(LOG, "LLM dismiss timer reset (delay: %gs).", delay)
	return true
end

--- Asks the plan what the keystroke does to the debounce timer. A negative menu
--- debounce turns the automatic trigger off (a skip); live mode is an explicit
--- request for it, so it keeps its own debounce. A skip leaves the pending
--- timer alone, an arm has already withdrawn the plan's previous token. The
--- delay is the configured one whatever the typing speed, as on Windows and
--- Linux; it used to stretch to 1.5x above 55 WPM and shrink to 0.5x below 20,
--- so the delay the menu showed was not the one macOS waited.
--- @param delay_override number|nil Override in seconds; the configured debounce if nil.
--- @param ends_word boolean|nil True when the buffer just ended a word.
--- @return table|nil arm The arm decision, nil when nothing is to be armed.
local function plan_arm(delay_override, ends_word)
	local ok, decisions = pcall(function()
		_plan:configure({
			enabled = is_llm_enabled,
			debounce_ms = inactivity_debounce_sec * 1000,
			instant_on_word_end = instant_on_word_end,
			live_debounce_ms = _live and LIVE_CONFIG.debounce_sec * 1000 or false,
		})
		if delay_override ~= nil then
			return _plan:on_input({ cause = "override", delay_ms = delay_override * 1000 })
		end
		return _plan:on_input({ cause = "typing", ends_word = ends_word == true })
	end)
	if not ok then
		Logger.error(LOG, "Debounce plan refused the keystroke: %s", tostring(decisions))
		return nil
	end
	for _, decision in ipairs(decisions) do
		if decision.action == "arm" then return decision end
	end
	return nil
end

--- Arms the inactivity debounce timer to fire perform_check() after silence.
--- @param delay_override number|nil Override in seconds; the configured debounce if nil.
--- @param ends_word boolean|nil True when the buffer just ended a word.
local function start_inactivity_timer(delay_override, ends_word)
	if not runtime_available() then return false end
	local arm = plan_arm(delay_override, ends_word)
	if arm == nil then return false end
	if stop_inactivity_timer(true) ~= true then
		-- The native stop can let another start in: the plan then holds that newer
		-- timer's token, which must keep its authority.
		local owner = _inactivity_timer
		if not (owner and owner.authorized) then _plan:on_cancel() end
		return false
	end
	local delay = arm.delay_ms / 1000
	local generation = _inactivity_generation + 1
	_inactivity_generation = generation
	local descriptor = {
		acquiring = true,
		authorized = false,
		callback_running = false,
		delivered = false,
		generation = generation,
		handle = nil,
		settled = false,
		token = arm.token,
	}
	_inactivity_timer = descriptor
	_work_pending = true

	--- Releases this descriptor only after both native and business settlement.
	--- @return boolean released True when this exact owner left the live slot.
	local function release_descriptor()
		if descriptor.acquiring == true or descriptor.callback_running == true
			or descriptor.settled ~= true then
			return false
		end
		if descriptor.authorized == true and descriptor.delivered ~= true then
			return false
		end
		if _inactivity_timer == descriptor then _inactivity_timer = nil end
		return true
	end

	--- Reports whether callback business may still publish after a dependency boundary.
	--- @return boolean current True only for this exact callback generation.
	local function callback_is_current()
		return descriptor.callback_running == true
			and descriptor.authorized == true
			and descriptor.generation == _inactivity_generation
			and _inactivity_timer == descriptor
	end

	local handle, committed = TimerScheduler.after(delay, function()
		if descriptor.authorized ~= true or descriptor.delivered == true
			or descriptor.generation ~= _inactivity_generation then
			descriptor.authorized = false
			release_descriptor()
			return false
		end
		-- The plan agrees this is its current timer; one it withdrew sends nothing.
		if _plan:on_timer(descriptor.token)[1].action ~= "fire" then
			Logger.debug(LOG, "Inactivity timer superseded in the plan — nothing sent.")
			descriptor.authorized = false
			release_descriptor()
			return false
		end
		descriptor.delivered = true
		descriptor.callback_running = true
		local profile = _deferred_profile_name
		_deferred_profile_name = nil
		local ok, err = xpcall(function()
			return M.perform_check(false, profile, callback_is_current)
		end, debug.traceback)
		local callback_remained_current = callback_is_current()
		local rearm_delay = callback_remained_current and descriptor.rearm_delay or nil
		local rearm_profile = descriptor.rearm_profile
		descriptor.rearm_delay = nil
		descriptor.rearm_profile = nil
		descriptor.callback_running = false
		if not ok then
			Logger.error(LOG, "Inactivity debounce check raised: %s. This prediction is abandoned — "
				.. "nothing retries it, so the user simply never sees one.", tostring(err))
		end
		release_descriptor()
		if ok and callback_remained_current and rearm_delay ~= nil then
			_deferred_profile_name = rearm_profile
			if start_inactivity_timer(rearm_delay) ~= true then
				_deferred_profile_name = nil
				Logger.error(LOG, "Rate-limit deferral timer did not commit; request abandoned.")
				return false
			end
		end
		return ok and callback_remained_current
	end)
	descriptor.handle = handle
	descriptor.acquiring = false
	local observer_ok, observer_result = xpcall(function()
		return TimerScheduler.onSettled(handle, function()
			descriptor.settled = true
			release_descriptor()
		end)
	end, debug.traceback)
	if not observer_ok or observer_result ~= true then
		descriptor.authorized = false
		TimerScheduler.cancel(handle)
		Logger.error(LOG, "Inactivity timer settlement observer was not accepted: %s",
			tostring(observer_result))
		return false
	end
	if committed ~= true or generation ~= _inactivity_generation
		or _inactivity_timer ~= descriptor then
		descriptor.authorized = false
		TimerScheduler.cancel(handle)
		if handle.timer == nil and _inactivity_timer == descriptor then _inactivity_timer = nil end
		Logger.error(LOG, "Cannot commit inactivity timer start; exact cleanup is retained.")
		return false
	end
	descriptor.authorized = true
	local labels = require("ai.engine.request_plan.debounce").REASON
	-- One operation, one TRACE: its DONE is "Inactivity timer stopped.".
	local overridden = arm.why == labels.override or arm.why == labels.word_end
	Logger.trace(LOG, "Inactivity timer started (%s: %.3fs).", overridden and "override" or "debounce", delay)
	return true
end
--- Reads a timer's native running state.
--- @param timer table|userdata Timer candidate.
--- @return boolean readable True when the probe completed.
--- @return boolean|string running_or_error Running state, or a diagnostic.
timer_running = function(timer)
	local timer_type = type(timer)
	if timer_type ~= "table" and timer_type ~= "userdata" then
		return false, "invalid timer"
	end
	local probe = timer.running
	if type(probe) == "function" then
		local ok, running_or_err = pcall(probe, timer)
		if not ok then return false, tostring(running_or_err) end
		return true, running_or_err == true
	end
	if type(probe) == "boolean" then return true, probe end
	return false, "running-state probe unavailable"
end


--- Cancels the exact inactivity timer without firing the LLM check.
--- A failed native stop remains retryable through the same descriptor.
--- @return boolean stopped True only when no native capability remains.
stop_inactivity_timer = function(plan_superseded)
	-- A start has already replaced the plan's pending token; every other stop
	-- withdraws it once the native timer is gone.
	local function withdrawn()
		if plan_superseded ~= true then _plan:on_cancel() end
		return true
	end
	local descriptor = _inactivity_timer
	if not descriptor then return withdrawn() end
	descriptor.authorized = false
	_inactivity_generation = _inactivity_generation + 1
	if descriptor.callback_running == true then
		Logger.error(LOG, "Inactivity timer callback is still running.")
		return false
	end
	if descriptor.acquiring == true then
		Logger.error(LOG, "Inactivity timer acquisition is still unresolved.")
		return false
	end
	local handle = descriptor.handle
	if type(handle) ~= "table" or handle.timer == nil then
		if _inactivity_timer == descriptor then _inactivity_timer = nil end
		return withdrawn()
	end
	local stop_ok, stop_result = xpcall(function()
		return TimerScheduler.cancel(handle)
	end, debug.traceback)
	if not stop_ok or stop_result ~= true then
		Logger.error(LOG, "Cannot stop inactivity timer: %s", tostring(stop_result))
		return false
	end
	if _inactivity_timer ~= nil and _inactivity_timer ~= descriptor then
		Logger.error(LOG,
			"Inactivity timer cleanup was superseded during native settlement.")
		return false
	end
	if _inactivity_timer == descriptor then _inactivity_timer = nil end
	Logger.done(LOG, "Inactivity timer stopped.")
	return withdrawn()
end


--- Verifies ownership of a newly created one-shot timer.
--- @param timer table|userdata Timer candidate.
--- @param label string Diagnostic label.
--- @return boolean committed True only when the timer is running.
local function verify_started_timer(timer, label)
	local timer_type = type(timer)
	if timer_type ~= "table" and timer_type ~= "userdata" then
		Logger.error(LOG, "%s timer creation returned %s.", tostring(label), timer_type)
		return false
	end
	local status_ok, running_or_err = timer_running(timer)
	if not status_ok then
		Logger.error(LOG, "Cannot verify started %s timer: %s", tostring(label), tostring(running_or_err))
		return false
	end
	if not running_or_err then
		Logger.error(LOG, "%s timer was created stopped.", tostring(label))
		return false
	end
	return true
end


--- Stops one owned timer and preserves its handle until native state commits.
--- @param timer table|userdata|nil Timer handle.
--- @param label string Diagnostic label.
--- @return boolean stopped True only when no live callback remains.
local function stop_timer_handle(timer, label)
	if timer == nil then return true end
	local timer_type = type(timer)
	if (timer_type ~= "table" and timer_type ~= "userdata") or type(timer.stop) ~= "function" then
		Logger.error(LOG, "Cannot stop %s timer: stop() is unavailable.", tostring(label))
		return false
	end
	local stop_ok, stop_err = xpcall(function() timer:stop() end, debug.traceback)
	if not stop_ok then
		Logger.error(LOG, "Cannot stop %s timer: %s", tostring(label), tostring(stop_err))
		return false
	end
	local status_ok, running_or_err = timer_running(timer)
	if not status_ok then
		Logger.error(LOG, "Cannot verify stopped %s timer: %s", tostring(label), tostring(running_or_err))
		return false
	end
	if running_or_err then
		Logger.error(LOG, "%s timer remained running after stop().", tostring(label))
		return false
	end
	return true
end


--- Returns one chain-timer descriptor slot.
--- @param kind string "fallback" or "dispatch".
--- @return table|nil descriptor
local function get_chain_timer(kind)
	if kind == "fallback" then return _chain_trigger_timer end
	return _chain_dispatch_timer
end


--- Publishes one chain-timer descriptor slot.
--- @param kind string "fallback" or "dispatch".
--- @param descriptor table|nil
local function set_chain_timer(kind, descriptor)
	if kind == "fallback" then
		_chain_trigger_timer = descriptor
	else
		_chain_dispatch_timer = descriptor
	end
end


--- Fences and settles one exact TimerScheduler-owned chain capability.
--- @param kind string "fallback" or "dispatch".
--- @param label string Diagnostic label.
--- @return boolean settled
local function settle_chain_timer(kind, label)
	local descriptor = get_chain_timer(kind)
	if descriptor == nil then return true end
	descriptor.authorized = false
	if descriptor.callback_running == true then
		Logger.error(LOG, "%s timer callback is still running.", tostring(label))
		return false
	end
	if descriptor.acquiring == true then
		Logger.error(LOG, "%s timer acquisition is still unresolved.", tostring(label))
		return false
	end
	local handle = descriptor.handle
	if type(handle) ~= "table" or handle.timer == nil then
		if get_chain_timer(kind) == descriptor then set_chain_timer(kind, nil) end
		return true
	end
	local cancel_ok, cancel_result = xpcall(function()
		return TimerScheduler.cancel(handle)
	end, debug.traceback)
	if not cancel_ok or cancel_result ~= true then
		Logger.error(LOG, "%s timer remains owned: %s", tostring(label), tostring(cancel_result))
		return false
	end
	if get_chain_timer(kind) ~= nil and get_chain_timer(kind) ~= descriptor then
		Logger.error(LOG,
			"%s timer cleanup was superseded during native settlement.", tostring(label))
		return false
	end
	if get_chain_timer(kind) == descriptor then set_chain_timer(kind, nil) end
	return true
end


--- Acquires one exact one-shot chain timer behind a publish-before-start marker.
--- TimerScheduler buffers synchronous delivery and retains mutate-then-refuse debt.
--- @param kind string "fallback" or "dispatch".
--- @param delay number Delay in seconds.
--- @param generation number Chain generation authorized to receive delivery.
--- @param callback function Business callback.
--- @return table descriptor
--- @return boolean committed
local function acquire_chain_timer(kind, delay, generation, callback)
	local descriptor = {
		acquiring = true,
		authorized = false,
		callback_running = false,
		delivered = false,
		delivery_attempted = false,
		generation = generation,
		handle = nil,
		settled = false,
	}
	set_chain_timer(kind, descriptor)

	--- Releases this chain owner only after native settlement and callback return.
	--- @return boolean released True when the exact descriptor left its slot.
	local function release_descriptor()
		if descriptor.acquiring == true or descriptor.callback_running == true
			or descriptor.settled ~= true then
			return false
		end
		if descriptor.authorized == true and descriptor.delivered ~= true then
			return false
		end
		if get_chain_timer(kind) == descriptor then set_chain_timer(kind, nil) end
		return true
	end

	--- Reports whether business still belongs to this exact chain generation.
	--- @return boolean current True only while this callback retains authority.
	local function callback_is_current()
		return descriptor.callback_running == true
			and descriptor.authorized == true
			and descriptor.generation == _chain_generation
			and get_chain_timer(kind) == descriptor
	end

	local handle, committed = TimerScheduler.after(delay, function()
		descriptor.delivery_attempted = true
		if descriptor.authorized ~= true or descriptor.delivered == true
			or descriptor.generation ~= _chain_generation then
			descriptor.authorized = false
			release_descriptor()
			return false
		end
		descriptor.delivered = true
		descriptor.callback_running = true
		local callback_ok, callback_result = xpcall(function()
			return callback(callback_is_current)
		end, debug.traceback)
		local callback_remained_current = callback_is_current()
		descriptor.callback_running = false
		if not callback_ok then
			Logger.error(LOG, "%s timer business callback raised: %s.",
				tostring(kind), tostring(callback_result))
		end
		release_descriptor()
		return callback_ok and callback_remained_current
	end)
	descriptor.handle = handle
	descriptor.acquiring = false

	local observer_ok, observer_result = xpcall(function()
		return TimerScheduler.onSettled(handle, function()
			descriptor.settled = true
			release_descriptor()
		end)
	end, debug.traceback)
	if not observer_ok or observer_result ~= true then
		descriptor.authorized = false
		TimerScheduler.cancel(handle)
		Logger.error(LOG, "%s timer settlement observer was not accepted: %s",
			tostring(kind), tostring(observer_result))
		return descriptor, false
	end

	if committed ~= true or descriptor.generation ~= _chain_generation
		or get_chain_timer(kind) ~= descriptor then
		descriptor.authorized = false
		TimerScheduler.cancel(handle)
		if handle.timer == nil and get_chain_timer(kind) == descriptor then
			set_chain_timer(kind, nil)
		end
		return descriptor, false
	end
	descriptor.authorized = true
	return descriptor, true
end




-- ============================================
-- ============================================
-- ======= 5/ LLM Prediction Pipeline =========
-- ============================================
-- ============================================


--- Turns continuation request parameters into rewrite parameters, in place.
--- The tail becomes the current sentence, an exact suffix of the context sent,
--- so the parser can erase exactly what it replaces. A sentence longer than the
--- capped context extends the context to hold all of it.
--- @param params table PromptBuilder.build result (context_buffer, tail, max_tokens).
--- @param buffer string The full tracked buffer the context was cut from.
--- @return string|nil skip_reason Why nothing can be rewritten, or nil when params are ready.
function M._apply_rewrite_params(params, buffer)
	local context = params.context_buffer
	local sentence = Rewrite.sentence_span(buffer)
	if #sentence > #context then context = sentence end
	local span = Rewrite.sentence_span(context)
	if span == "" then return "no sentence to rewrite" end
	params.context_buffer = context
	params.tail = span
	params.max_tokens = Rewrite.max_tokens(span)
	return nil
end

--- Runs the full LLM prediction pipeline against the current buffer state.
---
--- Execution flow:
---   1. Validates preconditions: initialized, LLM enabled, not in an excluded app.
---   2. Syncs the dismiss delay into the tooltip engine BEFORE showing predictions,
---      so the auto-dismiss timer is created with the correct duration immediately.
---   3. Shows a loading indicator for immediate visual feedback.
---   4. Fires the async LLM request with streaming enabled.
---   5. Progressively renders predictions as they arrive, deduplicating on the fly.
---   6. Starts the auto-dismiss countdown once the final batch is confirmed.
---
--- @param force_trigger boolean If true, bypasses the freshness and word-count guards.
--- @param profile_name string|nil Optional profile label override shown in the info bar.
--- @param continuation_guard function|nil Internal exact-owner predicate for timer delivery.
--- @param request table|nil One-request overrides from a prompt action:
---        { profile = table, num_predictions = number|nil }. The global active
---        profile and prediction count stay untouched. Requires force_trigger.
function M.perform_check(force_trigger, profile_name, continuation_guard, request)
	if not runtime_available() then return end
	if not require_state("perform_check") then return end
	-- The rate-limit deferral re-arms the shared timer with the label only, so an
	-- unforced override would lose its profile there.
	if request ~= nil and (force_trigger ~= true or type(request) ~= "table"
		or type(request.profile) ~= "table") then
		Logger.error(LOG, "perform_check: a request override must be a forced { profile } table.")
		return
	end
	local request_profile = request and request.profile or nil
	local request_count   = request and request.num_predictions or num_predictions
	local request_min_words = min_words
	-- Live mode redirects the automatic typing trigger only: a forced request is
	-- an explicit action (or the chain it owns) and keeps its own profile
	local live = (request == nil and force_trigger ~= true) and _live or nil
	-- Inline mode asks for one variant: typing several would be chaos. Live
	-- mode keeps its offer (it rewrites what is typed).
	local inline = inline_autotype == true and live == nil
	if inline then request_count = 1 end
	local entry_request_counter = llm_request_counter
	local entry_fetch_counter = fetch_request_counter

	--- Revalidates an optional timer owner after crossing a dependency boundary.
	--- @return boolean current True while the initiating owner remains authorized.
	local function owner_is_current()
		if type(continuation_guard) ~= "function" then return true end
		local ok, current = xpcall(continuation_guard, debug.traceback)
		if not ok then
			Logger.error(LOG, "Prediction continuation guard raised: %s.", tostring(current))
			return false
		end
		return current == true
	end

	--- Re-arms the shared debounce timer so this unforced check runs again later.
	--- A running one-shot owner publishes its successor itself once its callback
	--- returns; any other caller replaces the timer now.
	--- @param delay number Seconds to wait.
	--- @param label string What deferred the check, for the log.
	local function defer_check(delay, label)
		local callback_owner = _inactivity_timer
		if callback_owner and callback_owner.callback_running == true
			and owner_is_current() then
			callback_owner.rearm_delay = delay
			callback_owner.rearm_profile = profile_name
			return
		end
		_deferred_profile_name = profile_name
		if stop_inactivity_timer() ~= true or start_inactivity_timer(delay) ~= true then
			_deferred_profile_name = nil
			Logger.error(LOG, "%s timer did not commit; request abandoned.", label)
		end
	end

	--- Detects reset or supersession before this check publishes its request ID.
	--- @return boolean current True while no re-entrant boundary invalidated the check.
	local function predispatch_is_current()
		return owner_is_current()
			and llm_request_counter == entry_request_counter
			and fetch_request_counter == entry_fetch_counter
	end

	-- Defence-in-depth: a debounce/chain timer armed in the moment before the
	-- user paused must not fire an HTTP request or paint a prediction. pause_all
	-- already calls reset_predictions() to stop these timers, but this closes the
	-- race window. Read script_control via package.loaded to avoid a circular
	-- require. Mirrors the AHK LLM_Engine_FirePrediction A_IsSuspended guard.
	local sc = package.loaded["shortcuts.engine.script_control"]
	if sc and type(sc.is_paused) == "function" and sc.is_paused() then
		Logger.debug(LOG, "Paused — LLM request skipped.")
		return
	end

	force_trigger = force_trigger == true

	if not is_llm_enabled then
		Logger.debug(LOG, "LLM disabled — request skipped.")
		return
	end
	-- Preview-off is an intentional no-surface state, not a failed render. Do not
	-- spend prompt/backend work on a result that cannot be published or accepted.
	if not is_ai_preview_enabled then
		Logger.debug(LOG, "AI preview disabled — request skipped.")
		return
	end
	if not live and not force_trigger and request == nil and not M.shows_with_hotstring_rows() then
		-- Hotstrings win: a suggestion would hide a preview that can still expand.
		-- The chain after the hotstring asks again once it closes; without it the
		-- request is dropped, as on Windows and Linux.
		local rows_ok, rows_visible = pcall(function()
			return type(tooltip.has_visible_hotstring_rows) == "function" and tooltip.has_visible_hotstring_rows()
		end)
		if not rows_ok then
			Logger.error(LOG, "Hotstring tooltip probe raised — request skipped: %s", tostring(rows_visible))
			return
		end
		if rows_visible == true then
			local bridge = package.loaded["ai.engine.bridge"]
			local chained = false
			if type(bridge) == "table" and type(bridge.get_llm_runtime_setting) == "function" then
				local found, value = bridge.get_llm_runtime_setting(ConfigKeys.COMMAND.LLM_AFTER_HOTSTRING)
				chained = found == true and value == true
			end
			if chained then
				Logger.debug(LOG, "Hotstring tooltip shown — the request waits for it.")
				defer_check(inactivity_debounce_sec, "Hotstring wait")
			else
				Logger.debug(LOG, "Hotstring tooltip shown — request skipped.")
			end
			return
		end
	end
	if live then
		-- Hotstrings win: a live tooltip never covers a hotstring preview. Wait
		-- for it to go, then redraw the sentence as it is by then.
		local hs_ok, hotstring_visible = pcall(function()
			return type(tooltip.is_hotstring_visible) == "function" and tooltip.is_hotstring_visible()
		end)
		if not hs_ok then
			Logger.error(LOG, "Hotstring tooltip probe raised — live request skipped: %s", tostring(hotstring_visible))
			return
		end
		if hotstring_visible == true then
			Logger.debug(LOG, "Hotstring tooltip shown — live request waits for it.")
			defer_check(LIVE_CONFIG.debounce_sec, "Live hotstring wait")
			return
		end
		-- Looked up again at every request: the prompt may have been edited or deleted
		local lookup_ok, live_profile = xpcall(function()
			if live.translation_target ~= nil then
				local translation = require("ai.engine.prediction.selection_translation")
				return require("ai.engine.prediction.translate").prediction_profile(live.translation_target,
					translation.config(), translation.locale_names(), i18n.get_locale())
			end
			return core_llm.find_profile(live.profile_id)
		end, debug.traceback)
		if not lookup_ok then
			Logger.error(LOG, "Live prompt lookup raised — request aborted: %s", tostring(live_profile))
			return
		end
		if not predispatch_is_current() then return end
		local decision = LivePlan.decide(
			{ debounce_ms = LIVE_CONFIG.debounce_sec * 1000, min_words = LIVE_CONFIG.min_words },
			live, num_predictions, type(live_profile) == "table" and live_profile or nil)
		if decision.action == "stop" then
			-- The shared rule: live typing never falls back to the menu's prompt, so the
			-- keystroke asks for nothing (it used to run once with the menu's prompt).
			Logger.warn(LOG, "Live prompt '%s' no longer exists — live mode turned off.", live.profile_id)
			M.stop_live_prompt(decision.cause, true)
			return
		end
		request_profile   = decision.profile
		request_count     = decision.num_predictions
		request_min_words = decision.min_words
	end
	-- The profile the user mapped to the focused application wins over the menu's; a live
	-- prompt or a request that names its own keeps its own.
	if request_profile == nil and next(app_profile_overrides) ~= nil then
		local mapped = AppProfileOverrides.resolve(app_profile_overrides, AppFilter.focused_app_id(), nil)
		if mapped ~= nil then
			local mapped_ok, mapped_profile = xpcall(core_llm.find_profile, debug.traceback, mapped)
			if not mapped_ok then
				Logger.error(LOG, "Application profile lookup raised — request aborted: %s", tostring(mapped_profile))
				return
			end
			if type(mapped_profile) == "table" then
				request_profile = mapped_profile
			else
				if not missing_override_profiles[mapped] then
					-- Once per profile and process: every request asks.
					missing_override_profiles[mapped] = true
					Logger.warn(LOG, "A profile mapped to an application no longer exists; the menu's profile applies there.")
				end
			end
		end
	end
	local model_ok, model_to_use = xpcall(function()
		return core_llm.get_current_model()
	end, debug.traceback)
	if not model_ok then
		Logger.error(LOG, "Current model lookup raised — request aborted: %s", tostring(model_to_use))
		return
	end
	if not predispatch_is_current() then return end
	if type(model_to_use) ~= "string" or model_to_use == "" then
		Logger.debug(LOG, "No active model — request skipped.")
		return
	end
	-- Backend readiness gate: until the warmup has confirmed the model is loaded
	-- and serving inference, dispatching a request would show the loading tooltip
	-- against a server that simply cannot answer in time. Skip silently so the
	-- user sees no spinner while the backend warms up.
	if type(core_llm.is_backend_ready) == "function" and not core_llm.is_backend_ready() then
		Logger.debug(LOG, "Backend not ready yet — request skipped (model warming up).")
		return
	end
	if not predispatch_is_current() then return end
	if AppFilter.is_blocked(_state, excluded_apps, url_bar_filter_enabled, secure_field_filter_enabled) then
		Logger.debug(LOG, "App excluded — LLM request skipped.")
		return
	end
	if not predispatch_is_current() then return end

	-- Sync dismiss delay before the first show call so the timer is created with the correct duration
	local dismiss_delay = (_state.DELAYS and _state.DELAYS.llm_prediction) or 0
	local timeout_ok, timeout_err = pcall(tooltip.set_llm_timeout, dismiss_delay)
	if not timeout_ok then
		Logger.error(LOG, "LLM dismiss timeout update raised — request aborted: %s", tostring(timeout_err))
		M.reset()
		return
	end
	if not predispatch_is_current() then return end

	local buffer = _state.llm_buffer
	if type(buffer) ~= "string" then buffer = _state.buffer end
	if type(buffer) ~= "string" then buffer = "" end

	-- Delegate prompt parameter building to PromptBuilder.
	-- Guarded: perform_check is the body of the module-level debounce timer, and
	-- hs.timer callbacks are pcall'd by Hammerspoon — a throw here would be routed
	-- to the Hammerspoon Console and never reach infra/logger. The failure mode is
	-- invisible and permanent: the health dot stays green, the backend stays
	-- ready, and no prediction ever appears again for the session. Surfacing the
	-- error through Logger.error makes it diagnosable from the unified log.
	local build_ok, params, skip_reason, signature = pcall(PromptBuilder.build, buffer, {
		temperature             = temperature,
		max_words               = max_words,
		min_words               = request_min_words,
		num_predictions         = request_count,
		auto_raise_temperature  = auto_raise_temperature,
		context_window_chars    = context_window_chars,
	}, last_buffer_signature, force_trigger)

	if not build_ok then
		-- On failure pcall returns (false, err); the error lands in `params`
		Logger.error(LOG, "PromptBuilder.build raised — request aborted: %s", tostring(params))
		return
	end
	if not predispatch_is_current() then return end

	if not params then
		Logger.debug(LOG, "%s — LLM request skipped.", skip_reason or "unknown reason")
		return
	end

	-- A rewrite profile replaces the current sentence instead of continuing it,
	-- whatever triggered the request, so its tail and budget are the sentence's
	local profile_ok, request_profile_now = xpcall(function()
		return request_profile or core_llm.get_active_profile()
	end, debug.traceback)
	if not profile_ok then
		Logger.error(LOG, "Active profile lookup raised — request aborted: %s", tostring(request_profile_now))
		return
	end
	if not predispatch_is_current() then return end
	if Rewrite.is_rewrite_profile(request_profile_now) then
		-- A rewrite erases what the user typed: it is never applied without the
		-- user's own accept, whatever inline mode says.
		inline = false
		local rewrite_ok, rewrite_skip = pcall(M._apply_rewrite_params, params, buffer)
		if not rewrite_ok then
			Logger.error(LOG, "Rewrite request parameters raised — request aborted: %s", tostring(rewrite_skip))
			return
		end
		if rewrite_skip then
			Logger.debug(LOG, "%s — rewrite request skipped.", rewrite_skip)
			return
		end
	end

	-- Request floor — re-arm the debounce timer for the remaining gap instead
	-- of firing immediately. The plan lets force_trigger (the manual hotkey
	-- path) through: it is an explicit user request, not a per-keystroke burst.
	local floor_verdict = _plan:on_dispatch({ explicit = force_trigger },
		hs.timer.secondsSinceEpoch() * 1000)[1]
	if not predispatch_is_current() then return end
	if floor_verdict.action == "defer" then
		local remaining = floor_verdict.delay_ms / 1000
		Logger.debug(LOG, "Request floor (%dms) — deferring %dms.",
			math.floor(request_floor_sec * 1000), math.floor(remaining * 1000))
		-- Reuse the single canonical timer instead of creating an orphan;
		-- store profile_name so the callback can forward it when it fires
		defer_check(remaining, "Rate-limit deferral")
		return
	end

	-- Pre-build the info bar for streaming frames; on_success replaces it with the latency-aware version
	-- The info bar names the profile that actually runs: an override's label wins
	if profile_name == nil and request_profile then profile_name = request_profile.label end
	local display_profile_now  = profile_name or (request_profile_now and request_profile_now.label)
	local streaming_info_bar   = show_info_bar
		and build_info_bar_text(llm_display_name or core_llm.get_current_model(), nil, resolve_backend_label(), display_profile_now)
		or nil
	if not predispatch_is_current() then return end

	local num_preds       = params.num_preds

	llm_request_counter   = llm_request_counter + 1
	fetch_request_counter = fetch_request_counter + 1
	local my_fetch_id     = fetch_request_counter
	_activity = { kind = (force_trigger or live) and "explicit" or "automatic", fetch = my_fetch_id }
	_work_pending = true
	local superseded_log_id = retire_request_log(_request_log_id)
	-- A mashed hotkey: the previous press's request is cancelled, not left running.
	if force_trigger then explicit_supersedes("Prediction", superseded_log_id ~= nil) end

	-- The initiating timer owns this check only while its callback runs: its
	-- guard reads false as soon as the callback returns, so an answer arriving
	-- later was discarded and no typing prediction ever showed. Once the backend
	-- call is committed, the request id alone says whether the answer is current.
	local dispatch_committed = false

	--- Reports whether this exact request still owns the pipeline.
	--- @return boolean current True while no reset or newer dispatch superseded it.
	local function is_current_fetch()
		return (dispatch_committed or owner_is_current())
			and runtime_available()
			and fetch_request_counter == my_fetch_id
	end
	log_request_cancellation(superseded_log_id, "supersede")
	if not is_current_fetch() then return end

	-- A change of the settings it was sent with retires the request, as on
	-- Windows and Linux (maintainer decision AID-3, llm.request_settings): every
	-- backend and streaming callback reads the request id through here.
	local request_settings = core_llm.request_settings()
	--- The current request id, after retiring this request when its settings changed.
	--- @return number id
	local function current_fetch_id()
		if fetch_request_counter == my_fetch_id then
			local changed = RequestSettings.change(request_settings, core_llm.request_settings())
			if changed then
				retire_request_log(my_fetch_id)
				Logger.info(LOG, "LLM request retired: its %s changed while it was in flight (request=%d).",
					changed, my_fetch_id)
				local reset_ok, reset_result = xpcall(M.reset, debug.traceback)
				if not reset_ok or reset_result ~= true then
					Logger.error(LOG, "LLM request retirement did not reset the pipeline: %s.", tostring(reset_result))
				end
			end
		end
		return fetch_request_counter
	end

	--- Fails closed only while this request still owns the surface.
	--- @param stage string UI stage that failed to commit.
	--- @param detail any Returned value or raised error.
	--- @return boolean reset True when this request performed the reset.
	local function close_current_request(stage, detail)
		if not is_current_fetch() then return false end
		retire_request_log(my_fetch_id)
		Logger.error(LOG, "LLM request stage '%s' did not commit — request abandoned (request=%d, result: %s).",
			tostring(stage), my_fetch_id, tostring(detail))
		if not is_current_fetch() then return false end
		local reset_ok, reset_result = xpcall(M.reset, debug.traceback)
		if not reset_ok or reset_result ~= true then
			Logger.error(LOG, "LLM request cleanup did not commit after '%s' (result: %s).",
				tostring(stage), tostring(reset_result))
			return false
		end
		return true
	end

	-- An empty surface needs an explicit loading commit before any backend work.
	-- Existing predictions were themselves committed by StreamingHandler, so they
	-- may remain visible while the replacement request is dispatched.
	if not predictions_visible then
		-- Keep argument construction inside the protected boundary: tint() and the
		-- locale lookup are native/dependency calls too, and a throw before pcall's
		-- function argument otherwise bypasses the file logger and leaves no surface.
		local loading_ok, loading_result = xpcall(function()
			return tooltip.show_loading(
				i18n.get("llm.generating"),
				is_ai_preview_enabled,
				tooltip.tint("ai_loading")
			)
		end, debug.traceback)
		if not loading_ok or loading_result ~= true then
			close_current_request("loading render", loading_result)
			return
		end
		if not is_current_fetch() then return end
	end

	local chain_ok, chain_result = xpcall(function()
		return tooltip.set_chain_start(hs.timer.secondsSinceEpoch())
	end, debug.traceback)
	if not chain_ok or chain_result ~= true then
		close_current_request("chain timing", chain_result)
		return
	end
	if not is_current_fetch() then return end

	-- Only after the current surface is proven usable may prior rows become
	-- placeholders and the backend lifecycle become externally observable.
	if predictions_visible then
		for _, p in ipairs(pending_predictions) do p._is_stream_placeholder = true end
	end

	-- Shared noise gate — must be consistent between partial and final paths
	local function is_noise_pred(to_type, pred)
		-- A rewrite legitimately starts with a capital and may hold a colon: it
		-- replaces the sentence instead of continuing the buffer
		if type(pred) == "table" and pred.rewrite == true then
			return (tonumber(pred.deletes) or 0) == 0 and (to_type == nil or to_type == "")
		end
		if not to_type or to_type:gsub("[%s%.…]", "") == "" then return true end
		local text_lower = to_type:lower()
		-- Anchor to the end of the buffer ((%S)%s*$) instead of a greedy .*
		-- scan from position 1, which is O(N) on a large context buffer.
		local prev_char  = buffer:match("(%S)%s*$")
		local first_ch   = to_type:match("^%s*(.)") or ""
		local ends_sent  = (prev_char == nil) or (prev_char:match("[%.%!%?…:;\n]") ~= nil)
		-- Cache buffer:lower() once — repeated calls on a 10 k-word context are
		-- each O(N) allocations on this hot streaming path.
		local buffer_low = buffer:lower()
		return (text_lower:match("^%s*suite%s+finale") ~= nil)
			or (text_lower:match("^%s*</") ~= nil)
			or (text_lower:match("^%s*vous avez besoin de plus") ~= nil)
			or (text_lower:match("^%s*vous etes les plus") ~= nil)
			or (text_lower:match("^%s*vous%s") ~= nil and buffer_low:match("vous") == nil)
			or (first_ch:match("[A-Z]") ~= nil and not ends_sent)
			or (to_type:find(":", 1, true) ~= nil)
	end

	-- Mutable references for shared access between the engine and streaming callbacks
	local pending_ref = { value = pending_predictions }
	local visible_ref = { value = predictions_visible }

	-- Keep local state in sync when the refs are updated by callbacks
	local function sync_refs()
		pending_predictions = pending_ref.value
		predictions_visible = visible_ref.value
	end

	-- Callback construction happens after the loading surface is live. Keep both
	-- the context builders and the factory inside the same boundary: a throw here
	-- otherwise strands a spinner with no backend callback able to dismiss it.
	local callbacks_ok, on_partial_cb, on_success_cb, on_fail_cb = xpcall(function()
		return StreamingHandler.build_callbacks({
			buffer                  = buffer,
			tail                    = params.tail,
			my_fetch_id             = my_fetch_id,
			get_fetch_id            = current_fetch_id,
			is_streaming_enabled    = is_streaming_enabled,
			is_streaming_multi_enabled = is_streaming_multi_enabled,
			num_predictions         = num_preds,
			show_info_bar           = show_info_bar,
			streaming_info_bar      = streaming_info_bar,
			prediction_indent       = prediction_indent,
			validation_mods         = normalize_mods(validation_mods),
			navigation_mods         = normalize_mods(navigation_mods),
			model_to_use            = model_to_use,
			llm_display_name        = llm_display_name,
			profile_name            = profile_name,
			build_info_bar_text     = build_info_bar_text,
			resolve_backend_label   = resolve_backend_label,
			is_noise_pred           = is_noise_pred,
			reset_llm_dismiss_timer = reset_llm_dismiss_timer,
			is_ai_preview_enabled   = is_ai_preview_enabled,
			pending_predictions_ref = pending_ref,
			predictions_visible_ref = visible_ref,
			runtime_available       = runtime_available,
			on_ui_unavailable       = close_current_request,
			on_request_terminal     = function() retire_request_log(my_fetch_id) end,
			on_final_predictions    = inline and function(preds) M._inline_accept(preds, my_fetch_id) end or nil,
		})
	end, debug.traceback)
	if not callbacks_ok or type(on_success_cb) ~= "function" or type(on_fail_cb) ~= "function" then
		close_current_request("callback construction", callbacks_ok and "invalid callback set" or on_partial_cb)
		return
	end
	if not is_current_fetch() then return end

	-- Wrap callbacks to keep local state in sync after each call.
	--
	-- STALENESS-AWARE, and it must stay that way. The StreamingHandler callbacks
	-- already discard a superseded response on their own fetch-id guard, but the
	-- refs still hold the PREVIOUS response's populated values — so a bare
	-- sync_refs() copied them back into module state and resurrected a
	-- prediction that reset() had just cleared. Nothing changed on screen at
	-- that moment; the damage surfaced on the next Tab or Enter, which gates
	-- only on engine.is_visible() and therefore typed a completion the user
	-- never saw. Any other keystroke healed it, so it read as a one-off ghost
	-- insertion rather than a bug.
	--
	-- The handler-level guard cannot cover this: the clobber happens one level
	-- above it, in these two-line wrappers.
	local function run_async_callback(stage, callback, ...)
		if not is_current_fetch() then return end
		local args = table.pack(...)
		local callback_ok, callback_err = xpcall(function()
			return callback(table.unpack(args, 1, args.n))
		end, debug.traceback)
		if not callback_ok then
			close_current_request(stage, callback_err)
			return
		end
		if is_current_fetch() then sync_refs() end
	end

	local function on_success(raw_predictions, elapsed_ms, is_final, is_batch_progressive)
		run_async_callback("success callback", on_success_cb,
			raw_predictions, elapsed_ms, is_final, is_batch_progressive)
	end
	local function on_fail()
		run_async_callback("failure callback", on_fail_cb)
	end
	local on_partial = on_partial_cb and function(partial_raw, stream_identity)
		run_async_callback("partial callback", on_partial_cb, partial_raw, stream_identity)
	end or nil

	if not is_current_fetch() then return end

	_request_log_id = my_fetch_id
	Logger.start(LOG, "LLM request — request=%d | model: '%s' | temp: %.2f | %d pred(s) | max tokens: %d.",
		my_fetch_id, tostring(model_to_use), params.req_temperature, num_preds, params.max_tokens)
	if request_profile then
		Logger.debug(LOG, "Request %d runs profile '%s' for this request only.",
			my_fetch_id, tostring(request_profile.id))
	end
	if not is_current_fetch() then return end

	local fetch_ok, fetch_err = xpcall(function()
		core_llm.fetch_llm_prediction(
			params.context_buffer, params.tail, model_to_use, params.req_temperature,
			params.max_tokens, num_preds,
			on_success,
			on_fail,
			sequential_mode, force_trigger, current_fetch_id,
			on_partial, request_profile,
			-- The candidates climb the shared ladder from the user's own
			-- temperature, never from the count-raised req_temperature.
			function(index)
				return ApiCommon.candidate_temperature(temperature, index, auto_raise_temperature == true)
			end
		)
	end, debug.traceback)
	if not fetch_ok then
		close_current_request("backend dispatch", fetch_err)
		return
	end
	if not is_current_fetch() then return end
	dispatch_committed = true

	-- Rate-limit and duplicate-suppression state describes real backend calls,
	-- never a loading paint.
	last_buffer_signature    = signature
	_plan:on_sent(hs.timer.secondsSinceEpoch() * 1000)
end

-- The reasons a manual request is refused, each with the locale key of the
-- notice that tells the user. manual_refusal checks them in this order: a
-- pause outranks everything, then the AI switch, then the backend, then the
-- typed context. Windows and Linux declare the same four
-- (tools/test/test-manual-prediction-refusals-single-source.cjs).
local MANUAL_REFUSAL_KEYS = {
	paused            = "llm.manual_prediction.paused",
	disabled          = "llm.manual_prediction.disabled",
	backend_not_ready = "llm.manual_prediction.backend_not_ready",
	empty_context     = "llm.manual_prediction.empty_context",
}

--- Decides why a manual prediction request cannot run, if it cannot.
--- @return string|nil reason A key of MANUAL_REFUSAL_KEYS, or nil when ready.
--- @return string context The context the prediction would complete.
local function manual_refusal()
	local sc = package.loaded["shortcuts.engine.script_control"]
	if sc and type(sc.is_paused) == "function" and sc.is_paused() then return "paused", "" end
	-- A hidden preview is the AI switched off as far as the user can see: the
	-- request would run and paint nothing.
	if not is_llm_enabled or not is_ai_preview_enabled then return "disabled", "" end
	local model_ok, model = xpcall(core_llm.get_current_model, debug.traceback)
	if not model_ok or type(model) ~= "string" or model == "" then
		return "backend_not_ready", ""
	end
	if type(core_llm.is_backend_ready) == "function" and not core_llm.is_backend_ready() then
		return "backend_not_ready", ""
	end
	local buffer = _state.llm_buffer
	if type(buffer) ~= "string" then buffer = _state.buffer end
	if type(buffer) ~= "string" or buffer == "" then return "empty_context", "" end
	return nil, buffer
end

-- The notice of a prompt action whose stored prompt no longer exists
local UNKNOWN_PROMPT_KEY = "llm.prompt_prediction.unknown_prompt"

--- Shows the notice explaining why a request the user made did nothing.
--- @param reason string Short reason, for the log.
--- @param key string Locale key of the notice.
local function show_refusal_notice(reason, key)
	local ok_show, shown = pcall(tooltip.show, i18n.get(key), true, true)
	if not ok_show or shown ~= true then
		Logger.warn(LOG, "Manual prediction notice '%s' was not shown: %s.", reason, tostring(shown))
	end
end

--- Refuses a request whose profile is a rewrite profile when the buffer holds
--- no sentence to rewrite (only spacing).
--- @param profile table|nil The profile the request would run.
--- @param context string The typed context.
--- @return string|nil reason "empty_context", or nil when the request may run.
local function rewrite_refusal(profile, context)
	if not Rewrite.is_rewrite_profile(profile) then return nil end
	local ok, span = pcall(Rewrite.sentence_span, context)
	if not ok then
		Logger.error(LOG, "The typed context has no readable sentence: %s.", tostring(span))
		return "empty_context"
	end
	if span == "" then return "empty_context" end
	return nil
end

--- Runs a prediction now, on the user's request: the llm_generate_prediction
--- action. perform_check's own refusals are debug lines meant for the
--- per-keystroke path; a chord pressed on purpose that did nothing would read as
--- a broken shortcut, so every refusal here is logged at INFO and shown.
--- @return boolean requested True when a request was sent to perform_check.
function M.request_manual_prediction()
	if not require_state("request_manual_prediction") then return false end
	local reason, context = manual_refusal()
	if not reason then
		local profile_ok, profile = xpcall(core_llm.get_active_profile, debug.traceback)
		if not profile_ok then
			Logger.error(LOG, "Active profile lookup raised: %s.", tostring(profile))
			return false
		end
		reason = rewrite_refusal(profile, context)
	end
	if reason then
		Logger.info(LOG, "Manual prediction refused (%s).", reason)
		show_refusal_notice(reason, MANUAL_REFUSAL_KEYS[reason])
		return false
	end
	Logger.info(LOG, "Manual prediction requested (%d context byte(s)).", #context)
	M.perform_check(true)
	return true
end

--- Runs a prediction now with a chosen prompt profile and prediction count: the
--- llm_prompt_prediction action and its per-profile presets. The global active
--- profile and the menu's count are left untouched. Refuses like
--- request_manual_prediction, and also when the stored profile no longer exists:
--- running another prompt in its place would be a silent substitution.
--- @param value string The binding's parameter: "<profile_id>" or "<profile_id>|<count>".
--- @return boolean requested True when a request was sent to perform_check.
function M.request_prompt_prediction(value)
	if not require_state("request_prompt_prediction") then return false end
	local parsed, parse_err = PromptAction.parse(value)
	if not parsed then
		Logger.warn(LOG, "Prompt prediction refused: invalid prompt parameter '%s' (%s).",
			tostring(value), tostring(parse_err))
		show_refusal_notice("unknown_prompt", UNKNOWN_PROMPT_KEY)
		return false
	end
	local reason, context = manual_refusal()
	if reason then
		Logger.info(LOG, "Prompt prediction refused (%s).", reason)
		show_refusal_notice(reason, MANUAL_REFUSAL_KEYS[reason])
		return false
	end
	local lookup_ok, profile = xpcall(function()
		if parsed.translation_target ~= nil then
			local translation = require("ai.engine.prediction.selection_translation")
			return require("ai.engine.prediction.translate").prediction_profile(parsed.translation_target,
				translation.config(), translation.locale_names(), i18n.get_locale())
		end
		return core_llm.find_profile(parsed.profile_id)
	end, debug.traceback)
	if not lookup_ok then
		Logger.error(LOG, "Prompt profile lookup raised: %s.", tostring(profile))
		return false
	end
	if type(profile) ~= "table" then
		Logger.warn(LOG, "Prompt prediction refused: the prompt '%s' no longer exists.", parsed.profile_id)
		show_refusal_notice("unknown_prompt", UNKNOWN_PROMPT_KEY)
		return false
	end
	reason = rewrite_refusal(profile, context)
	if reason then
		Logger.info(LOG, "Prompt prediction refused (%s).", reason)
		show_refusal_notice(reason, MANUAL_REFUSAL_KEYS[reason])
		return false
	end
	local count = parsed.num_predictions or num_predictions
	Logger.info(LOG, "Prompt prediction requested with '%s' (%d prediction(s), %d context byte(s)).",
		parsed.profile_id, count, #context)
	M.perform_check(true, nil, nil, { profile = profile, num_predictions = count })
	return true
end

--- Sends one rewrite of a selected text with a tone ladder profile: the tone
--- actions (ai/engine/prediction/tone_rewrite.lua). Refuses like a manual prediction,
--- except that the typed context is irrelevant: the text is the selection. The
--- answer comes back unparsed, with no tooltip and no streaming. The profile is
--- looked up strictly: a missing built-in rung is a broken install, never
--- replaced by another prompt.
--- @param profile_id string Ladder profile to run.
--- @param source string The text to rewrite, sent as PREFIX and TAIL.
--- @param on_raw function Receives the model's answer.
--- @param on_fail function Called when no answer came back.
--- @param continuation_check function|nil Exact selection admission rechecked before dispatch.
--- @return boolean requested True when the request was sent.
function M.request_selection_rewrite(profile_id, source, on_raw, on_fail, continuation_check)
	if not require_state("request_selection_rewrite") then return false end
	if type(source) ~= "string" or source == "" or type(on_raw) ~= "function" then
		error("request_selection_rewrite: a source text and an answer callback are required")
	end
	assert(continuation_check == nil or type(continuation_check) == "function",
		"request_selection_rewrite: continuation check must be a function or nil")
	local reason = manual_refusal()
	if reason and reason ~= "empty_context" then
		Logger.info(LOG, "Tone rewrite refused (%s).", reason)
		show_refusal_notice(reason, MANUAL_REFUSAL_KEYS[reason])
		return false
	end
	if AppFilter.is_blocked(_state, excluded_apps, url_bar_filter_enabled, secure_field_filter_enabled) then
		Logger.info(LOG, "Tone rewrite refused: the AI is excluded in this application or field.")
		return false
	end
	local lookup_ok, profile = xpcall(core_llm.find_profile, debug.traceback, profile_id)
	if not lookup_ok or type(profile) ~= "table" then
		Logger.error(LOG, "Tone rewrite refused: the built-in profile '%s' is missing (%s).",
			tostring(profile_id), tostring(profile))
		return false
	end
	local model_ok, model = xpcall(core_llm.get_current_model, debug.traceback)
	if not model_ok or type(model) ~= "string" or model == "" then
		Logger.error(LOG, "Tone rewrite refused: no current model (%s).", tostring(model))
		return false
	end
	local max_tokens = Rewrite.max_tokens(source)
	Logger.info(LOG, "Tone rewrite prepared with '%s' (%d byte(s), max tokens: %d).",
		profile.id, #source, max_tokens)
	-- Native exclusion/model lookups and diagnostics may re-enter the caller.
	-- Revalidate its exact selection owner at the final off-hook dispatch edge.
	if continuation_check ~= nil then
		local current_ok, current = pcall(continuation_check)
		if not current_ok then
			Logger.error(LOG, "Tone rewrite selection guard failed: %s.", tostring(current))
			return false
		end
		if current ~= true then
			Logger.info(LOG, "Tone rewrite dropped: its selection owner was revoked before dispatch.")
			return false
		end
	end
	-- A mashed tone shortcut: the previous step's request is cancelled first.
	explicit_supersedes("Tone rewrite", _explicit.tone_in_flight ~= false)
	local inflight = {}
	_explicit.tone_in_flight = inflight
	local function settle()
		if _explicit.tone_in_flight == inflight then _explicit.tone_in_flight = false end
	end
	local function settled_raw(...) settle(); return on_raw(...) end
	local function settled_fail(...) settle(); if on_fail ~= nil then return on_fail(...) end end
	local dispatch_ok, dispatch_err = xpcall(core_llm.fetch_raw_completion, debug.traceback,
		profile, source, source, model, temperature, max_tokens, settled_raw, settled_fail, continuation_check)
	if not dispatch_ok then
		settle()
		Logger.error(LOG, "Tone rewrite dispatch raised: %s.", tostring(dispatch_err))
		return false
	end
	return true
end

--- Refuses an answer request (the screen reading of ai/engine/prediction/screen_answer.lua,
--- the translation of ai/engine/prediction/selection_translation.lua) like a manual
--- prediction, before anything is captured or read, and shows the same notices.
--- The typed context is irrelevant: the text comes from the screen or the
--- selection.
--- @param label string What is refused, for the log ("Screen reading").
--- @return boolean admitted True when the text backend can answer.
function M.admit_answer_request(label)
	if not require_state("admit_answer_request") then return false end
	local reason = manual_refusal()
	if reason and reason ~= "empty_context" then
		Logger.info(LOG, "%s refused (%s).", tostring(label), reason)
		show_refusal_notice(reason, MANUAL_REFUSAL_KEYS[reason])
		return false
	end
	return true
end

--- Tells whether the focused field or application refuses AI text: a secure
--- (password) field, a window the keymap ignores, or one of `excluded_apps`.
--- The AI agent asks it before it reads the selection or the typing.
--- @param excluded_apps table|nil Exclusion descriptors ({ name, bundleID, appPath }).
--- @return boolean blocked
function M.is_focus_blocked(excluded_apps)
	if not require_state("is_focus_blocked") then return true end
	return AppFilter.is_blocked(_state, type(excluded_apps) == "table" and excluded_apps or {}, false, true) == true
end

--- Whether the AI's excluded applications or filtered fields refuse a
--- selection action here, as the tone rewrite asks before it runs: the
--- translation asks it before it reads the selection, as Windows'
--- LLM_Translate_Trigger does (_LLM_Engine_ShouldSuppressForDisabledApps, AIX-001).
--- @return boolean excluded
function M.selection_action_excluded()
	if not require_state("selection_action_excluded") then return true end
	return AppFilter.is_blocked(_state, excluded_apps, url_bar_filter_enabled, secure_field_filter_enabled) == true
end

--- Sends one answer request to the current backend: a plain chat turn with the
--- caller's system prompt, answered unparsed, with no PREFIX/TAIL turn, no
--- tooltip and no streaming.
--- @param label string What is requested, for the log ("Screen reading answer").
--- @param system_prompt string The system prompt, placeholders filled.
--- @param user_text string The user turn.
--- @param max_tokens number Output token budget.
--- @param on_raw function Receives the model's answer.
--- @param on_fail function Called when no answer came back.
--- @param continuation_check function|nil Exact producer authority until remote HTTP dispatch.
--- @return boolean requested True when the request was sent.
function M.request_chat_answer(label, system_prompt, user_text, max_tokens, on_raw, on_fail, continuation_check)
	if not require_state("request_chat_answer") then return false end
	local request_revision = fetch_request_counter
	assert(continuation_check == nil or type(continuation_check) == "function",
		"request_chat_answer: continuation check must be a function or nil")
	local reason = manual_refusal()
	if reason and reason ~= "empty_context" then
		Logger.info(LOG, "%s refused (%s).", tostring(label), reason)
		return false
	end
	local model_ok, model = xpcall(core_llm.get_current_model, debug.traceback)
	if not model_ok or type(model) ~= "string" or model == "" then
		Logger.error(LOG, "%s refused: no current model (%s).", tostring(label), tostring(model))
		return false
	end
	-- Own the surface/reset revision through asynchronous native credential reads.
	-- Captured on entry, after the caller opened its surface and before lookups.
	local function current()
		if fetch_request_counter ~= request_revision or not runtime_available() then return false end
		local refusal = manual_refusal()
		if refusal ~= nil and refusal ~= "empty_context" then return false end
		if continuation_check ~= nil and continuation_check() ~= true then return false end
		return fetch_request_counter == request_revision
	end
	local dispatch_ok, dispatch_err = xpcall(core_llm.fetch_raw_text, debug.traceback,
		system_prompt, user_text, model, temperature, max_tokens, on_raw, on_fail, current)
	if not dispatch_ok then
		Logger.error(LOG, "%s dispatch raised: %s.", tostring(label), tostring(dispatch_err))
		return false
	end
	return true
end

--- The AI menu's « Test a prediction »: one prediction on a sample context, showing
--- the answer or why it could not run (ai/engine/prediction/test_prediction.lua). It goes straight
--- to the backend, past the prediction cache: the notice is plain text, whereas a
--- prediction tooltip is a text the user could accept into the focused document.
--- It sends its own high temperature: the same sample at the low generation
--- temperature repeats one answer, which proves nothing.
--- @return boolean sent True when the request left.
function M.test_prediction()
	if not require_state("test_prediction") then return false end
	if not M._test_prediction then
		local function live_refusal()
			-- A sample is sent, so an empty typing buffer refuses nothing.
			local reason = manual_refusal()
			if reason == "empty_context" then return nil end
			return reason
		end
		M._test_prediction = require("ai.engine.prediction.test_prediction").new({
			text = function(key) return i18n.get(key) end,
			refusal = function()
				local reason = live_refusal()
				return reason and MANUAL_REFUSAL_KEYS[reason] or nil
			end,
			may_publish = function() return runtime_available() and live_refusal() == nil end,
			send = function(sample, on_text, on_fail, current)
				core_llm.fetch_raw_completion(core_llm.get_active_profile(), sample, sample, core_llm.get_current_model(),
					require("ai.engine.api.common").test_prediction_temperature(), Rewrite.max_tokens(sample),
					on_text, on_fail, current)
			end,
			now_ms = function() return hs.timer.absoluteTime() / 1e6 end,
			show = function(text)
				local ok_show, shown = pcall(tooltip.show, text, true, true)
				if not ok_show or shown ~= true then
					Logger.warn(LOG, "A test prediction notice was not shown: %s.", tostring(shown))
				end
			end,
			info = function(fmt, ...) Logger.info(LOG, fmt, ...) end,
			warn = function(fmt, ...) Logger.warn(LOG, fmt, ...) end,
		})
	end
	return M._test_prediction.run()
end

--- Opens the prediction tooltip for answers (screen reading, translation): it
--- supersedes any prediction in flight or shown, and shows the loading row
--- until the first answer. The backend is not cancelled: the answers themselves
--- run on it.
--- @param label string What the surface shows, for the log ("Screen reading").
--- @return number|nil session The surface's id, nil when it could not be shown.
function M.open_answer_surface(label)
	if not runtime_available() or not require_state("open_answer_surface") then return nil end
	if stop_inactivity_timer() ~= true then
		Logger.error(LOG, "%s surface refused: the prediction timer did not stop.", tostring(label))
		return nil
	end
	pending_predictions = {}
	predictions_visible = false
	last_buffer_signature = nil
	llm_request_counter = llm_request_counter + 1
	local previous_activity = _activity
	fetch_request_counter = fetch_request_counter + 1
	local session = fetch_request_counter
	_activity = { kind = "explicit", fetch = session }
	local retired_log_id = retire_request_log(_request_log_id)
	log_request_cancellation(retired_log_id, "supersede")
	-- A mashed answer shortcut: the previous answers' request is cancelled.
	explicit_supersedes(label, retired_log_id ~= nil or (previous_activity ~= nil
		and previous_activity.kind == "explicit" and previous_activity.fetch == session - 1))
	local dismiss_delay = (_state.DELAYS and _state.DELAYS.llm_prediction) or 0
	local shown_ok, shown = xpcall(function()
		tooltip.set_llm_timeout(dismiss_delay)
		return tooltip.show_loading(i18n.get("llm.generating"), is_ai_preview_enabled, tooltip.tint("ai_loading"))
	end, debug.traceback)
	if not shown_ok or shown ~= true then
		Logger.error(LOG, "%s loading surface did not commit (result: %s).", tostring(label), tostring(shown))
		return nil
	end
	if fetch_request_counter ~= session then return nil end
	Logger.debug(LOG, "%s surface %d opened.", tostring(label), session)
	return session
end

--- Shows the answers received so far as the tooltip's candidates, in order,
--- with the usual navigation. Accepting one types it at the caret without
--- erasing anything (deletes 0, typed verbatim), or, when `on_accept` is given,
--- hands its text to `on_accept` instead (the translation replaces the
--- selection). `on_accept` may also be a list with one handler per answer: the
--- AI agent's candidates are labels, and each runs its own action.
--- @param session number What open_answer_surface returned.
--- @param answers table The answer texts, in answer order.
--- @param expected number How many answers are still coming in total; a loading
---        row stands for the missing ones.
--- @param on_accept function|table|nil Receives the accepted text; returns true
---        when it was applied. A table holds one such function per answer.
--- @param on_dismiss function|nil Runs once when the answers are dismissed
---        (Escape, typing over them, the dismiss delay), never on an acceptance
---        or when a newer request replaces them.
--- @return boolean shown False when the surface is gone (the user typed,
---         accepted or dismissed it, or a newer request replaced it).
function M.show_answers(session, answers, expected, on_accept, on_dismiss)
	if not runtime_available() or not require_state("show_answers") then return false end
	if type(answers) ~= "table" or #answers == 0 then
		error("show_answers: at least one answer is required")
	end
	if type(on_accept) == "table" then
		for index = 1, #answers do
			if type(on_accept[index]) ~= "function" then
				error("show_answers: on_accept must hold one function per answer")
			end
		end
	elseif on_accept ~= nil and type(on_accept) ~= "function" then
		error("show_answers: on_accept must be a function, a list of functions or nil")
	end
	if on_dismiss ~= nil and type(on_dismiss) ~= "function" then
		error("show_answers: on_dismiss must be a function or nil")
	end
	if session ~= fetch_request_counter then
		Logger.info(LOG, "Answers dropped: their surface is gone.")
		return false
	end
	local predictions = {}
	for index, text in ipairs(answers) do
		predictions[#predictions + 1] = {
			deletes = 0, to_type = text, nw = text, chunks = {},
			has_corrections = false, disable_bold = true, verbatim = true,
			on_accept = type(on_accept) == "table" and on_accept[index] or on_accept,
			on_dismiss = on_dismiss,
		}
	end
	local waiting = #answers < expected
	local shown_ok, shown = xpcall(function()
		return PredictionTooltipPort.wrap(tooltip).show({
			predictions = predictions, current_index = 1, enabled = is_ai_preview_enabled,
			shortcut_modifier = format_validation_shortcut(normalize_mods(validation_mods)),
			indent = prediction_indent, navigation_modifiers = normalize_mods(navigation_mods),
			background_color = tooltip.tint("ai_prediction"),
			loading_text = waiting and i18n.get("llm.generating") or nil,
			reserved_count = waiting and expected or #predictions, session_id = session,
			commit_guard = function() return runtime_available() and fetch_request_counter == session end,
		})
	end, debug.traceback)
	if not shown_ok or shown ~= true then
		Logger.error(LOG, "Answers did not paint (result: %s).", tostring(shown))
		return false
	end
	if fetch_request_counter ~= session then return false end
	if reset_llm_dismiss_timer() ~= true then return false end
	pending_predictions = predictions
	predictions_visible = true
	return true
end

--- Shows one suggestion the driver computed itself, with no request: the
--- dictionary completion (dictionary/engine/dictionary_layer.lua). It is drawn
--- as a prediction, with the autocorrection tint since no AI wrote it, and
--- accepting it hands its text to `on_accept`, which types it. It cancels no
--- debounce: an AI prediction arriving later replaces it. Its dismissal is not
--- AI telemetry.
--- @param text string The suggested word.
--- @param on_accept function Applies the suggestion; returns true when typed.
--- @return boolean shown
function M.show_local_suggestion(text, on_accept)
	if not runtime_available() or not require_state("show_local_suggestion") then return false end
	if type(text) ~= "string" or text == "" then error("show_local_suggestion: a text is required", 2) end
	if type(on_accept) ~= "function" then error("show_local_suggestion: on_accept must be a function", 2) end
	fetch_request_counter = fetch_request_counter + 1
	local session = fetch_request_counter
	local predictions = { {
		deletes = 0, to_type = text, nw = text, chunks = {},
		has_corrections = false, disable_bold = true, verbatim = true,
		on_accept = on_accept, local_suggestion = true,
	} }
	local shown_ok, shown = xpcall(function()
		return PredictionTooltipPort.wrap(tooltip).show({
			predictions = predictions, current_index = 1, enabled = true,
			shortcut_modifier = format_validation_shortcut(normalize_mods(validation_mods)),
			indent = prediction_indent, navigation_modifiers = normalize_mods(navigation_mods),
			background_color = tooltip.tint("hotstring_autocorrect"),
			loading_text = nil, reserved_count = #predictions, session_id = session,
			commit_guard = function() return runtime_available() and fetch_request_counter == session end,
		})
	end, debug.traceback)
	if not shown_ok or shown ~= true then
		Logger.error(LOG, "Local suggestion did not paint (result: %s).", tostring(shown))
		return false
	end
	if fetch_request_counter ~= session then return false end
	if reset_llm_dismiss_timer() ~= true then return false end
	pending_predictions = predictions
	predictions_visible = true
	return true
end

--- Whether the tooltip shows a local suggestion (M.show_local_suggestion). O(1).
--- @return boolean
function M.local_suggestion_visible()
	local first = pending_predictions[1]
	return M.is_visible() and first ~= nil and first.local_suggestion == true
end

--- Closes an answer surface that ends with no answer, unless the user or a
--- newer request already replaced it.
--- @param session number What open_answer_surface returned.
--- @return number|nil revision The committed close owner, absent after failed or superseded cleanup.
function M.close_answer_surface(session)
	if session ~= fetch_request_counter then return end
	local reset_ok, reset_result = xpcall(M.reset, debug.traceback)
	if not reset_ok or reset_result ~= true then
		Logger.error(LOG, "Answer surface close did not commit (result: %s).", tostring(reset_result))
		return nil
	end
	return fetch_request_counter
end

--- Shows the notice of a live-mode transition the user asked for.
--- @param text string The localised notice.
local function show_live_notice(text)
	local ok_show, shown = pcall(tooltip.show, text, true, true)
	if not ok_show or shown ~= true then
		Logger.warn(LOG, "Live mode notice was not shown: %s.", tostring(shown))
	end
end

--- Turns live mode on with a prompt profile, replacing the one it had. The menu's
--- active profile and settings are left untouched; the automatic typing trigger
--- runs this prompt until live mode is turned off. Refused with the notice of
--- request_prompt_prediction when the value is invalid, the prompt no longer
--- exists, or the AI cannot answer (paused, off, backend not ready).
--- @param value string "<profile_id>" or "<profile_id>|<count>" (no count = the menu's).
--- @return boolean started True when live mode is on with that prompt.
function M.start_live_prompt(value)
	if not require_state("start_live_prompt") then return false end
	local parsed, parse_err = PromptAction.parse(value)
	if not parsed then
		Logger.warn(LOG, "Live mode refused: invalid prompt parameter '%s' (%s).",
			tostring(value), tostring(parse_err))
		show_refusal_notice("unknown_prompt", UNKNOWN_PROMPT_KEY)
		return false
	end
	-- An empty buffer is no reason to refuse: live mode waits for the typing
	local reason = manual_refusal()
	if reason and reason ~= "empty_context" then
		Logger.info(LOG, "Live mode refused (%s).", reason)
		show_refusal_notice(reason, MANUAL_REFUSAL_KEYS[reason])
		return false
	end
	local lookup_ok, profile = xpcall(function()
		if parsed.translation_target ~= nil then
			local translation = require("ai.engine.prediction.selection_translation")
			return require("ai.engine.prediction.translate").prediction_profile(parsed.translation_target,
				translation.config(), translation.locale_names(), i18n.get_locale())
		end
		return core_llm.find_profile(parsed.profile_id)
	end, debug.traceback)
	if not lookup_ok then
		Logger.error(LOG, "Live prompt lookup raised: %s.", tostring(profile))
		return false
	end
	if type(profile) ~= "table" then
		Logger.warn(LOG, "Live mode refused: the prompt '%s' no longer exists.", parsed.profile_id)
		show_refusal_notice("unknown_prompt", UNKNOWN_PROMPT_KEY)
		return false
	end
	-- Predictions of the previous mode would stay acceptable under the notice
	if M.reset() ~= true then
		Logger.error(LOG, "Live mode not started: the visible predictions could not be cleared.")
		return false
	end
	_live = { profile_id = parsed.profile_id, num_predictions = parsed.num_predictions,
		translation_target = parsed.translation_target }
	local count = parsed.num_predictions or num_predictions
	Logger.info(LOG, "Live mode on with '%s' (%d prediction(s), debounce %dms).",
		parsed.profile_id, count, math.floor(LIVE_CONFIG.debounce_sec * 1000 + 0.5))
	local ProfileLabel = require("ai.ui.menu.profile_label")
	show_live_notice(i18n.format(LIVE_ON_KEY, ProfileLabel.format(profile.label or profile.id, count)))
	return true
end

--- Turns live mode off; the automatic typing trigger runs the menu's profile again.
--- @param reason string Why, for the log.
--- @param silent boolean True to skip the notice (pause, AI off, deleted prompt).
--- @return boolean stopped True when live mode was on.
function M.stop_live_prompt(reason, silent)
	if not _live then return false end
	local profile_id = _live.profile_id
	_live = nil
	Logger.info(LOG, "Live mode off (%s; prompt was '%s').", tostring(reason), profile_id)
	if silent == true then return true end
	-- The live tooltip must not stay acceptable once the mode is announced off
	if require_state("stop_live_prompt") and M.reset() ~= true then
		Logger.error(LOG, "Live mode off, but its visible predictions could not be cleared.")
	end
	show_live_notice(i18n.get(LIVE_OFF_KEY))
	return true
end

--- The llm_live_prompt_toggle action: turns live mode on with the binding's
--- prompt, or off when it is on, whatever prompt this binding names.
--- @param value string The binding's parameter.
--- @return boolean handled True when live mode changed state.
function M.toggle_live_prompt(value)
	if _live then return M.stop_live_prompt("toggled off", false) end
	return M.start_live_prompt(value)
end

--- @return table|nil live { profile_id, num_predictions } (nil count = the menu's), or nil when off.
function M.get_live_prompt()
	if not _live then return nil end
	return { profile_id = _live.profile_id, num_predictions = _live.num_predictions,
		translation_target = _live.translation_target }
end

--- Clears all active predictions and fully resets the prediction pipeline state.
--- Emits a keystats dismissal event when predictions were visible before the reset,
--- except at a global pause boundary where no deferred capability may survive.
--- The keymap bridge wraps this to also handle hotstring dismissal telemetry.
--- @param options table|nil Optional { suppress_telemetry = boolean }.
function M.reset(options)
	local suppress_telemetry = type(options) == "table"
		and options.suppress_telemetry == true
	local was_visible = predictions_visible and #pending_predictions > 0
	local dismissed_predictions = was_visible and pending_predictions or nil
	local cleanup_committed = true

	-- Revoke callback authority before timing, timer, UI, or diagnostic boundaries
	-- Every later cleanup step belongs to this exact generation, not its successor
	pending_predictions = {}
	predictions_visible = false
	_work_pending = false
	last_buffer_signature = nil
	llm_request_counter = llm_request_counter + 1
	fetch_request_counter = fetch_request_counter + 1
	local reset_generation = fetch_request_counter
	local cancelled_log_id = retire_request_log(_request_log_id)
	_explicit.tone_in_flight = false
	_deferred_profile_name = nil
	chain_pending = false
	_chain_generation = _chain_generation + 1

	--- Checks ownership without crossing an external boundary.
	--- @return boolean current True while no reset or dispatch superseded cleanup.
	local function reset_is_current()
		if fetch_request_counter == reset_generation then return true end
		cleanup_committed = false
		return false
	end

	--- Runs one cleanup stage without preventing its siblings from executing.
	--- @param stage string Diagnostic stage label.
	--- @param fn function Cleanup operation.
	--- @param require_true boolean Whether the operation has a strict commit result.
	--- @return boolean committed True when this stage completed as required.
	local function cleanup_stage(stage, fn, require_true)
		if not reset_is_current() then return false end
		local ok, result = xpcall(fn, debug.traceback)
		if not reset_is_current() then return false end
		if not ok or (require_true and result ~= true) then
			cleanup_committed = false
			Logger.error(LOG, "Prediction reset stage '%s' did not commit (result: %s).",
				tostring(stage), tostring(result))
			return false
		end
		return true
	end

	if suppress_telemetry then
		cleanup_stage("deferred telemetry stop", settle_deferred_telemetry, true)
		cleanup_stage("deferred profile warmup stop",
			core_llm.pause_deferred_profile_warmup, true)
	end

	-- Finalise chain timing before dismissing the canvas, with callback authority
	-- already revoked so this external boundary cannot revive the previous request
	-- The tooltip ignores this call if no chain was armed
	cleanup_stage("chain timing", tooltip.mark_chain_complete, false)

	if _chain_trigger_timer then
		cleanup_stage("chain fallback timer stop", function()
			return settle_chain_timer("fallback", "chain fallback")
		end, true)
	end
	if _chain_dispatch_timer then
		cleanup_stage("chain dispatch timer stop", function()
			return settle_chain_timer("dispatch", "chain dispatch")
		end, true)
	end

	cleanup_stage("failure counter reset", StreamingHandler.reset_failure_count, false)

	-- A false/throwing silent hide must not abort the remaining cancellation
	-- stages. Try each stronger public fallback before admitting that pixels could
	-- not be revoked, while avoiding duplicate calls to the same function value.
	local hidden = false
	local attempted_hides = {}
	local hide_candidates = {}
	for _, candidate_name in ipairs({ "hide_forced_silent", "hide_forced", "hide" }) do
		local candidate = tooltip[candidate_name]
		if type(candidate) == "function" then hide_candidates[#hide_candidates + 1] = candidate end
	end
	for _, hide_fn in ipairs(hide_candidates) do
		if not reset_is_current() then break end
		if not attempted_hides[hide_fn] then
			attempted_hides[hide_fn] = true
			local hide_ok, hide_result = xpcall(hide_fn, debug.traceback)
			if not reset_is_current() then break end
			if hide_ok and hide_result == true then
				hidden = true
				break
			end
			Logger.error(LOG, "Prediction reset hide attempt did not commit (result: %s).", tostring(hide_result))
		end
	end
	if not hidden then cleanup_committed = false end

	cleanup_stage("inactivity timer stop", stop_inactivity_timer, true)
	-- Cancel any in-flight streaming curl UNCONDITIONALLY — not gated on the current
	-- is_streaming_enabled. A stream dispatched while streaming was ON can still be in
	-- flight after the user toggles streaming OFF; gating on the live flag would skip
	-- the cancel and leak the curl task (and on MLX, the single-request connection it
	-- holds blocks the next prediction). cancel_streaming is a null-safe idempotent
	-- no-op when nothing is streaming, mirroring stop_timer()'s unconditional cancel (F-L11).
	cleanup_stage("backend stream cancel", core_llm.cancel_streaming, true)

	-- A local suggestion is no AI prediction: its dismissal is not AI telemetry.
	local local_dismissal = dismissed_predictions ~= nil and dismissed_predictions[1].local_suggestion == true
	if dismissed_predictions and not local_dismissal and not suppress_telemetry and reset_is_current() then
		-- Persistence performs an open/write/flush in the keystats. reset() is
		-- reached from the keyDown eventtap, so telemetry must run only after that
		-- callback returns. Capture the immutable pool before clearing module state.
		local schedule_ok, handle_or_err, telemetry_committed = xpcall(function()
			return schedule_deferred_telemetry(function()
				pcall(keystats.log_llm_dismissed, nil, dismissed_predictions)
				Logger.debug(LOG, "Predictions cleared (were visible).")
			end)
		end, debug.traceback)
		if not schedule_ok or telemetry_committed ~= true then
			cleanup_committed = false
			Logger.error(LOG, "Prediction dismissal telemetry could not be scheduled (result: %s).",
				tostring(handle_or_err))
		end
	end
	-- Answers that learn from a dismissal (the AI agent's automatic suggestions)
	-- are told once, after their surface is gone
	local on_dismiss = dismissed_predictions and dismissed_predictions[1].on_dismiss or nil
	if type(on_dismiss) == "function" then
		local dismiss_ok, dismiss_error = xpcall(on_dismiss, debug.traceback)
		if not dismiss_ok then
			Logger.error(LOG, "Answer dismissal callback raised: %s.", tostring(dismiss_error))
		end
	end
	log_request_cancellation(cancelled_log_id, "reset")
	reset_is_current()
	return cleanup_committed
end

--- Inline mode: types the first finished prediction through the bridge's
--- acceptance, once the callback that painted it has returned (its state sync
--- would otherwise restore the consumed pool). A prediction that erases typed
--- text (a correction) keeps its offer, and a request superseded meanwhile
--- types nothing.
--- @param preds table The final predictions, as painted.
--- @param fetch_id number The request they answer.
--- @param deps table|nil Test seam: { after, bridge, is_current }.
--- @return boolean scheduled
function M._inline_accept(preds, fetch_id, deps)
	deps = deps or {}
	local first = type(preds) == "table" and preds[1] or nil
	if type(first) ~= "table" or type(first.to_type) ~= "string" then return false end
	if (tonumber(first.deletes) or 0) > 0 then
		Logger.info(LOG, "Inline mode leaves an erasing prediction to the tooltip.")
		return false
	end
	local is_current = deps.is_current or function()
		return runtime_available() and fetch_request_counter == fetch_id and predictions_visible
			and pending_predictions[1] == first
	end
	local after = deps.after or require("core.timing.engine.deferred_work").after
	local scheduled = after(0, function()
		if not is_current() then
			Logger.debug(LOG, "Inline prediction #%s superseded before typing.", tostring(fetch_id))
			return
		end
		local bridge = deps.bridge or package.loaded["ai.engine.bridge"]
		if type(bridge) ~= "table" or type(bridge.apply_prediction) ~= "function" then
			Logger.error(LOG, "Inline mode cannot type: the keymap bridge is not loaded.")
			return
		end
		Logger.info(LOG, "Inline mode: typing the finished prediction (%d byte(s)).", #first.to_type)
		local ok, applied = xpcall(bridge.apply_prediction, debug.traceback, 1)
		if not ok or applied ~= true then
			Logger.warn(LOG, "Inline prediction was not typed: %s.", tostring(applied))
		end
	end, "llm.inline_autotype")
	if scheduled ~= true then Logger.error(LOG, "Inline prediction typing could not be scheduled.") end
	return scheduled == true
end

--- Captures the prediction at the given index for an apply operation and
--- atomically fences every older async callback before external cleanup begins.
--- The bridge logs acceptance, so the following reset must not emit dismissal.
--- @param idx number The 1-based prediction index to consume.
--- @return table|nil pred The prediction entry, or nil if the index is invalid.
--- @return table|nil all_preds The full prediction pool at the time of consumption, or nil.
function M.consume(idx)
	if not runtime_available() then return nil, nil end
	local pred = pending_predictions[idx]
	if not pred then
		Logger.warn(LOG, "consume(%d): invalid index (pool of %d prediction(s)).", idx, #pending_predictions)
		return nil, nil
	end
	local all_preds = pending_predictions
	-- Commit the logical half of acceptance before any timer/task/canvas teardown.
	-- Even if native cleanup later fails, an old stream can no longer repaint over
	-- the text the user accepted.
	predictions_visible = false
	pending_predictions = {}
	last_buffer_signature = nil
	llm_request_counter = llm_request_counter + 1
	fetch_request_counter = fetch_request_counter + 1
	local cancelled_log_id = retire_request_log(_request_log_id)
	log_request_cancellation(cancelled_log_id, "consume")
	return pred, all_preds
end

--- Runs the request chained to an accepted prediction. In live mode the
--- accepted text is not asked for again until the user types: the next
--- keystroke redraws the sentence, and a continuation from the menu's profile
--- would be a second AI tooltip.
--- @param continuation_guard function Exact-owner predicate of the chain timer.
local function run_chain_check(continuation_guard)
	if _live then
		Logger.debug(LOG, "Live mode — no chained request after an acceptance.")
		return
	end
	M.perform_check(true, nil, continuation_guard)
end

--- Arms the chain trigger after a prediction is accepted.
--- Sets chain_pending and starts a fallback timer in case the F16 signal is missed.
--- Must be called BEFORE hs.eventtap.keyStroke({}, "f16", 0) is sent by the bridge.
function M.arm_chain()
	if not runtime_available() then return false end
	if not require_state("arm_chain") then return false end
	if stop_inactivity_timer() ~= true then return false end
	-- A replacement attempt supersedes the logical intent before it crosses any
	-- native cleanup/start boundary.  If exact cleanup or the replacement start
	-- refuses, no stale chain_pending flag may survive without a business owner.
	local next_generation = _chain_generation + 1
	_chain_generation = next_generation
	chain_pending = false
	if settle_chain_timer("fallback", "prior chain fallback") ~= true then return false end
	if settle_chain_timer("dispatch", "prior chain dispatch") ~= true then return false end

	local descriptor, timer_committed = acquire_chain_timer("fallback", CHAIN_FALLBACK_SEC,
		next_generation, function(continuation_guard)
			if not chain_pending or not runtime_available() then
				chain_pending = false
				return
			end
			chain_pending = false
			Logger.warn(LOG, "Fallback chain triggered — F16 signal was missed.")
			run_chain_check(continuation_guard)
		end)
	if timer_committed ~= true then
		Logger.error(LOG, "Chain fallback timer did not commit; exact cleanup is retained.")
		return false
	end
	-- The fallback belongs to the whole arm transaction, not merely to its native
	-- start.  Publish the logical intent before crossing the rescan boundary, but
	-- keep callback delivery fenced until that boundary commits.  A synchronous
	-- delivery can then only settle this exact candidate; it can never consume an
	-- unpublished intent and leave chain_pending=true without a fallback.
	descriptor.authorized = false
	chain_pending = true
	_work_pending = true

	--- Rolls back only this arm attempt; a re-entrant successor owns the globals.
	--- @param label string Cleanup label.
	local function rollback_arm(label)
		descriptor.authorized = false
		if descriptor.generation ~= _chain_generation then return true end
		chain_pending = false
		_chain_generation = _chain_generation + 1
		if get_chain_timer("fallback") ~= descriptor then return true end
		return settle_chain_timer("fallback", label)
	end

	local suppress_ok, suppress_result = xpcall(function()
		return _state.suppress_rescan_keep_buffer(CHAIN_FALLBACK_SEC)
	end, debug.traceback)
	if not suppress_ok or suppress_result ~= true then
		rollback_arm("uncommitted chain fallback")
		Logger.error(LOG, "Chain rescan suppression did not commit: %s", tostring(suppress_result))
		return false
	end
	if descriptor.generation ~= _chain_generation
		or get_chain_timer("fallback") ~= descriptor
		or descriptor.delivery_attempted == true
		or descriptor.delivered == true
		or descriptor.settled == true then
		rollback_arm("superseded chain fallback")
		return false
	end

	descriptor.authorized = true
	return true
end






--- =============================
--- =============================
--- ======= 6/ Public API =======
--- =============================
--- =============================

--- Installs the live action-epoch predicate used by timers, fetches and actions.
--- @param fn function|nil Zero-arity predicate.
function M.set_runtime_guard(fn)
	_runtime_guard = type(fn) == "function" and fn or function() return true end
end

--- Accepts recovery ownership after the current Ollama daemon exits.
--- The API module has already invalidated readiness before calling this method.
--- @return boolean committed True when recovery ran, parked or was superseded.
function M.on_ollama_daemon_exit()
	-- The end of a restarted daemon: a short run counts toward the restart bound.
	if _ollama_restart_breaker ~= nil then _ollama_restart_breaker.exited(false, "the daemon exited") end
	_ollama_daemon_recovery_generation = _ollama_daemon_recovery_generation + 1
	_ollama_daemon_recovery_pending = true
	_ollama_daemon_recovery_inflight = false
	if cancel_ollama_recovery_timer() ~= true then return false end
	if runtime_guard_available() ~= true then
		Logger.debug(LOG, "Ollama daemon recovery parked behind the runtime guard.")
		return true
	end
	return recover_ollama_daemon()
end


--- Initializes the engine by injecting the shared keymap core state.
--- Must be called exactly once before any other engine function in this module.
--- @param core_state table The shared state object from hotstrings/engine/expander/init.lua.
--- @param ports table|nil { TimerScheduler?, HttpClient? } replace the real owners; each is
---   checked against its contract in llm.request_plan.ports. The tooltip is checked as the
---   TooltipRenderer it is drawn through.
--- @return boolean committed True only when every dependency is ready.
function M.init(core_state, ports)
	if type(core_state) ~= "table" then
		Logger.error(LOG, "M.init(): invalid core_state (expected table, got %s).", type(core_state))
		return false
	end
	if _state then
		if _state == core_state then
			Logger.warn(LOG, "M.init() called more than once with the active state — ignoring duplicate call.")
			return true
		end
		Logger.error(LOG, "M.init(): a different state is already active — replacement refused.")
		return false
	end

	-- The three ports of the request plan, checked once here so a missing method fails at
	-- wiring and not inside a timer or a network callback.
	ports = ports or {}
	if type(ports) ~= "table" then
		Logger.error(LOG, "M.init(): ports must be a table (got %s).", type(ports))
		return false
	end
	local Ports = require("ai.engine.request_plan.ports")
	local timer_port = Ports.check("TimerScheduler", ports.TimerScheduler or TimerScheduler)
	-- The backends build their own HTTP clients; only an injected one is checked here.
	local http_port = ports.HttpClient ~= nil and Ports.check("HttpClient", ports.HttpClient) or nil
	Ports.check("TooltipRenderer", PredictionTooltipPort.wrap(tooltip))

	-- A parent may only publish this engine after every child reports an exact
	-- commitment. Children treat a duplicate with the same retained binding as
	-- success, so a retry can converge after a later child refused.
	if WarmupController.init({
		core_llm        = core_llm,
		get_llm_enabled = get_runtime_llm_enabled,
	}) ~= true then
		Logger.error(LOG, "M.init(): warmup-controller dependency initialization refused.")
		return false
	end
	if StreamingHandler.init({
		core_llm  = core_llm,
		tooltip   = tooltip,
		keystats = keystats,
	}) ~= true then
		Logger.error(LOG, "M.init(): streaming-handler dependency initialization refused.")
		return false
	end

	TimerScheduler = timer_port
	if http_port ~= nil then core_llm.set_inference_client(http_port) end
	_state = core_state
	Logger.debug(LOG, "Prediction engine state injected (%d mapping(s)).", #(core_state.mappings or {}))
	return true
end

--- Arms the timer with an explicit delay: a hotstring chain the bridge admitted
--- at a word end. A completed word arms through start_timer_word_end; nothing
--- arms inside a word (word-boundary-only trigger), so a delay is required.
--- @param delay_override number Timer delay in seconds.
function M.start_timer(delay_override)
	if type(delay_override) ~= "number" then
		error("start_timer needs a delay; a completed word arms through start_timer_word_end", 2)
	end
	if not runtime_available() then return false end
	return start_inactivity_timer(delay_override) == true
end

--- Arms the timer after a completed word, the only place an automatic prediction
--- fires: at once when instant_on_word_end is enabled, else after the debounce.
function M.start_timer_word_end()
	if not runtime_available() then return false end
	return start_inactivity_timer(nil, true) == true
end

--- Cancels the inactivity timer without firing the LLM check.
--- Also terminates any in-flight streaming task: the GPU should not keep generating
--- tokens for a request that is now stale. Without this, a new request queues behind
--- the old curl process and the perceived TTFT is (old generation remaining) + (new TTFT).
function M.stop_timer()
	local committed = true
	local timer_ok, timer_result = xpcall(stop_inactivity_timer, debug.traceback)
	if not timer_ok or timer_result ~= true then
		committed = false
		Logger.error(LOG, "Inactivity timer cancellation did not commit (result: %s).",
			tostring(timer_result))
	end
	local stream_ok, stream_result = xpcall(core_llm.cancel_streaming, debug.traceback)
	if not stream_ok or stream_result ~= true then
		committed = false
		Logger.error(LOG, "Active stream cancellation did not commit (result: %s).", tostring(stream_result))
	end
	return committed
end

--- Consumes the F16 chain signal if a chain is pending.
--- Called from the keymap bridge's keystroke handler before any other routing.
--- @param keyCode number The macOS key code of the pressed key.
--- @return boolean True if the F16 event was consumed and the chain was triggered.
function M.handle_chain_signal(keyCode)
	if not runtime_available() then return false end
	if keyCode ~= KEYCODE_LLM_CHAIN or not chain_pending then return false end
	local fallback = get_chain_timer("fallback")
	if type(fallback) ~= "table" or fallback.authorized ~= true
		or fallback.generation ~= _chain_generation then
		-- arm_chain publishes the logical intent before crossing its suppression
		-- boundary, but the F16 consumer may only replace a fully committed fallback.
		return false
	end
	-- Never run perform_check inline: this function is reached from the keymap
	-- CGEventTap callback (llm_bridge.handle_llm_keys), and perform_check calls
	-- AppFilter.is_blocked, which issues uncached cross-process Accessibility
	-- queries. Stalling the tap risks kCGEventTapDisabledByTimeout, which kills
	-- the keyboard until the tap is re-armed. Deferring by one run-loop tick makes
	-- this path structurally identical to the CHAIN_FALLBACK_SEC timer that calls
	-- the same function.
	if settle_chain_timer("dispatch", "prior chain dispatch") ~= true then
		return true
	end
	local generation = _chain_generation
	local descriptor, dispatch_committed = acquire_chain_timer("dispatch", 0, generation,
		function(continuation_guard)
			if runtime_available() then run_chain_check(continuation_guard) end
		end)
	if dispatch_committed ~= true then
		Logger.error(LOG, "F16 dispatch deferral did not commit; fallback retained.")
		-- F16 is an internal owned signal. Consume it while the already-armed
		-- fallback remains the sole path to the chained request.
		return true
	end

	chain_pending = false
	if _chain_trigger_timer then
		if settle_chain_timer("fallback", "superseded chain fallback") ~= true then
			-- TimerScheduler fenced fallback business delivery before the native
			-- stop attempt. Keep its exact cleanup debt, but do not revoke the one
			-- committed dispatch or the chain would have no remaining business path.
			Logger.error(LOG, "Superseded chain fallback remains exact cleanup debt.")
		end
	end
	Logger.debug(LOG, "F16 received — chained LLM dispatch committed.")
	return true
end

--- Reports whether a prediction is pending: debounce armed, request in
--- flight, chain pending or predictions shown. O(1), eventtap-safe.
--- @return boolean pending True while user activity must cancel prediction work.
function M.has_pending_work() return _work_pending end

--- Revokes every pending prediction on user activity, in O(1) and without any
--- native call, so it runs inside the eventtap that saw the activity. Late
--- answers fail the request-counter check from now on; the debounce callback
--- loses its authority. The native cleanup (timer, curl, canvas) belongs to
--- settle_activity_cancel(), called once the eventtap has returned.
--- @return number|nil token Debounce generation seen, nil when nothing was pending.
function M.revoke_for_activity()
	if not _work_pending then return nil end
	_work_pending = false
	llm_request_counter = llm_request_counter + 1
	fetch_request_counter = fetch_request_counter + 1
	chain_pending = false
	_chain_generation = _chain_generation + 1
	if _inactivity_timer then _inactivity_timer.authorized = false end
	return _inactivity_generation
end

--- Finishes a revocation off the eventtap: cancels the streams, hides the
--- surface and stops the debounce. When the typing path already stopped or
--- re-armed the debounce, it owns the surface (a hotstring preview may be on
--- screen) and the next pause: only the revoked request's streams remain.
--- @param token number Debounce generation returned by revoke_for_activity().
--- @return boolean committed True when the cleanup committed.
function M.settle_activity_cancel(token)
	if type(token) ~= "number" then error("activity cancel token must be a number", 2) end
	if token ~= _inactivity_generation then return M.stop_streams_for_activity() end
	return M.reset() == true
end

--- Stops the backend streams of a revoked request without touching a debounce
--- armed after it.
--- @return boolean committed True when the backend cancellation committed.
function M.stop_streams_for_activity()
	local ok, result = xpcall(core_llm.cancel_streaming, debug.traceback)
	if not ok or result ~= true then
		Logger.error(LOG, "Activity stream cancellation did not commit (result: %s).", tostring(result))
		return false
	end
	return true
end

--- Captures the existing request/reset revision without native work.
--- A producer compares this opaque value again before deferred publication;
--- resets and newer prediction/answer dispatches revoke the retained revision.
--- @return number revision RAM-only request owner revision.
function M.current_request_revision() return fetch_request_counter end

--- @return boolean True while predictions are displayed and awaiting user interaction.
function M.is_visible() return runtime_available() and predictions_visible end

--- Tells what the request in flight or the tooltip shown belongs to: the AI
--- agent's automatic mode is not held back by an automatic prediction, but
--- waits for anything the user asked for.
--- @return string|nil kind "automatic", "explicit", or nil when neither is current.
function M.ai_activity()
	if _activity == nil or _activity.fetch ~= fetch_request_counter then return nil end
	return _activity.kind
end

--- @return boolean True between an accepted prediction and the incoming F16 chain signal.
function M.is_chain_pending() return runtime_available() and chain_pending end

--- @return table The current pending predictions array.
function M.get_predictions()
	if not runtime_available() then return {} end
	return pending_predictions
end

--- @return number|nil The currently selected prediction index, or nil.
function M.get_current_index()
	if not runtime_available() then return nil end
	return tooltip.get_current_index()
end

--- Navigates the prediction selection by the given delta.
--- @param delta number Positive moves down the list, negative moves up.
function M.navigate(delta)
	if not runtime_available() then return false end
	return tooltip.navigate(delta)
end

--- Normalizes a modifier input (string or table) to a plain array of strings.
--- Exported so the keymap bridge can use it when routing modifier+key combos.
--- @param mod_input string|table
--- @return table
function M.normalize_mods(mod_input) return normalize_mods(mod_input) end

--- @return table Normalized navigation modifier array.
function M.get_navigation_mods() return normalize_mods(navigation_mods) end

--- @return table Normalized validation modifier array.
function M.get_validation_mods() return normalize_mods(validation_mods) end

-- Export constants needed by external callers
M.KEYCODE_LLM_CHAIN  = KEYCODE_LLM_CHAIN   -- Bridge uses this to detect the chain signal
M.CHAIN_FALLBACK_SEC = CHAIN_FALLBACK_SEC  -- Bridge passes this to suppress_rescan_keep_buffer


-- Enable Enter-to-accept only after the user has explicitly navigated at least once;
-- without this guard, pressing Enter on the very first shown prediction would type a newline.
tooltip.set_navigate_callback(function()
	tooltip.set_enter_validates(true)
	return true
end)

return M
