--- ai/engine/api/ollama.lua

--- ==============================================================================
--- MODULE: LLM API Controller (Ollama)
--- DESCRIPTION:
--- Manages communication with the local Ollama API.
---
--- FEATURES & RATIONALE:
--- 1. Candidates at once: when the shared batching plan says `concurrent`
---    (_shared/ai/data/inference.json candidates), fetch_parallel sends every
---    candidate's request together, each on its own curl task (streamed) or its
---    own HTTP owner (not streamed), so Ollama decodes them on its parallel
---    slots over the shared cached prompt prefix instead of three full
---    latencies in a row. One stream generation covers the group, and
---    cancel_streaming terminates every candidate's task, so the server stops
---    every sequence and no late chunk of a cancelled candidate is painted.
--- ==============================================================================

local M = {}
local Errors = require("diagnostics.engine.adapter_errors")
local Logger  = require("core.logger.engine.logger")
local text_utils = require("core.text.engine.utils")
local Notifications = require("core.ui.engine.notifications")
local i18n    = require("core.i18n.engine.i18n")
local Parser         = require("ai.engine.api.parser")
local Profiles       = require("ai.engine.settings.profiles")
local ApiCommon      = require("ai.engine.api.common")
local Ports = require("ai.engine.request_plan.ports")
local TokenBudget = require("ai.engine.request_plan.token_budget")
-- Independent inference, availability, and warmup owners prevent one semantic
-- operation from superseding another merely because both use HTTP
local _infer_client  = require("core.network.adapters.http_client").new()
local _check_client  = require("core.network.adapters.http_client").new()
local _warmup_client = require("core.network.adapters.http_client").new()
-- Screen reading (ai/engine/prediction/screen_answer.lua) never shares the prediction owner
local _vision_client = require("core.network.adapters.http_client").new()
-- The AI agent menu's model listing never supersedes a request in flight
local _listing_client = require("core.network.adapters.http_client").new()
-- The HTTP owner of candidate slot N of a request sent at once, when it is not
-- streamed: an owner replaces its request in flight with the next, so the
-- candidates cannot share _infer_client. Created on first use.
local HttpClientAdapter = require("core.network.adapters.http_client")
local _candidate_clients = {}
local JsonCodec      = require("core.fs.adapters.json_codec")
local FileSystem     = require("core.fs.adapters.file_system")
local TimerScheduler = require("core.events.timer_scheduler")
local ProgressiveReveal = require("ai.engine.prediction.progressive_reveal")
local ShellRunner    = require("core.process.adapters.shell_runner")
local OllamaBinary = require("ai.engine.ollama.binary")
local OllamaServerCommand = require("ai.engine.ollama.server_command")
local ManagedDaemon = require("ai.adapters.managed_ollama_daemon")
local RuntimeChoice = require("core.lifecycle.engine.core.ollama_runtime_choice")
local OllamaEndpoint = require("ai.engine.ollama.endpoint")
local LOG            = "llm.api_ollama"
local LocalModelPolicy = require("ai.engine.ollama.local_model_policy")

--- The think field of an Ollama chat body: false, or the effort level of a
--- family that ignores false (thinking_off.json through thinking_families,
--- required at the first body: it reads the shared tree).
--- @param model_name string The Ollama model tag.
--- @return boolean|string think
local function ollama_think(model_name)
	return require("ai.engine.api.thinking_families").ollama_think(model_name)
end

-- Ollama bind address. The default port is the single source in
-- _shared/ai/data/defaults.json (llm_ollama_owned_port, surfaced via DEFAULT_STATE); a user
-- override owned by OllamaEndpoint wins so a port collision can be resolved
-- without editing any file. Host stays loopback.
--- Reads a valid user port override from persistent storage, or nil when unset.
--- @return integer|nil
local function read_ollama_port_override()
	return OllamaEndpoint.read_port_override()
end

--- Resolves the Ollama port: a valid user override wins, otherwise the canonical
--- default from _shared/ai/data/defaults.json (DEFAULT_STATE.llm_ollama_owned_port). init is
--- required lazily to avoid the init <-> api_ollama require cycle.
--- @return integer
local function resolve_ollama_port()
	local override = read_ollama_port_override()
	if override then return override end
	return OllamaEndpoint.get_default_port()
end

--- Returns the Ollama base URL ("http://host:port"), honouring the user override.
--- @return string
function M.get_base_url()
	return OllamaEndpoint.get_base_url()
end

--- Returns the canonical configured Ollama port used by both clients and daemon launchers.
--- @return integer port
function M.get_port()
	return resolve_ollama_port()
end

local ok_kl, keystats = pcall(require, "metrics.engine")
if not ok_kl then keystats = nil end

local _req_counter = 0
local _ollama_started = false
local _ollama_starting = false
local _ollama_start_generation = 0
local _ollama_start_transaction = nil
local _ollama_launch_timer = nil
local _ollama_serve_task = nil
local _ollama_ambiguous_task = nil
local _ollama_start_resume_pending = false
local _ollama_start_cleanup_pending = false
local _ollama_start_pause_in_progress = false
local _ollama_start_pause_fenced = false
-- Native task/timer acquisition can synchronously re-enter ScriptControl.  The
-- exact slots are not terminal until the outer start frame returns and is
-- revalidated, so PAUSE/RESUME must refuse cleanup while this depth is non-zero.
local _ollama_start_acquisition_depth = 0
local _ollama_server_retirement_depth = 0
local _ollama_launch_cleanup_observers = {}
local DEDUPLICATION_ENABLED = ApiCommon.DEFAULT_DEDUPLICATION_ENABLED
-- Retry policy lives in _shared/ai/data/inference.json so the AHK twin can read
-- the same numbers. ``max_mult`` is the upper bound on attempts as a
-- multiple of requested_predictions; ``retry_temp_step`` is added on top of
-- the diversity step for the 2nd attempt; ``retry_extra_tokens`` gives the
-- retry a larger budget so a too-short first attempt has room to finish.
local _RETRY_MAX_MULT, _RETRY_TEMP_STEP, _RETRY_EXTRA_TOKENS = ApiCommon.get_retry_policy()
local RETRY_FAILED_PREDICTION_ENABLED        = (_RETRY_MAX_MULT or 0) > 1
local RETRY_FAILED_PREDICTION_MAX_MULTIPLIER = _RETRY_MAX_MULT

-- Holds the current in-flight hs.task; cancelled when a new streaming request starts.
-- The streaming flag itself is owned by ai/engine/init.lua and passed per-call.
local _active_stream_task = nil
-- The curl tasks of the candidates of one request sent at once (fetch_parallel),
-- as a set: each is owned until its exact settlement, and cancel_streaming
-- terminates every one of them, never only the last started.
local _candidate_tasks = {}
local _payload_cleanup = nil
-- Monotonic counter; each new stream gets its own ID so a stale on_done from a
-- terminated stream does not clobber the active task reference of a newer one.
local _stream_generation  = 0
-- Readiness flag: true once warmup has confirmed the model is loaded
local _is_ready           = false
local _ready_origin       = nil
-- Bumped by reset_ready(); a warmup callback that captured an older value describes
-- a server/model that is no longer current and must discard itself. Mirrors the
-- api_mlx _warmup_gen invariant (F-L4).
local _warmup_gen         = 0
local _warmup_active      = false
local _warmup_request     = nil
local _warmup_acquisition_depth = 0
local _warmup_last_model  = nil
local _warmup_resume_pending = false
local _warmup_explicitly_stopped = false
local _warmup_resume_timer = nil
local _warmup_resume_observers = {}
local _warmup_client_recovery_token = nil
local WARMUP_RESUME_COMMIT_DELAY_SEC = 0.05

--- Captures daemon custody for a held model consent without starting a service.
--- The predicate grants no readiness or signalling authority and never joins a
--- successor occupying the same endpoint after native retirement.
--- @return function current Exact original daemon generation and retained slots.
function M.capture_service_owner()
	local generation = _ollama_start_generation
	local serve, ambiguous = _ollama_serve_task, _ollama_ambiguous_task
	return function()
		return generation == _ollama_start_generation
			and serve == _ollama_serve_task and ambiguous == _ollama_ambiguous_task
	end
end

--- Reads ScriptControl's exact public pause state and epoch without requiring it
--- through the LLM dependency cycle.
local function read_script_pause_state()
	local control = package.loaded["shortcuts.engine.script_control"]
	if type(control) ~= "table" then return false, 0, true end
	local epoch = 0
	if type(control.get_pause_epoch) == "function" then
		local epoch_ok, value = xpcall(control.get_pause_epoch, debug.traceback)
		if not epoch_ok or type(value) ~= "number" then return true, -1, false end
		epoch = value
	end
	if type(control.is_paused) ~= "function" then return false, epoch, true end
	local paused_ok, paused = xpcall(control.is_paused, debug.traceback)
	if not paused_ok or type(paused) ~= "boolean" then return true, epoch, false end
	return paused, epoch, true
end

--- Cancels the exact post-RESUMED staging timer without losing refusal debt.
local stage_warmup_resume
local recover_warmup_resume
local recover_warmup_after_client
local begin_warmup_resume_activation
local recover_ollama_start_after_settlement

--- Settles the exact supervised startup request once.
--- @param generation number Startup generation owned by the request.
--- @param committed boolean Whether the daemon reached native publication.
--- @param reason string Stable terminal diagnostic.
--- @return boolean settled True when this generation owned a request.
local function settle_ollama_start_transaction(generation, committed, reason)
	local transaction = _ollama_start_transaction
	if type(transaction) ~= "table" or transaction.generation ~= generation then return false end
	_ollama_start_transaction = nil
	local ok, callback_result = xpcall(function()
		return transaction.on_settled(committed == true, reason)
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Ollama startup settlement callback raised: %s.", tostring(callback_result))
	end
	return true
end

--- Checks the live authority attached to one supervised startup generation.
--- Unsupervised starts preserve the historical explicit-caller contract.
--- @param generation number Startup generation.
--- @return boolean authorized
local function ollama_start_authorized(generation)
	local transaction = _ollama_start_transaction
	if type(transaction) ~= "table" or transaction.generation ~= generation then return true end
	local ok, authorized = xpcall(transaction.is_authorized, debug.traceback)
	if not ok then
		Logger.error(LOG, "Ollama startup authority check raised: %s.", tostring(authorized))
		return false
	end
	return authorized == true
end

--- Publishes one optional supervised request on the exact startup generation.
--- @param options table|nil Optional callbacks supplied by the orchestrator.
--- @param generation number Startup generation.
--- @return boolean committed
local function register_ollama_start_transaction(options, generation)
	if options == nil then return true end
	if type(options) ~= "table" or type(options.on_settled) ~= "function"
		or type(options.is_authorized) ~= "function"
		or (options.on_acquired ~= nil and type(options.on_acquired) ~= "function") then
		Logger.error(LOG, "ensure_running(): supervised options require on_settled and is_authorized callbacks.")
		return false
	end
	if _ollama_start_transaction ~= nil then
		Logger.error(LOG, "ensure_running(): another supervised startup request is already active.")
		return false
	end
	_ollama_start_transaction = {
		generation = generation,
		on_settled = options.on_settled,
		is_authorized = options.is_authorized,
		on_acquired = options.on_acquired,
	}
	return true
end
local has_pending_ollama_start_owner

--- Returns whether either Ollama owner owes post-pause restoration.
--- @return boolean pending
local function has_ollama_resume_intent()
	return _warmup_resume_pending == true or _ollama_start_resume_pending == true
end

local function cancel_warmup_resume_timer()
	local handle = _warmup_resume_timer
	if type(handle) ~= "table" or handle.timer == nil then
		_warmup_resume_timer = nil
		return true
	end
	local ok, result = xpcall(function()
		return TimerScheduler.cancel(handle)
	end, debug.traceback)
	if not ok or result ~= true then return false end
	if _warmup_resume_timer == handle then _warmup_resume_timer = nil end
	return true
end

local function observe_warmup_resume_settlement(handle, epoch, generation)
	if type(handle) ~= "table" or _warmup_resume_observers[handle] == true then return true end
	if type(TimerScheduler.onSettled) ~= "function" then return false end
	_warmup_resume_observers[handle] = true
	local ok, registered_or_err = xpcall(function()
		return TimerScheduler.onSettled(handle, function()
			_warmup_resume_observers[handle] = nil
			if _warmup_resume_timer == handle then _warmup_resume_timer = nil end
			if generation ~= _warmup_gen or not has_ollama_resume_intent() then return end
			local paused, current_epoch, state_ok = read_script_pause_state()
			if state_ok == true and paused ~= true and current_epoch == epoch then
				recover_warmup_resume(epoch, true)
			end
		end)
	end, debug.traceback)
	if not ok or registered_or_err ~= true then
		_warmup_resume_observers[handle] = nil
		return false
	end
	return true
end

--- Stages one warmup activation until the same ScriptControl epoch publishes
--- RESUMED. A later owner refusal rolls this exact timer back through pause_warmup.
local function arm_warmup_resume(epoch)
	if type(_warmup_resume_timer) == "table"
		and _warmup_resume_timer.timer ~= nil
		and _warmup_resume_timer.committed == true then
		return true
	end
	if cancel_warmup_resume_timer() ~= true then return false end
	if not has_ollama_resume_intent() then return true end
	if type(_warmup_resume_timer) == "table"
		and _warmup_resume_timer.timer ~= nil
		and _warmup_resume_timer.committed == true then
		return true
	end
	local generation = _warmup_gen
	local handle
	local committed
	local arm_ok, arm_error = xpcall(function()
		handle, committed = TimerScheduler.after(WARMUP_RESUME_COMMIT_DELAY_SEC, function()
			if _warmup_resume_timer ~= handle then return end
			if handle.timer ~= nil then
				observe_warmup_resume_settlement(handle, epoch, generation)
				return
			end
			_warmup_resume_timer = nil
			if committed ~= true or generation ~= _warmup_gen
				or not has_ollama_resume_intent() then return end
			local paused, current_epoch, state_ok = read_script_pause_state()
			if state_ok ~= true then
				recover_warmup_resume(epoch, false)
				return
			end
			if current_epoch ~= epoch then return end
			if paused == true then
				recover_warmup_resume(epoch, false)
				return
			end
			begin_warmup_resume_activation(epoch, true)
		end)
	end, debug.traceback)
	if type(handle) == "table" and handle.timer ~= nil then
		_warmup_resume_timer = handle
	end
	if not arm_ok or committed ~= true or type(handle) ~= "table" or handle.timer == nil then
		if type(handle) == "table" and handle.timer ~= nil then
			observe_warmup_resume_settlement(handle, epoch, generation)
		end
		-- `ok and committed or error` would drop a refusal's own false or nil.
		local cause = arm_error
		if arm_ok then cause = committed end
		Logger.error(LOG, "Ollama warmup resume staging failed: %s.", tostring(cause))
		return false
	end
	handle.committed = true
	_warmup_resume_timer = handle
	return true
end

stage_warmup_resume = arm_warmup_resume

recover_warmup_resume = function(epoch, allow_direct)
	if _warmup_client_recovery_token ~= nil then return true end
	if stage_warmup_resume(epoch) == true then return true end
	if type(_warmup_resume_timer) == "table" and _warmup_resume_timer.timer ~= nil then
		return false
	end
	if stage_warmup_resume(epoch) == true then return true end
	if type(_warmup_resume_timer) == "table" and _warmup_resume_timer.timer ~= nil then
		return false
	end
	if allow_direct ~= true then return false end
	local paused, current_epoch, state_ok = read_script_pause_state()
	if state_ok ~= true or paused == true or current_epoch ~= epoch
		or not has_ollama_resume_intent() then return false end
	return begin_warmup_resume_activation(epoch, false)
end

--- Restages only the pre-pause daemon intent after exact cleanup settlement.
recover_ollama_start_after_settlement = function()
	if has_pending_ollama_start_owner() then return end
	_ollama_start_cleanup_pending = false
	if _ollama_start_pause_in_progress == true
		or _ollama_start_resume_pending ~= true then return end
	local paused, epoch, state_ok = read_script_pause_state()
	if state_ok == true and paused ~= true then
		recover_warmup_resume(epoch, true)
	end
end

recover_warmup_after_client = function(epoch, allow_direct)
	local recovery_generation = _warmup_gen
	if type(_warmup_client.onSettled) ~= "function" then
		return recover_warmup_resume(epoch, allow_direct)
	end
	local token = {}
	_warmup_client_recovery_token = token
	local ok, registered_or_err = xpcall(function()
		return _warmup_client.onSettled(function()
			if _warmup_client_recovery_token ~= token then return end
			_warmup_client_recovery_token = nil
			if recovery_generation ~= _warmup_gen or _warmup_resume_pending ~= true then return end
			local paused, current_epoch, state_ok = read_script_pause_state()
			if state_ok == true and paused ~= true and current_epoch == epoch then
				recover_warmup_resume(epoch, allow_direct)
			end
		end)
	end, debug.traceback)
	if not ok or registered_or_err ~= true then
		if _warmup_client_recovery_token == token then
			_warmup_client_recovery_token = nil
		end
		return recover_warmup_resume(epoch, allow_direct)
	end
	return true
end

begin_warmup_resume_activation = function(epoch, allow_direct_recovery)
	_ollama_start_pause_fenced = false
	if _ollama_start_resume_pending == true then
		if _ollama_start_cleanup_pending == true or has_pending_ollama_start_owner() then
			return false
		end
		local start_ok, start_result = xpcall(M.ensure_running, debug.traceback)
		if not start_ok or start_result ~= true then
			Logger.error(LOG, "Ollama resumed daemon start did not commit: %s.",
				tostring(start_result))
			return recover_warmup_resume(epoch, allow_direct_recovery)
		end
		_ollama_start_resume_pending = false
	end
	if _warmup_resume_pending ~= true then return true end
	local terminal = false
	local outcome = false
	local call_ok, accepted_or_err = xpcall(function()
		return M.warmup(_warmup_last_model, function(committed)
			if terminal then return end
			terminal = true
			if committed == true then
				_warmup_resume_pending = false
				outcome = true
				return
			end
			outcome = recover_warmup_after_client(epoch, allow_direct_recovery)
		end)
	end, debug.traceback)
	local accepted = call_ok == true and accepted_or_err or false
	if not call_ok then
		Logger.error(LOG, "Ollama resumed warmup raised: %s.", tostring(accepted_or_err))
	end
	if accepted ~= true and terminal ~= true then
		terminal = true
		return recover_warmup_after_client(epoch, allow_direct_recovery)
	end
	if terminal == true then return outcome == true end
	return accepted == true
end

--- Returns true when the backend has confirmed it can answer inference requests.
--- @return boolean
function M.is_ready()
	if _is_ready == true and _ready_origin ~= M.get_base_url() then M.reset_ready() end
	if has_ollama_resume_intent() and _warmup_client_recovery_token == nil then
		local paused, epoch, state_ok = read_script_pause_state()
		if state_ok == true and paused ~= true then
			if _warmup_resume_pending == true then
				recover_warmup_after_client(epoch, true)
			else
				recover_warmup_resume(epoch, true)
			end
		end
	end
	return _is_ready
end

--- Clears the readiness flag so the NEXT warmup must re-confirm the backend.
--- _is_ready is only ever set true by a 200 warmup; nothing else cleared it, so a
--- backend round-trip (MLX retires the owned `ollama serve`, then back to Ollama) or a model
--- switch left it stale-true. The warmup retry chain then self-terminates on the
--- stale flag and perform_check dispatches to a dead/cold server. Mirrors the MLX
--- reset_endpoints() invariant: a fresh server/model deserves a fresh verdict (F-M8).
function M.reset_ready()
	_is_ready = false
	_ready_origin = nil
	-- Clearing the flag alone is racy: an Ollama warmup POST triggers the actual
	-- model load and can stay in flight for tens of seconds, so a response issued
	-- against the PREVIOUS server can still land after this reset and flip
	-- _is_ready back to true. warmup_controller.try_warmup then sees a ready
	-- backend, logs "stopping retry chain" and terminates — no warmup ever runs
	-- again for the session and every prediction goes to a dead server. Bumping
	-- the generation makes those in-flight callbacks self-discard.
	_warmup_gen = _warmup_gen + 1
	Logger.debug(LOG, "Ollama readiness flag reset — next warmup must re-confirm (gen %d).", _warmup_gen)
end

--- Delegates recovery to the prediction runtime without introducing a require
--- cycle through modules.llm. The runtime owns backend selection, the user gate,
--- global pause and the retry controller, so this transport owner may only
--- invalidate its own verdict and request recovery.
--- @return boolean committed True when recovery was accepted or parked.
local function delegate_daemon_exit_recovery()
	local owner = package.loaded["ai.engine.prediction.engine"]
	if type(owner) ~= "table" or type(owner.on_ollama_daemon_exit) ~= "function" then
		Logger.warn(LOG,
			"Ollama server exited before the prediction recovery owner was available; readiness remains false.")
		return false
	end
	local ok, result = xpcall(owner.on_ollama_daemon_exit, debug.traceback)
	if not ok or result ~= true then
		Logger.error(LOG, "Ollama daemon recovery was not accepted: %s.", tostring(result))
		return false
	end
	return true
end

--- Returns whether a non-terminal daemon-start capability still exists.
--- A published daemon deliberately remains outside pause ownership.
--- @return boolean pending
has_pending_ollama_start_owner = function()
	return _ollama_launch_timer ~= nil
		or _ollama_ambiguous_task ~= nil
		or (_ollama_serve_task ~= nil and _ollama_started ~= true)
end

--- Joins one exact startup task without mistaking accepted termination for exit.
--- @param label string Stable owner label.
--- @param task table|nil ShellRunner task handle.
--- @param owns function Returns whether the same slot still owns the task.
--- @param release function Clears the exact task slot.
--- @return boolean settled
local function settle_ollama_start_task(label, task, owns, release)
	if task == nil then return true end
	local ok, accepted_or_err, state = xpcall(function()
		return task.terminate()
	end, debug.traceback)
	-- A hostile synchronous completion is stronger evidence than the outer
	-- terminate result, including mutate-then-false/nil/throw doubles
	if not owns() then return true end
	if ok == true and accepted_or_err == true and state == "settled" then
		release()
		return true
	end
	if not ok or accepted_or_err ~= true then
		Logger.error(LOG, "%s termination did not settle: %s.", label,
			tostring(accepted_or_err))
	end
	return false
end

--- Observes exact settlement of a launch timer retained after stop refusal.
--- @param handle table TimerScheduler handle.
--- @return boolean registered
local function observe_ollama_launch_cleanup(handle)
	if type(handle) ~= "table" then return false end
	if _ollama_launch_cleanup_observers[handle] == true then return true end
	if type(TimerScheduler.onSettled) ~= "function" then return false end
	_ollama_launch_cleanup_observers[handle] = true
	local ok, registered_or_err = xpcall(function()
		return TimerScheduler.onSettled(handle, function()
			if _ollama_launch_cleanup_observers[handle] ~= true then return end
			_ollama_launch_cleanup_observers[handle] = nil
			if _ollama_launch_timer ~= handle then return end
			_ollama_launch_timer = nil
			if type(recover_ollama_start_after_settlement) == "function" then
				recover_ollama_start_after_settlement()
			end
		end)
	end, debug.traceback)
	if not ok or registered_or_err ~= true then
		_ollama_launch_cleanup_observers[handle] = nil
		return false
	end
	return true
end

--- Cancels the exact daemon launch timer while retaining refusal debt.
--- @return boolean settled
local function settle_ollama_launch_timer()
	local handle = _ollama_launch_timer
	if type(handle) ~= "table" or handle.timer == nil then
		_ollama_launch_timer = nil
		return true
	end
	observe_ollama_launch_cleanup(handle)
	local ok, result = xpcall(function()
		return TimerScheduler.cancel(handle)
	end, debug.traceback)
	if _ollama_launch_timer ~= handle then return true end
	if ok ~= true or result ~= true then return false end
	_ollama_launch_cleanup_observers[handle] = nil
	_ollama_launch_timer = nil
	return true
end

--- Retries every non-terminal daemon-start cleanup owner.
--- @return boolean settled
local function settle_ollama_start_cleanup()
	if _ollama_start_acquisition_depth > 0 then return false end
	local timer_settled = settle_ollama_launch_timer()
	local serve_settled = true
	if _ollama_started ~= true then
		local serve_task = _ollama_serve_task
		serve_settled = settle_ollama_start_task(
			"Ollama unpublished serve task", serve_task,
			function() return _ollama_serve_task == serve_task end,
			function() if _ollama_serve_task == serve_task then _ollama_serve_task = nil end end)
	end
	local ambiguous_task = _ollama_ambiguous_task
	local ambiguous_settled = settle_ollama_start_task(
		"Ollama ambiguous startup task", ambiguous_task,
		function() return _ollama_ambiguous_task == ambiguous_task end,
		function() if _ollama_ambiguous_task == ambiguous_task then _ollama_ambiguous_task = nil end end)
	local settled = timer_settled and serve_settled
		and ambiguous_settled and not has_pending_ollama_start_owner()
	if settled then _ollama_start_cleanup_pending = false end
	return settled
end

--- Fences and joins only a daemon start that has not yet been published.
--- @return boolean settled
local function quiesce_ollama_start()
	if _ollama_start_cleanup_pending ~= true
		and not has_pending_ollama_start_owner()
		and _ollama_starting ~= true
		and _ollama_start_acquisition_depth == 0 then
		return true
	end
	local quiesced_generation = _ollama_start_generation
	_ollama_start_generation = _ollama_start_generation + 1
	_ollama_starting = false
	_ollama_start_cleanup_pending = true
	settle_ollama_start_transaction(quiesced_generation, false, "startup quiesced")
	if _ollama_start_acquisition_depth > 0 then return false end
	return settle_ollama_start_cleanup()
end

--- Invalidates any in-flight warmup POST so its response cannot flip _is_ready or
--- fire the user-facing "server ready" notification after the LLM gate closed
--- (pause, or set_llm_enabled(false)). Mirrors api_mlx.stop_warmup (M-3), but
--- without a _warmup_stopped flag — Ollama has no self-rescheduling retry chain to
--- short-circuit — and without clearing _is_ready, so a resume does not force a
--- pointless re-warm when the weights really are loaded.
local function quiesce_warmup()
	_warmup_gen = _warmup_gen + 1
	_warmup_active = false
	local timer_settled = cancel_warmup_resume_timer() == true
	local detail
	local ok, result = xpcall(function()
		local settled, cancel_detail = _warmup_client.cancel()
		detail = cancel_detail
		return settled
	end, debug.traceback)
	local client_settled = ok == true and result == true
	if client_settled then _warmup_client_recovery_token = nil end
	-- hs.http.asyncPost returns no task: a POST in flight is revoked logically and
	-- its answer is fenced by _warmup_gen, so the stop has happened (as for MLX).
	if ok == true and result == false and detail == "pending" then client_settled = true end
	if not client_settled then
		Logger.error(LOG, "stop_warmup() could not retire its HTTP owner: %s.", tostring(result))
	end
	if _warmup_acquisition_depth > 0 then
		Logger.error(LOG, "stop_warmup() is waiting for the original POST acquisition to unwind.")
		return false
	end
	if not timer_settled or not client_settled then return false end
	Logger.debug(LOG, "stop_warmup() — gen bumped to %d, in-flight warmup invalidated.", _warmup_gen)
	return true
end

function M.stop_warmup()
	_warmup_resume_pending = false
	_warmup_explicitly_stopped = true
	return quiesce_warmup()
end

--- Retires only this module's original foreground daemon, including a published
--- READY owner. External servers never acquire a handle here. EOF is a request;
--- the exact RETIRED receipt and native completion remain required for release.
--- @return boolean settled True only when the retained daemon owners are joined.
function M.stop_owned_server()
	if _ollama_server_retirement_depth > 0 then return false end
	_ollama_server_retirement_depth = _ollama_server_retirement_depth + 1
	local ok, settled = xpcall(function()
		local generation = _ollama_start_generation
		_ollama_start_generation = generation + 1
		_ollama_start_resume_pending = false
		_ollama_starting = false
		_ollama_started = false
		_ollama_start_cleanup_pending = true
		M.reset_ready()
		settle_ollama_start_transaction(generation, false, "owned server retirement")
		local warmup_settled = M.stop_warmup()
		local daemon_settled = settle_ollama_start_cleanup()
		return warmup_settled == true and daemon_settled == true
	end, debug.traceback)
	_ollama_server_retirement_depth = _ollama_server_retirement_depth - 1
	if not ok then Logger.error(LOG, "Owned Ollama server retirement failed: %s.", tostring(settled)) end
	return ok == true and settled == true
end

--- Retires the owned daemon for the root reload/quit teardown. Where
--- `stop_owned_server` only refuses while the daemon exits after its stdin EOF,
--- this awaits the exact native retirement of the retained task, then retries.
--- @param on_settled function Called once with (settled, detail) when pending.
--- @return boolean accepted
--- @return string state "settled" when already retired, else "pending".
function M.retire_owned_server(on_settled)
	if type(on_settled) ~= "function" then
		Logger.error(LOG, "Owned Ollama retirement refused: settlement callback is not callable.")
		return false, "refused"
	end
	if M.stop_owned_server() == true then return true, "settled" end
	local task = _ollama_serve_task or _ollama_ambiguous_task
	if type(task) ~= "table" or type(task.onSettled) ~= "function" then
		Logger.error(LOG, "Owned Ollama retirement refused: no retained daemon task can report its exit.")
		return false, "refused"
	end
	local fired = false
	local registered_ok, registered = pcall(task.onSettled, function()
		if fired then return end
		fired = true
		-- The task's own completion observer has released its slot by now
		local retried_ok, retired = pcall(M.stop_owned_server)
		local settled = retried_ok and retired == true
		if not settled then
			Logger.error(LOG, "Owned Ollama daemon exited but its retirement did not settle: %s.",
				tostring(retired))
		end
		on_settled(settled, settled and "owned Ollama daemon retired" or "owned Ollama retirement refused")
	end)
	if not registered_ok or registered ~= true then
		Logger.error(LOG, "Owned Ollama retirement refused: the daemon task refused its exit observer.")
		return false, "refused"
	end
	return true, "pending"
end

--- Quiesces one in-flight warmup while retaining its exact pre-pause intent.
--- @return boolean settled
function M.pause_warmup()
	if _warmup_explicitly_stopped == true then
		_warmup_resume_pending = false
	elseif _warmup_resume_pending ~= true then
		local active = _warmup_active == true
		if not active and type(_warmup_client.isActive) == "function" then
			local ok, value = xpcall(_warmup_client.isActive, debug.traceback)
			active = ok == true and value == true
		end
		_warmup_resume_pending = active
	end
	if _ollama_start_resume_pending ~= true then
		_ollama_start_resume_pending = _ollama_starting == true
			or has_pending_ollama_start_owner()
	end
	_ollama_start_pause_fenced = true
	_ollama_start_pause_in_progress = true
	local daemon_settled = quiesce_ollama_start()
	local warmup_settled = quiesce_warmup()
	_ollama_start_pause_in_progress = false
	return daemon_settled and warmup_settled
end

-- curl --max-time ceiling for streaming requests, the shared local Ollama
-- budget (NET-003). The payload temp file's safety-net removal waits past it,
-- so the file is never deleted while curl is still reading it. Read when a
-- request starts, so loading this module reads no timing.
local STREAM_TMPFILE_CLEANUP_MARGIN_SEC = 10

--- @return number seconds
local function stream_max_time_sec() return require("core.timing.engine.timings").sec("llm", "ollama_request_timeout_ms") end

-- Ensure Ollama daemon is running — fully async to avoid blocking the Cocoa
-- run loop. Previous implementation used synchronous hs.execute + usleep which
-- permanently corrupted the CFRunLoop and killed timers/menubar/eventtaps.
-- @return boolean accepted True when a daemon is running or one launch attempt
-- was committed to native async ownership.
local function ensure_ollama_running(options)
	if _ollama_server_retirement_depth > 0 then return false end
	if _ollama_ambiguous_task ~= nil then _ollama_start_cleanup_pending = true end
	if _ollama_start_cleanup_pending == true
		and settle_ollama_start_cleanup() ~= true then
		Logger.error(LOG, "Ollama startup cleanup remains unsettled; sibling launch fenced.")
		return false
	end
	if _ollama_started then
		if options ~= nil then
			if register_ollama_start_transaction(options, _ollama_start_generation) ~= true then
				return false
			end
			settle_ollama_start_transaction(_ollama_start_generation, true, "already running")
		end
		return true
	end
	if _ollama_start_pause_fenced == true then
		_ollama_start_resume_pending = true
		if options ~= nil then
			if register_ollama_start_transaction(options, _ollama_start_generation) ~= true then
				return false
			end
			settle_ollama_start_transaction(_ollama_start_generation, false, "startup paused")
		end
		return true
	end
	local paused, _, pause_state_ok = read_script_pause_state()
	if pause_state_ok == true and paused == true then
		_ollama_start_resume_pending = true
		if options ~= nil then
			if register_ollama_start_transaction(options, _ollama_start_generation) ~= true then
				return false
			end
			settle_ollama_start_transaction(_ollama_start_generation, false, "startup paused")
		end
		return true
	end
	if _ollama_starting then
		return register_ollama_start_transaction(options, _ollama_start_generation)
	end

	_ollama_start_generation = _ollama_start_generation + 1
	local my_generation = _ollama_start_generation
	_ollama_starting = true
	if register_ollama_start_transaction(options, my_generation) ~= true then
		_ollama_starting = false
		return false
	end

	local function fail_start(stage, result, ambiguous_task)
		if my_generation ~= _ollama_start_generation then
			settle_ollama_start_transaction(my_generation, false, "startup superseded")
			if ambiguous_task ~= nil
				and _ollama_serve_task == ambiguous_task then
				_ollama_start_cleanup_pending = true
			end
			if _ollama_start_acquisition_depth == 0
				and _ollama_start_cleanup_pending == true
				and settle_ollama_start_cleanup() == true then
				recover_ollama_start_after_settlement()
			end
			return false
		end
		if ambiguous_task then
			if _ollama_serve_task == ambiguous_task then _ollama_serve_task = nil end
			_ollama_ambiguous_task = ambiguous_task
		end
		_ollama_starting = false
		if has_pending_ollama_start_owner() then
			_ollama_start_cleanup_pending = true
			if settle_ollama_start_cleanup() ~= true then
				Logger.error(LOG, "Ollama %s left unsettled native ownership; retry fenced.",
					tostring(stage))
			end
		else
			_ollama_start_cleanup_pending = false
		end
		if stage == "runtime authority superseded" then
			Logger.debug(LOG, "Ollama startup stopped at a superseded runtime boundary.")
		else
			Logger.error(LOG, "Ollama %s did not commit (result: %s); launch remains retryable.",
				tostring(stage), tostring(result))
		end
		settle_ollama_start_transaction(my_generation, false, tostring(stage))
		return false
	end

	-- Classification precedes acquisition. An installed stock daemon remains a
	-- client endpoint; its source label never grants stop or launch authority.
	local resolved_ok, ollama_bin, binary_err, source_kind = xpcall(OllamaBinary.resolve, debug.traceback)
	if not resolved_ok or not ollama_bin then
		return fail_start("server executable resolution", binary_err)
	end
	if RuntimeChoice.classify(source_kind) ~= "native" then
		return fail_start(Errors.OLLAMA_EXTERNAL_RUNTIME_MANUAL, false)
	end
	if my_generation ~= _ollama_start_generation or not _ollama_starting
		or ollama_start_authorized(my_generation) ~= true then
		return fail_start("runtime authority superseded", false)
	end
	local nonce_ok, uuid = pcall(function() return hs.host.uuid() end)
	if not nonce_ok or type(uuid) ~= "string"
		or not uuid:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") then
		return fail_start("caller nonce unavailable", false)
	end
	local nonce = uuid:gsub("%-", ""):lower()
	local launch_cmd, command_err = OllamaServerCommand.build(
		ollama_bin, Logger.today_log_path(), resolve_ollama_port(), source_kind, nonce)
	if not launch_cmd then return fail_start("server command creation", command_err) end

	local serve_handle
	local function claims_exact()
		return serve_handle ~= nil and (_ollama_serve_task == serve_handle
			or _ollama_ambiguous_task == serve_handle)
	end
	local function joined_completion(handle)
		-- A stale business generation still retires its original exact custody.
		if handle ~= serve_handle or not claims_exact() or handle.isSettled() ~= true then return end
		if _ollama_serve_task == handle then _ollama_serve_task = nil end
		if _ollama_ambiguous_task == handle then _ollama_ambiguous_task = nil end
		if my_generation ~= _ollama_start_generation then
			recover_ollama_start_after_settlement()
			return
		end
		if _ollama_started ~= true or _ollama_starting == true then
			fail_start(Errors.OLLAMA_SERVER_EXITED_BEFORE_PUBLICATION, false)
			return
		end
		_ollama_started = false
		_ollama_starting = false
		M.reset_ready()
		_warmup_active = false
		delegate_daemon_exit_recovery()
	end
	local function ready_observation(handle)
		if handle ~= serve_handle or _ollama_serve_task ~= handle then return end
		if my_generation ~= _ollama_start_generation or not _ollama_starting
			or _ollama_start_pause_fenced == true then
			fail_start("runtime authority superseded", false, handle)
			return
		end
		local transaction = _ollama_start_transaction
		local authorized = ollama_start_authorized(my_generation)
		-- Authority can synchronously pause or retire this exact original owner.
		-- Refence only local custody before publishing the READY observation.
		if handle ~= serve_handle or _ollama_serve_task ~= handle then return end
		if my_generation ~= _ollama_start_generation or not _ollama_starting
			or _ollama_start_pause_fenced == true or _ollama_start_transaction ~= transaction
			or authorized ~= true then
			fail_start("runtime authority superseded", false, handle)
			return
		end
		_ollama_started = true
		_ollama_starting = false
		settle_ollama_start_transaction(my_generation, true, "daemon published")
	end
	_ollama_start_acquisition_depth = _ollama_start_acquisition_depth + 1
	local prepare_ok, prepared, prepare_err, partial = xpcall(function()
		return ManagedDaemon.prepare(launch_cmd, nonce, {
			on_ready = ready_observation,
			on_done = joined_completion,
			on_debt = function(handle)
				if handle == serve_handle and claims_exact() then
					fail_start("native lifecycle receipt unsettled", false, handle)
				end
			end,
		})
	end, debug.traceback)
	_ollama_start_acquisition_depth = _ollama_start_acquisition_depth - 1
	if not prepare_ok or type(prepared) ~= "table" then
		if type(partial) == "table" then _ollama_ambiguous_task = partial end
		return fail_start("server task preparation", prepare_err or prepared)
	end
	serve_handle = prepared
	_ollama_serve_task = serve_handle
	serve_handle.onSettled(function() joined_completion(serve_handle) end)
	local transaction = _ollama_start_transaction
	if transaction and transaction.generation == my_generation and transaction.on_acquired then
		local acquired_ok, accepted = pcall(transaction.on_acquired, serve_handle)
		if not acquired_ok or accepted ~= true then
			return fail_start("server task acquisition refused", false, serve_handle)
		end
	end
	if my_generation ~= _ollama_start_generation or not _ollama_starting
		or _ollama_start_pause_fenced == true or ollama_start_authorized(my_generation) ~= true then
		return fail_start("server task creation superseded", false, serve_handle)
	end
	_ollama_start_acquisition_depth = _ollama_start_acquisition_depth + 1
	local start_ok, started = xpcall(serve_handle.start, debug.traceback)
	_ollama_start_acquisition_depth = _ollama_start_acquisition_depth - 1
	if not start_ok or started ~= true then
		return fail_start("server task start", started,
			serve_handle.isSettled() ~= true and serve_handle or nil)
	end
	if claims_exact() and (my_generation ~= _ollama_start_generation
		or _ollama_start_pause_fenced == true or ollama_start_authorized(my_generation) ~= true) then
		return fail_start("server task start superseded", false, serve_handle)
	end
	-- Acceptance retains the foreground owner. Only the fixed READY callback
	-- above publishes business readiness; the start return cannot do so.
	return true
end

--- Reports exact startup admission without retrying or starting a service.
--- An acknowledged published daemon is stable ownership, not cleanup debt.
--- @return boolean idle
function M.startup_idle()
	return _ollama_start_acquisition_depth == 0 and _ollama_server_retirement_depth == 0
		and _ollama_starting ~= true
		and _ollama_start_transaction == nil and _ollama_start_cleanup_pending ~= true
		and _ollama_start_resume_pending ~= true and not has_pending_ollama_start_owner()
end

--- Reports migration admission without cancelling any current operation.
--- Every original HTTP, stream, resume and daemon owner must already be idle.
--- @return boolean idle
function M.migration_idle()
	if _warmup_acquisition_depth > 0 or M.startup_idle() ~= true or _ollama_serve_task ~= nil or _ollama_started == true
		or _active_stream_task ~= nil or next(_candidate_tasks) ~= nil or _warmup_active == true
		or _warmup_resume_pending == true or _warmup_resume_timer ~= nil
		or next(_warmup_resume_observers) ~= nil or _warmup_client_recovery_token ~= nil then return false end
	local clients = { _infer_client, _check_client, _warmup_client, _vision_client, _listing_client }
	for _, client in pairs(_candidate_clients) do clients[#clients + 1] = client end
	for _, client in ipairs(clients) do
		local getter = client.isSettled
		if type(getter) ~= "function" then return false end
		local ok, settled = pcall(getter)
		if not ok or settled ~= true then return false end
	end
	-- An external predicate can reenter a caller. Recheck local retained slots
	-- after observing all original client settlement ports.
	return _warmup_acquisition_depth == 0 and M.startup_idle() == true and _ollama_serve_task == nil and _ollama_started ~= true
		and _active_stream_task == nil and next(_candidate_tasks) == nil and _warmup_active ~= true
		and _warmup_resume_pending ~= true and _warmup_resume_timer == nil
		and next(_warmup_resume_observers) == nil and _warmup_client_recovery_token == nil
end

--- Ensures the Ollama daemon is running.
--- Must be called by the LLM orchestrator only when the effective backend is
--- Ollama — calling it unconditionally at require-time launches Ollama even for
--- MLX or API users who never selected it.
--- @param options table|nil Optional supervised transaction callbacks.
--- @return boolean accepted True when native ownership or terminal settlement committed.
function M.ensure_running(options)
	local ok, result = xpcall(ensure_ollama_running, debug.traceback, options)
	if not ok or result ~= true then
		Logger.error(LOG, "ensure_running() did not commit: %s", tostring(result))
		return false
	end
	return true
end

--- Sends a minimal 1-token inference to load model weights into GPU memory.
--- Called once after the model is configured; subsequent real requests then
--- skip the cold-start penalty (typically 1–3 s for a 2B model on Apple Silicon).
--- @param model_name string The Ollama model identifier to pre-load.
--- @param on_acquired function|nil Internal exact POST-acquisition callback.
function M.warmup(model_name, on_acquired)
	local acquisition_reported = false
	local function report_acquisition(committed)
		if acquisition_reported then return end
		acquisition_reported = true
		if type(on_acquired) ~= "function" then return end
		local ok, err = xpcall(function() on_acquired(committed == true) end, debug.traceback)
		if not ok then Logger.error(LOG, "Ollama warmup acquisition callback raised: %s.", tostring(err)) end
	end
	if type(model_name) ~= "string" or model_name == "" then
		report_acquisition(false)
		return false, false
	end
	if _warmup_acquisition_depth > 0 then
		Logger.error(LOG, "Warmup acquisition refused while the original transaction remains on-stack.")
		report_acquisition(false)
		return false, false
	end
	local entry_generation, previous_request = _warmup_gen, _warmup_request
	local service_current = M.capture_service_owner()
	local origin = M.get_base_url()
	local function entry_current()
		return entry_generation == _warmup_gen and previous_request == _warmup_request
			and service_current()
	end
	if not entry_current() then report_acquisition(false); return false, false end
	local function entry_origin_current()
		if not entry_current() then return false end
		local current_origin = M.get_base_url()
		return entry_current() and current_origin == origin
	end
	-- Reuse is an ordinary pending observation, never a fresh resume acquisition.
	if type(on_acquired) ~= "function" and type(previous_request) == "table"
		and previous_request.committed == true and _warmup_active == true
		and previous_request.model == model_name and previous_request.origin == origin
		and previous_request.generation == entry_generation and previous_request.service_current()
		and _warmup_client.isActive() == true then
		local observed_origin = M.get_base_url()
		if not entry_current() then report_acquisition(false); return false, false end
		if observed_origin == origin and previous_request.service_current() then
			Logger.debug(LOG, "Warmup retry retains the pending request for '%s'.", model_name)
			if not entry_origin_current() or _warmup_active ~= true
				or _warmup_client.isActive() ~= true then return false, false end
			return true, false
		end
	end
	if not entry_current() then report_acquisition(false); return false, false end
	_warmup_explicitly_stopped = false
	_warmup_last_model = model_name
	Logger.debug(LOG, "Warming up model '%s'…", model_name)
	local encoded, enc_err = JsonCodec.encode({
		model = model_name,
		messages = { { role = "user", content = " " } },
		stream = false,
		-- Its one token must not open a reasoning block
		think = ollama_think(model_name),
		keep_alive = ApiCommon.OLLAMA_KEEP_ALIVE,
		options = { num_predict = 1, temperature = 0 },
	})
	if not encoded then
		report_acquisition(false)
		Logger.error(LOG, "warmup: encode failed — %s", tostring(enc_err))
		return false, false
	end
	local observed_origin = M.get_base_url()
	if not entry_current() or observed_origin ~= origin then report_acquisition(false); return false, false end
	local my_warmup_gen = entry_generation
	local request = { model = model_name, origin = origin, generation = my_warmup_gen,
		service_current = service_current, committed = false }
	_warmup_request = request
	_warmup_active = true
	_warmup_acquisition_depth = _warmup_acquisition_depth + 1
	local function request_owner_current()
		return _warmup_request == request and my_warmup_gen == _warmup_gen and service_current()
	end
	local function request_current()
		if not request_owner_current() then return false end
		local current_origin = M.get_base_url()
		return request_owner_current() and current_origin == origin
	end
	local function retire_request()
		if _warmup_request ~= request then return false end
		local settled = _warmup_client.cancel()
		if settled == true and _warmup_request == request then
			_warmup_active = false
			_warmup_request = nil
			return true
		end
		Logger.error(LOG, "Withdrawn warmup retains its original HTTP cleanup debt.")
		return false
	end
	local acquisition_ok, accepted_or_err = xpcall(function()
		local dispatch_committed = false
		local pending_response = nil
		local posted = _warmup_client.post(
			origin .. "/api/chat",
			{ ["Content-Type"] = "application/json" },
			encoded,
			function(response)
				local function apply_response()
					if not request_current() then
						Logger.debug(LOG, "Discarding withdrawn Ollama warmup response.")
						return
					end
					local response_origin = M.get_base_url()
					if not request_current() then return end
					_warmup_active = false
					if origin ~= response_origin then
						Logger.debug(LOG, "Discarding Ollama warmup response from a superseded endpoint.")
						return
					end
					if response.status == 200 then
						local became_ready = _is_ready ~= true
						_is_ready = true
						_ready_origin = origin
						Logger.info(LOG, "Model '%s' warmed up — GPU cache ready.", model_name)
						if became_ready and request_current() then
							Notifications.notify(i18n.get("llm.server_ready_title"), i18n.get("llm.server_ollama_ready_body"), "success")
						end
					else
						_is_ready = false
						Logger.debug(LOG, "Warmup request returned %s — model may not be loaded yet.", tostring(response.status))
					end
				end
				if dispatch_committed ~= true then pending_response = apply_response; return end
				apply_response()
			end)
		if posted ~= true then
			Logger.error(LOG, "Ollama warmup POST acquisition failed: %s.", tostring(posted))
			return false
		end
		if not request_current() then return false end
		request.committed = true
		dispatch_committed = true
		if pending_response ~= nil then pending_response() end
		-- Synchronous completion can notify observers which revoke this request.
		return request_current()
	end, debug.traceback)
	local accepted = acquisition_ok == true and accepted_or_err == true
	local cleanup_ok, cleanup_error = true, nil
	if not accepted then
		cleanup_ok, cleanup_error = xpcall(retire_request, debug.traceback)
	end
	_warmup_acquisition_depth = _warmup_acquisition_depth - 1
	if not acquisition_ok then Logger.error(LOG, "Ollama warmup acquisition failed: %s.", tostring(accepted_or_err)) end
	if not cleanup_ok then Logger.error(LOG, "Ollama warmup rollback failed: %s.", tostring(cleanup_error)) end
	-- Recovery observers may synchronously acquire another POST only after the
	-- old frame and its exact rollback have released their acquisition fence.
	report_acquisition(accepted)
	return accepted, accepted
end


--- Restarts only the exact warmup that pause_warmup() invalidated.
--- @return boolean committed
function M.resume_warmup()
	if _ollama_start_acquisition_depth > 0 or _warmup_acquisition_depth > 0 then return false end
	local timer_settled = cancel_warmup_resume_timer() == true
	local ok_cancel, cancel_result = xpcall(function()
		return _warmup_client.cancel()
	end, debug.traceback)
	local daemon_settled = settle_ollama_start_cleanup()
	if not timer_settled or not ok_cancel or cancel_result ~= true
		or daemon_settled ~= true then
		Logger.error(LOG, "Ollama warmup resume is waiting for prior cancellation: %s.",
			tostring(cancel_result))
		return false
	end
	if not has_ollama_resume_intent() then
		_warmup_resume_pending = false
		_ollama_start_pause_fenced = false
		return true
	end
	local paused, epoch, state_ok = read_script_pause_state()
	if state_ok ~= true then return false end
	if paused == true then return stage_warmup_resume(epoch) end
	return begin_warmup_resume_activation(epoch, true)
end

--- Returns true only when the original ShellRunner handle has physically settled.
--- @param task table Exact streaming task handle.
--- @return boolean settled
local function stream_task_is_settled(task)
	local ok, settled = xpcall(function() return task.isSettled() end, debug.traceback)
	return ok == true and settled == true
end

--- Terminates one owned stream task and reports its exact settlement.
--- @param task table Exact streaming task handle.
--- @return boolean settled True once the task physically settled.
--- @return any detail The refused result or state, for the log.
local function terminate_stream_task(task)
	local ok, result, state = xpcall(function() return task.terminate() end, debug.traceback)
	if not ok or result ~= true or state ~= "settled" or not stream_task_is_settled(task) then
		return false, state or result
	end
	return true
end

--- Terminates every in-flight streaming task: the one of a sequential request,
--- or each candidate's of a request sent at once, so the server stops every
--- sequence. Every non-streamed candidate's HTTP request is revoked as well.
--- Called when a newer request supersedes the current one, and on every reset.
--- @return boolean committed True when no stream or candidate request remains owned.
function M.cancel_streaming()
	-- Bump generation so any stale on_done from a terminated stream becomes a no-op
	_stream_generation = _stream_generation + 1
	local committed = true
	if _active_stream_task then
		local task = _active_stream_task
		local settled, detail = terminate_stream_task(task)
		-- An exact completion may revoke the slot inside terminate(), even when
		-- the native call subsequently throws. An accepted signal alone cannot.
		if _active_stream_task ~= task then
			if _active_stream_task ~= nil then committed = false end
		elseif not settled then
			Logger.error(LOG, "Active Ollama stream cancellation remains unsettled; retained for retry: %s",
				tostring(detail))
			committed = false
		else
			_active_stream_task = nil
			Logger.debug(LOG, "Active Ollama stream cancelled.")
		end
	end
	-- A completion may release a candidate while another is terminated: walk a snapshot.
	local candidates = {}
	for task in pairs(_candidate_tasks) do candidates[#candidates + 1] = task end
	for _, task in ipairs(candidates) do
		if _candidate_tasks[task] then
			local settled, detail = terminate_stream_task(task)
			if _candidate_tasks[task] then
				if settled then
					_candidate_tasks[task] = nil
				else
					Logger.error(LOG, "Ollama candidate stream cancellation remains unsettled; retained for retry: %s",
						tostring(detail))
					committed = false
				end
			end
		end
	end
	if #candidates > 0 then
		Logger.debug(LOG, "%d Ollama candidate stream(s) cancelled.", #candidates)
	end
	for slot, client in pairs(_candidate_clients) do
		if client.isActive() then
			-- A taskless request is revoked at once; its native answer is fenced
			-- by the owner's generation ("pending" settlement, as for the remote backend).
			local ok, settled, detail = xpcall(client.cancel, debug.traceback)
			if not ok or (settled ~= true and detail ~= "pending") then
				Logger.error(LOG, "Ollama candidate %d request cancellation refused: %s", slot, tostring(settled))
				committed = false
			end
		end
	end
	return committed
end

--- Returns the HTTP owner of one candidate slot, created on first use.
--- @param slot number 1-based candidate slot.
--- @return table client
local function candidate_client(slot)
	local client = _candidate_clients[slot]
	if client == nil then
		client = HttpClientAdapter.new()
		_candidate_clients[slot] = client
	end
	return client
end





-- ===================================
-- ===================================
-- ======= 1/ Model Heuristics =======
-- ===================================
-- ===================================

--- Determines if a model is categorized as a thinking model based on its name.
--- @param name string The model name to evaluate.
--- @return boolean True if it is a thinking model, false otherwise.
local function is_thinking_model(name)
	if type(name) ~= "string" then return false end
	name = name:lower()
	if name:match("qwen3") or name:match("deepseek") or name:match("%-r1") or name:match(":r1") or name:match("think") then return true end
	return false
end
M.is_thinking_model = is_thinking_model

--- Asynchronously checks if a specific model is available in the local Ollama instance.
--- @param model_name string The name of the model to check.
--- @param on_available function Callback executed if the model is found.
--- @param on_missing function Callback executed if the model is missing or API is unreachable.
function M.check_availability(model_name, on_available, on_missing)
	if type(model_name) ~= "string" then return end
	Logger.debug(LOG, "Checking Ollama server availability…")
	
	_check_client.get(M.get_base_url() .. "/api/tags", {}, function(r)
		if r.status ~= 200 then
			Logger.warn(LOG, "Ollama server is unreachable.")
			if type(on_missing) == "function" then ApiCommon.protected_call(on_missing, "on_missing", true) end
			return
		end
		local body = r.body
		local tags, _ = JsonCodec.decode(body)
		if type(tags) == "table" and type(tags.models) == "table" then
			local found = false
			for _, m in ipairs(tags.models) do
				if type(m.name) == "string" and m.name:find(model_name, 1, true) then
					found = true
					break
				end
			end
			
			if found then
				Logger.info(LOG, "Ollama server and model are available.")
				if type(on_available) == "function" then ApiCommon.protected_call(on_available, "on_available") end
			else
				Logger.warn(LOG, "Ollama model is missing.")
				if type(on_missing) == "function" then ApiCommon.protected_call(on_missing, "on_missing", false) end
			end
		else
			Logger.error(LOG, "Failed to parse Ollama tags response.")
			if type(on_missing) == "function" then ApiCommon.protected_call(on_missing, "on_missing", false) end
		end
	end)
end





-- The failure reason of a request whose model the local server does not hold
M.MODEL_MISSING = LocalModelPolicy.MODEL_MISSING

-- Longest server error text a log line carries
local MAX_LOGGED_SERVER_ERROR = 300

-- The newest acknowledged /api/tags receipt owns its canonical endpoint,
-- acquisition epoch and normalized model names. Separate menu/request HTTP
-- owners cannot publish an older inventory over a newer or forgotten receipt.
local _listed_models = nil
local _model_listing_epoch = 0
local _menu_listing = nil
-- Consecutive failed model-list reads of the current outage.
local _listing_failures = 0
-- Chat and vision share one HTTP owner; an inventory refresh has a different one.
local _prebuilt_request_epoch = 0

--- Normalizes a model name as the local server matches it: case-insensitive,
--- with its implicit ":latest" tag written out.
--- @param name any
--- @return string|nil normalized nil for anything but a non-empty string.
local normalize_model_name = LocalModelPolicy.normalize
M.normalize_model_name = normalize_model_name

--- Reads the error a failed answer of the local server carries: its JSON
--- "error" (Ollama's errors name the model or the fault, never the request's
--- text), else the start of its body, else the transport's error.
--- @param r table The HTTP result.
--- @return string text
local function server_error_text(r)
	local body = type(r.body) == "string" and r.body or ""
	if body:match("^%s*{") then
		local decoded = JsonCodec.decode(body)
		if type(decoded) == "table" and type(decoded.error) == "string" and decoded.error ~= "" then
			return decoded.error:sub(1, MAX_LOGGED_SERVER_ERROR)
		end
	end
	if body ~= "" then return body:sub(1, MAX_LOGGED_SERVER_ERROR) end
	local transport = tostring(r.error or "")
	return transport ~= "" and transport or "no body"
end

--- Reads the model a "model not found" answer names: Ollama answers
--- 404 {"error":"model 'X' not found"} (chat handler) or
--- {"error":"model \"X\" not found, try pulling it first"} (scheduler).
--- @param status any The HTTP status.
--- @param error_text string What server_error_text read.
--- @return string|nil model nil for any other failure.
local missing_model_of = LocalModelPolicy.missing_model

--- Checks original daemon custody around an opaque endpoint read.
--- @param origin string Captured endpoint.
--- @param service_current function Exact original daemon predicate.
--- @return boolean current
local function source_current(origin, service_current)
	if package.loaded["ai.engine.api.ollama"] ~= M or type(service_current) ~= "function" then return false end
	local ok, current = pcall(service_current)
	if not ok or current ~= true then return false end
	local origin_ok, observed_origin = pcall(M.get_base_url)
	local still_ok, still_current = pcall(service_current)
	return origin_ok and observed_origin == origin and still_ok and still_current == true
		and package.loaded["ai.engine.api.ollama"] == M
end

--- Whether this inventory still describes the canonical current endpoint.
--- @param receipt table|nil Captured inventory acquisition.
--- @return boolean
local function listing_current(receipt)
	return type(receipt) == "table" and receipt.epoch == _model_listing_epoch
		and source_current(receipt.origin, receipt.service_current)
		and receipt.epoch == _model_listing_epoch
end

--- Asks the local server which models it holds and records the answer.
--- @param client table The HTTP client to ask with: the request's own, so a
---        newer request supersedes the listing as it supersedes the request.
--- @param on_done function Receives the listed names, or nil and a reason.
--- @param origin string|nil Canonical endpoint captured by the originating request.
--- @param service_current function|nil Original request's retained daemon predicate.
local function list_models(client, on_done, origin, service_current)
	local callback = on_done
	local delivered = false
	on_done = function(...)
		if delivered then return end
		delivered = true
		return callback(...)
	end
	local original_service = service_current or M.capture_service_owner()
	_model_listing_epoch = _model_listing_epoch + 1
	local epoch = _model_listing_epoch
	local receipt = { origin = origin or M.get_base_url(), epoch = epoch,
		service_current = original_service }
	if not listing_current(receipt) then return on_done(nil, "model_list_unavailable") end
	local dispatched = client.get(receipt.origin .. "/api/tags", {}, function(r)
		Logger.pcall(LOG, function()
			if not listing_current(receipt) then
				on_done(nil, "model_list_unavailable")
				return
			end
			if r.status ~= 200 then
				local server_error = server_error_text(r)
				if not listing_current(receipt) then return on_done(nil, "model_list_unavailable") end
				-- One line per outage: every poll while the daemon is down used to log
				-- the same error (field log 2026-10-30 17:37: 20 lines in 38 s).
				_listing_failures = _listing_failures + 1
				if _listing_failures == 1 then
					Logger.error(LOG, "The local server's model list is unavailable: HTTP %s (%s).",
						tostring(r.status), server_error)
				else
					Logger.debug(LOG, "The local server's model list is still unavailable (read %d): HTTP %s.",
						_listing_failures, tostring(r.status))
				end
				if not listing_current(receipt) then return on_done(nil, "model_list_unavailable") end
				on_done(nil, "http_" .. tostring(r.status or "unknown"))
				return
			end
			-- A decoded Lua table cannot distinguish an empty JSON object from
			-- an array. The shared lossless receipt keeps unknown inventories
			-- separate from a proved empty installation list on every driver.
			local names, reason = LocalModelPolicy.list_receipt({ ok = true, status = r.status, body = r.body })
			if not listing_current(receipt) then return on_done(nil, "model_list_unavailable") end
			if names == nil then
				Logger.error(LOG, "The local server's model list is unreadable (%d byte(s)).", #(r.body or ""))
				if not listing_current(receipt) then return on_done(nil, "model_list_unavailable") end
				on_done(nil, reason)
				return
			end
			-- Parsing may call a reentrant dependency. Publish only the exact
			-- originating endpoint and newest joint inventory acquisition.
			if not listing_current(receipt) then
				on_done(nil, "model_list_unavailable")
				return
			end
			receipt.models = names
			_listed_models = receipt
			if _listing_failures > 0 then
				Logger.info(LOG, "The local server's model list is available again after %d failed read(s).",
					_listing_failures)
				_listing_failures = 0
			end
			Logger.debug(LOG, "The local server returned a readable model list.")
			if _listed_models ~= receipt or not listing_current(receipt) or _listed_models ~= receipt then
				on_done(nil, "model_list_unavailable")
				return
			end
			on_done(names, nil, receipt)
		end)
	end)
	-- A superseded admission can return false without a native callback.
	if dispatched == false and not delivered then on_done(nil, "model_list_unavailable") end
	return receipt
end

--- Completes all waiters of one exact menu-inventory request once.
local function finish_menu_listing(group, names, reason)
	if group.settled then return end
	group.settled = true
	if _menu_listing == group then _menu_listing = nil end
	for _, callback in ipairs(group.waiters) do
		if names == nil then
			ApiCommon.protected_call(callback, "inventory waiter", nil, reason)
		elseif listing_current(group.receipt) then
			ApiCommon.protected_call(callback, "inventory waiter", names, reason)
		else
			ApiCommon.protected_call(callback, "inventory waiter", nil, "model_list_unavailable")
		end
	end
end

--- Shares one still-current inventory request between menu owners.
local function menu_list_models(client, on_done)
	local group = _menu_listing
	if group and group.receipt and listing_current(group.receipt) then
		group.waiters[#group.waiters + 1] = on_done
		return
	end
	if group then
		finish_menu_listing(group, nil, "model_list_unavailable")
		-- A notified owner may have started a newer request; join that owner.
		if _menu_listing then return menu_list_models(client, on_done) end
	end
	group = { waiters = { on_done }, settled = false }
	_menu_listing = group
	local ok, receipt_or_err = pcall(function()
		return list_models(client, function(names, reason, receipt)
			if receipt then group.receipt = receipt end
			finish_menu_listing(group, names, reason)
		end)
	end)
	if not ok then
		Logger.error(LOG, "Menu inventory acquisition failed.")
		finish_menu_listing(group, nil, "model_list_unavailable")
		return
	end
	if not group.settled then group.receipt = receipt_or_err end
end

--- Tells whether the local server holds a model, as its last listing said.
--- @param model string The model name.
--- @return boolean|nil installed nil while no listing succeeded.
function M.local_model_installed(model)
	local receipt = _listed_models
	local name = normalize_model_name(model)
	if name == nil or not listing_current(receipt) or _listed_models ~= receipt then return nil end
	return receipt.models[name] == true
end

--- Lists the local server's models again, for the menus.
--- @param on_done function|nil Receives true once listed, or false and a reason.
function M.refresh_local_models(on_done)
	menu_list_models(_listing_client, function(names, reason)
		if type(on_done) == "function" then ApiCommon.protected_call(on_done, "on_done", names ~= nil, reason) end
	end)
end

--- Asks the local server whether it holds a model.
--- @param model string The model name.
--- @param on_result function Receives true or false, or nil and a reason when
---        the server could not tell.
function M.verify_local_model(model, on_result)
	if normalize_model_name(model) == nil or type(on_result) ~= "function" then
		error("api_ollama.verify_local_model: a model name and on_result are required")
	end
	menu_list_models(_listing_client, function(names, reason)
		if names == nil then return ApiCommon.protected_call(on_result, "on_result", nil, reason) end
		ApiCommon.protected_call(on_result, "on_result", names[normalize_model_name(model)] == true)
	end)
end

--- Forgets the last listing: a download or a removal changed what the server holds.
function M.forget_local_models()
	_model_listing_epoch = _model_listing_epoch + 1
	_listed_models = nil
end





-- ======================================
-- ======================================
-- ======= 2/ Core Request Engine =======
-- ======================================
-- ======================================

-- Stop sequences must come from inference.json via ApiCommon, with a defensive
-- fallback to empty lists if the common module is unavailable in a test harness.
-- This avoids hardcoding legacy literals here while preserving module load safety.
local function get_stop_sequences(variant)
	if type(ApiCommon.get_stop_sequences) == "function" then
		local ok, seq = pcall(ApiCommon.get_stop_sequences, variant)
		if ok and type(seq) == "table" then return seq end
	end
	return {}
end

local STOP_BATCH = get_stop_sequences("batch")
local STOP_LINE  = get_stop_sequences("line")

--- Builds the options payload for the Ollama API (optimized for speed).
--- @param temperature number The creativity parameter.
--- @param num_predict_tokens number Max tokens to predict.
--- @param model_name string Name of the target model.
--- @param is_batch boolean Whether this request is a batch prompt expecting multiple outputs.
--- @param line_mode boolean Line mode flag.
--- @return table The options configuration table.
local function build_options(temperature, num_predict_tokens, model_name, is_batch, line_mode)
    local opts = {
        temperature = tonumber(temperature) or ApiCommon.DEFAULT_TEMPERATURE,
        num_predict = tonumber(num_predict_tokens),
        stop        = (line_mode and not is_batch) and STOP_LINE or STOP_BATCH,
    }
    
    opts.thinking_budget = 0
    
    return opts
end

--- Resolves the system prompt template and builds the Ollama messages array.
--- Shared by post_and_parse and post_and_parse_streaming to avoid duplication.
--- @param system_prompt string|nil Raw prompt template.
--- @param full_text string Full context string.
--- @param tail_text string Tail context string.
--- @param num_predictions number Substituted for {n} in the prompt.
--- @param is_batch boolean Whether this is a batch request.
--- @return table messages, boolean line_mode, string user_prompt_preview
local function build_request_context(system_prompt, full_text, tail_text, num_predictions, is_batch)
	local final_sys = system_prompt
	if type(final_sys) == "string" then
		final_sys = final_sys:gsub("%{n%}", text_utils.escape_gsub_replacement(tostring(num_predictions)))
	end
	local user_prompt = ""
	if type(final_sys) == "string" and final_sys:find("PREFIX") and final_sys:find("TAIL") then
		user_prompt = string.format("PREFIX: \"%s\"\nTAIL: \"%s\"", full_text or "", tail_text or "")
	else
		local context_str = type(full_text) == "string" and full_text or ""
		-- The instructions keep an empty {context} and the typed text is the user
		-- turn, last in the prompt, so the server's prompt cache keeps them.
		if type(final_sys) == "string" and final_sys:find("{context}", 1, true) then
			final_sys = final_sys:gsub("%{context%}", "")
		end
		user_prompt = context_str
	end
	local is_advanced = type(final_sys) == "string" and (
		final_sys:find("TAIL_CORRECTED", 1, true) or final_sys:find("NEXT_WORDS", 1, true)
	)
	local line_mode = (not is_batch) and (not is_advanced)
	local messages  = {}
	if final_sys and final_sys ~= "" then
		table.insert(messages, { role = "system", content = final_sys })
	end
	table.insert(messages, { role = "user", content = user_prompt })
	return messages, line_mode, user_prompt
end

--- Posts data to the local LLM and parses the response (non-streaming path).
--- @param model_name string The LLM model name.
--- @param system_prompt string The resolved instructions.
--- @param full_text string The complete preceding document text.
--- @param tail_text string The immediate trailing text.
--- @param temperature number Model temperature.
--- @param num_predict_tokens number Token limits.
--- @param num_predictions number Total predictions to process from batch.
--- @param is_batch boolean Flag to determine batch parsing strategy.
--- @param on_success function Callback triggering on successful parse.
--- @param on_fail function Callback triggering on failure.
--- @param dedup_stats table Dedup stats metrics.
--- @param on_raw function|nil Receives the model's answer unparsed instead of on_success
---        (M.request_raw): a caller that reads its own answer format.
--- @param force_chat boolean|nil Never line mode: the answer may span several lines.
--- @param client table|nil The HTTP owner of a candidate sent at once; _infer_client otherwise.
local function post_and_parse(model_name, system_prompt, full_text, tail_text,
                               temperature, num_predict_tokens, num_predictions, is_batch,
                               on_success, on_fail, dedup_stats, on_raw, force_chat, client)
    _req_counter = _req_counter + 1
    local req_id = _req_counter

    local messages, line_mode, user_prompt = build_request_context(
        system_prompt, full_text, tail_text, num_predictions, is_batch)
    -- A chat request answers over several lines: line mode would stop at the first
    if force_chat == true then line_mode = false end

    local t0_req = TimerScheduler.now()
    -- A chat turn carries what was read on the screen: its size only is logged
    Logger.debug(LOG, "[%s] #%d PROMPT (%d chars) mode_line=%s -> %s", model_name, req_id, #user_prompt,
        tostring(line_mode), force_chat == true and "(not logged)" or user_prompt:sub(1, 250))

    local payload = {
        model      = tostring(model_name),
        messages   = messages,
        stream     = false,
        think      = ollama_think(model_name),
        keep_alive = ApiCommon.OLLAMA_KEEP_ALIVE,
        options    = build_options(temperature, num_predict_tokens, model_name, is_batch, line_mode),
    }

	local encoded, enc_err = JsonCodec.encode(payload)
	if not encoded then
		Logger.error(LOG, "Failed to encode Ollama payload — %s", tostring(enc_err))
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end

	-- A candidate sent at once posts on its own owner, anything else on _infer_client.
	local post = client and client.post or _infer_client.post
	post(M.get_base_url() .. "/api/chat", { ["Content-Type"] = "application/json" }, encoded,
		function(r)
			local status, body = r.status, r.body
			-- xpcall, not a bare pcall whose status is discarded. The ENTIRE
			-- non-streaming response path runs in here — status checks, JSON
			-- decode, result shaping and the on_success hand-off — so a throw
			-- anywhere in it produced no prediction, no error and nothing to
			-- search the log for: the "green but no prediction" shape, with the
			-- whole handler as its blast radius.
			local ok_response, response_err = xpcall(function()
				Logger.debug(LOG, "[%s] #%d HTTP_RESPONSE status=%d, body_len=%d", model_name, req_id, status or -1, #(body or ""))

				if not status or status ~= 200 then
					Logger.error(LOG, "[%s] #%d HTTP_ERROR status=%d (response body withheld).", model_name, req_id, status or -1)
					if keystats and type(keystats.log_llm_failed) == "function" then
						pcall(keystats.log_llm_failed, full_text, nil, {
							backend        = "ollama",
							model          = tostring(model_name),
							system_prompt  = system_prompt,
							user_prompt    = user_prompt,
							failure_reason = "http_" .. tostring(status or "unknown"),
						})
					end
					if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
					return
				end

				local resp, dec_err = JsonCodec.decode(body)
				if dec_err ~= nil then
					Logger.error(LOG, "[%s] #%d JSON_DECODE_ERROR: %s", model_name, req_id, tostring(dec_err))
					if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
                    return
                end
                
                if type(resp) ~= "table" then
                    Logger.error(LOG, "[%s] #%d RESPONSE_INVALID: resp type=%s", model_name, req_id, type(resp))
                    if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
                    return
                end
                
                if type(resp.message) ~= "table" then
                    Logger.error(LOG, "[%s] #%d MESSAGE_INVALID: message type=%s", model_name, req_id, type(resp.message))
                    if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
                    return
                end
                
                local content = type(resp.message.content) == "string" and resp.message.content or ""
                local thinking = type(resp.message.thinking) == "string" and resp.message.thinking or ""
                if content == "" then
                    if thinking ~= "" then
                        Logger.debug(LOG, "[%s] #%d Ollama reasoning-only response detected (empty content, thinking present).", model_name, req_id)
                    else
                        Logger.error(LOG, "[%s] #%d CONTENT_INVALID: content type=%s", model_name, req_id, type(resp.message.content))
                    end
                    if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
                    return
                end

                local raw     = Parser.strip_thinking(content)
                local ms_req  = math.floor((TimerScheduler.now() - t0_req) * 1000)
                Logger.debug(LOG, "[%s] #%d RAW (%dms, %d chars) -> %s", model_name, req_id, ms_req, #raw,
                    force_chat == true and "(not logged)" or raw:sub(1, 250))
                if type(on_raw) == "function" then
                    ApiCommon.protected_call(on_raw, "on_raw", raw)
                    return
                end
                local results = {}

                if not is_batch then
                    local pred = Parser.process_prediction(full_text, tail_text, raw)
                    if pred then ApiCommon.insert_prediction(results, pred, dedup_stats, DEDUPLICATION_ENABLED, Logger, LOG) end
                else
                    for _, block in ipairs(Parser.split_blocks(raw)) do
                        if #results >= num_predictions then break end
                        local pred = Parser.process_prediction(full_text, tail_text, block)
                        if pred then ApiCommon.insert_prediction(results, pred, dedup_stats, DEDUPLICATION_ENABLED, Logger, LOG) end
                    end
                end

                if #results == 0 then
                    Logger.debug(LOG, "[%s] #%d PARSED -> 0 result (parser failure)", model_name, req_id)
                    if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end return
                end
                Logger.debug(LOG, "[%s] #%d PARSED -> %d result(s)", model_name, req_id, #results)
                if keystats and type(keystats.log_llm) == "function" then
                    pcall(keystats.log_llm, full_text, results, nil, {
                        backend       = "ollama",
                        model         = tostring(model_name),
                        system_prompt = system_prompt,
                        user_prompt   = user_prompt,
                    })
                end
			if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results) end
			end, debug.traceback)
			if not ok_response then
				Logger.error(LOG, "[%s] #%d response handler raised: %s. The request is abandoned — "
					.. "nothing downstream retries it, so the user simply never sees a prediction.",
					tostring(model_name), req_id, tostring(response_err))
			end
		end
	)
end

--- Streaming variant of post_and_parse using hs.task + curl -N.
--- Calls on_partial(accumulated_raw_text) after each received token so the
--- caller can update the UI incrementally. Calls on_success with the final
--- parsed result when the stream ends.
--- @param model_name string
--- @param system_prompt string
--- @param full_text string
--- @param tail_text string
--- @param temperature number
--- @param num_predict_tokens number
--- @param num_predictions number
--- @param is_batch boolean
--- @param on_success function Called once with final parsed results.
--- @param on_fail function Called on error.
--- @param dedup_stats table
--- @param on_partial function|nil Called with accumulated raw text as each token arrives.
--- @param group table|nil { generation } of a request sent at once: this stream joins
---        the group's other candidates instead of replacing them.
local function post_and_parse_streaming(model_name, system_prompt, full_text, tail_text,
                                         temperature, num_predict_tokens, num_predictions, is_batch,
                                         on_success, on_fail, dedup_stats, on_partial, group)
	if group ~= nil then
		-- The group's generation was taken once for every candidate; a later
		-- request or a cancellation advanced it, and this candidate is moot.
		if group.generation ~= _stream_generation then
			if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
			return
		end
	-- Terminate any previous stream so resources are not leaked
	elseif (_active_stream_task or next(_candidate_tasks) ~= nil) and M.cancel_streaming() ~= true then
		Logger.error(LOG, "Cannot start Ollama stream while the previous task remains owned.")
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end

	if not _payload_cleanup then
		_payload_cleanup = require("ai.engine.api.stream_payload_cleanup").new(Logger, LOG)
	end
	if _payload_cleanup.settle_pending() ~= true then
		Logger.error(LOG, "Cannot start Ollama stream while earlier payload cleanup remains owned.")
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end

	if group == nil then _stream_generation = _stream_generation + 1 end
	local my_generation = _stream_generation
	-- A candidate whose own start failed is revoked alone: advancing the
	-- generation would silence its siblings of the same group.
	local revoked = false

	_req_counter = _req_counter + 1
	local req_id = _req_counter

	local messages, line_mode, user_prompt = build_request_context(
		system_prompt, full_text, tail_text, num_predictions, is_batch)

	local t0_req = TimerScheduler.now()
	Logger.debug(LOG, "[%s] #%d STREAM_PROMPT (%d chars) -> %s",
		model_name, req_id, #user_prompt, user_prompt:sub(1, 250))

	local payload = {
		model      = tostring(model_name),
		messages   = messages,
		stream     = true,
		think      = ollama_think(model_name),
		keep_alive = ApiCommon.OLLAMA_KEEP_ALIVE,
		options    = build_options(temperature, num_predict_tokens, model_name, is_batch, line_mode),
	}

	local encoded, enc_err = JsonCodec.encode(payload)
	if not encoded then
		Logger.error(LOG, "Failed to encode Ollama streaming payload — %s", tostring(enc_err))
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end

	-- Retain the private file created by the allocator. Removing it and opening
	-- a suffixed pathname would lose its owner-only mode under a normal umask.
	-- Declare the path before callbacks so they capture this exact request file.
	local tmp_path, allocation_error, allocation_identity = FileSystem.create_secure_temp_file()
	if type(tmp_path) ~= "string" or tmp_path == "" or type(allocation_identity) ~= "table"
		or type(allocation_identity.dev) ~= "number" or math.tointeger(allocation_identity.dev) == nil
		or type(allocation_identity.ino) ~= "number" or math.tointeger(allocation_identity.ino) == nil then
		Logger.error(LOG, "Failed to allocate a private Ollama streaming payload: %s.", tostring(allocation_error))
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end
	local written, write_error = ApiCommon.write_stream_payload(tmp_path, encoded)
	if not written then
		Logger.error(LOG, "Failed to write temp file '%s' for Ollama streaming payload: %s.", tmp_path, tostring(write_error))
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end

	local task = nil
	local retire_payload = _payload_cleanup.capture(tmp_path, function() return task end, allocation_identity, encoded)

	local accumulated = ""
	local line_buf    = ""
	local stream_failed = false
	local stream_done = false
	local task_completed = false

	-- Parse one complete NDJSON line and append its content to accumulated
	local function process_line(line)
		if stream_failed or line:match("^%s*$") then return end
		local obj, _ = JsonCodec.decode(line)
		-- HTTP EOF proves only transport delivery. Ollama closes generation
		-- with a boolean done record; no further provider record belongs to it.
		if stream_done or type(obj) ~= "table" or obj.error ~= nil
			or type(obj.done) ~= "boolean" then stream_failed = true; return end
		stream_done = obj.done
		if type(obj.message) == "table" and type(obj.message.content) == "string" then
			local token = obj.message.content
			if token ~= "" then
				accumulated = accumulated .. token
				if type(on_partial) == "function" then ApiCommon.protected_call(on_partial, "on_partial", accumulated) end
			end
		end
	end

	-- Drain line_buf, processing every complete line found
	local function flush_lines()
		while true do
			local nl = line_buf:find("\n", 1, true)
			if not nl then break end
			local line = line_buf:sub(1, nl - 1)
			line_buf   = line_buf:sub(nl + 1)
			if line ~= "" then process_line(line) end
		end
	end

	-- Streaming callback: fired each time curl writes a chunk to stdout
	local function on_chunk(_, chunk, _)
		-- A nil stdout is Hammerspoon's failed per-chunk UTF-8 decoding, not an
		-- empty pipe read. The bytes are already lost, so never publish a partial.
		if revoked or my_generation ~= _stream_generation then return false end
		if chunk == nil then stream_failed = true; return true end
		if chunk == "" then return true end
		if stream_failed then return true end
		line_buf = line_buf .. chunk
		flush_lines()
		return true
	end

	-- Completion callback: fired when curl exits
	local function on_done(exit_code, remaining, stderr_out)
		if not stream_task_is_settled(task) then
			Logger.error(LOG, "STREAM completion arrived before exact task settlement; ownership retained.")
			return
		end
		task_completed = true
		-- Relinquish the exact native capability before any parser/file/logger call
		-- can raise. A callback throw must never leave a completed task published.
		if _active_stream_task == task then
			_active_stream_task = nil
		end
		_candidate_tasks[task] = nil
		-- Remove the payload temp file as soon as curl exits so it doesn't linger
		-- for the full STREAM_TMPFILE_CLEANUP_SEC fallback window.
		retire_payload()
		-- Generation check: a newer request superseded this stream — don't touch
		-- shared state (otherwise we untrack the active stream and leak its task)
		if revoked or my_generation ~= _stream_generation then
			Logger.debug(LOG, "[%s] #%d STREAM: superseded — discarding on_done.", model_name, req_id)
			return
		end
		if exit_code ~= 0 then
			Logger.error(LOG, "[%s] #%d STREAM transport failed (exit=%s, stderr=%s) — discarding partial output.",
				tostring(model_name), req_id, tostring(exit_code),
				tostring((stderr_out or ""):sub(1, 200)))
			if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
			return
		end
		-- The termination handler uses the same UTF-8 conversion for unread
		-- stdout; nil means some terminal bytes could not be decoded.
		if remaining == nil then stream_failed = true end
		if remaining and remaining ~= "" then
			line_buf = line_buf .. remaining
			flush_lines()
		end
		if line_buf ~= "" then
			local final_line = line_buf
			line_buf = ""
			process_line(final_line)
		end
		if stream_failed or not stream_done then
			Logger.warn(LOG, "[%s] #%d STREAM provider or protocol failure — discarding partial output.", model_name, req_id)
			if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
			return
		end

		if accumulated == "" then
			Logger.warn(LOG, "[%s] #%d STREAM: empty accumulation — on_fail.", model_name, req_id)
			if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
			return
		end

		local raw    = Parser.strip_thinking(accumulated)
		local ms_req = math.floor((TimerScheduler.now() - t0_req) * 1000)
		Logger.debug(LOG, "[%s] #%d STREAM_DONE (%dms) -> %s", model_name, req_id, ms_req, raw:sub(1, 250))

		local results = {}
		if not is_batch then
			local pred = Parser.process_prediction(full_text, tail_text, raw)
			if pred then ApiCommon.insert_prediction(results, pred, dedup_stats, DEDUPLICATION_ENABLED, Logger, LOG) end
		else
			for _, block in ipairs(Parser.split_blocks(raw)) do
				if #results >= num_predictions then break end
				local pred = Parser.process_prediction(full_text, tail_text, block)
				if pred then ApiCommon.insert_prediction(results, pred, dedup_stats, DEDUPLICATION_ENABLED, Logger, LOG) end
			end
		end

		if #results == 0 then
			Logger.debug(LOG, "[%s] #%d STREAM: parse yielded 0 result(s).", model_name, req_id)
			if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
			return
		end
		Logger.debug(LOG, "[%s] #%d STREAM: %d result(s).", model_name, req_id, #results)
		if keystats and type(keystats.log_llm) == "function" then
			pcall(keystats.log_llm, full_text, results, nil, {
				backend       = "ollama",
				model         = tostring(model_name),
				system_prompt = system_prompt,
				user_prompt   = user_prompt,
			})
		end
		if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results) end
	end

	local spawn_ok, spawned = xpcall(function()
		return ShellRunner.spawn("/usr/bin/curl", {
			"-s", "-N", "-X", "POST",
			"-H", "Content-Type: application/json",
			-- Abort a TCP handshake that never completes (Ollama dead).
			"--connect-timeout", tostring(require("core.timing.engine.timings").sec("llm", "stream_connect_timeout_ms")),
			"--max-time", tostring(stream_max_time_sec()),  -- hard ceiling; also drives cleanup delay
			"--data-binary", "@" .. tmp_path,
			M.get_base_url() .. "/api/chat",
		}, on_done, on_chunk)
	end, debug.traceback)
	if not spawn_ok or type(spawned) ~= "table" or type(spawned.start) ~= "function" then
		retire_payload()
		Logger.error(LOG, "[%s] #%d STREAM task creation did not commit (result: %s).",
			tostring(model_name), req_id, tostring(spawned))
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end
	task = spawned
	-- Publish before start(): a very short task may complete synchronously from a
	-- test/native shim, and on_done must be able to revoke the exact capability.
	if group ~= nil then _candidate_tasks[task] = true else _active_stream_task = task end
	local start_ok, start_result = xpcall(function() return task.start() end, debug.traceback)
	if not start_ok or start_result ~= true then
		-- A refused start can still retain a native task. Revoke business effects,
		-- but preserve its exact slot and input until physical settlement.
		if group ~= nil then
			revoked = true
		elseif my_generation == _stream_generation then
			_stream_generation = _stream_generation + 1
		end
		local function settle_failed_start()
			if not stream_task_is_settled(task) then return false end
			if _active_stream_task == task then _active_stream_task = nil end
			_candidate_tasks[task] = nil
			retire_payload()
			return true
		end
		if not settle_failed_start() then
			-- ShellRunner suppresses business completion after an uncommitted
			-- start; its exact settlement observer still owns cleanup.
			local observed, registered = xpcall(function()
				return task.onSettled(settle_failed_start)
			end, debug.traceback)
			if not observed or registered ~= true then
				Logger.error(LOG, "STREAM settlement observer refused; task and payload retained.")
			end
			if group ~= nil then
				-- Only this candidate's task: its siblings keep streaming.
				terminate_stream_task(task)
			else
				M.cancel_streaming()
			end
			settle_failed_start()
		end
		Logger.error(LOG, "[%s] #%d STREAM task start did not commit (result: %s).",
			tostring(model_name), req_id, tostring(start_result))
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end
	if task_completed then return end
	Logger.debug(LOG, "[%s] #%d STREAM task started (payload: %s).", model_name, req_id, tmp_path)

	-- Safety-net: remove the payload temp file even if on_done fires late or not
	-- at all. The delay passes the --max-time ceiling so curl has finished reading.
	local cleanup_ok, cleanup_handle, cleanup_committed = xpcall(function()
		return TimerScheduler.after(stream_max_time_sec() + STREAM_TMPFILE_CLEANUP_MARGIN_SEC, function()
			retire_payload()
		end)
	end, debug.traceback)
	if not cleanup_ok or cleanup_committed ~= true then
		Logger.error(LOG, "[%s] #%d STREAM payload cleanup timer did not commit (result: %s).",
			tostring(model_name), req_id, tostring(cleanup_handle))
	end
end





-- ===================================
-- ===================================
-- ======= 3/ Fetch Strategies =======
-- ===================================
-- ===================================

--- Dispatches a single API request asking for N clustered predictions.
--- @param full_text string The complete tracked context string.
--- @param tail_text string The most recent segment of the context.
--- @param model_name string Name of the targeted local model.
--- @param temperature number Base sampling temperature.
--- @param max_predict number Maximum allowed output tokens.
--- @param num_predictions number Request quantity for prediction arrays.
--- @param profile table Active profile mapping.
--- @param on_success function Function to execute on success.
--- @param on_fail function Function to execute on failure.
--- @param request_id_provider function Callback returning the current request identifier.
--- @param streaming boolean Whether to use token-by-token streaming (controlled by ../init.lua).
--- @param on_partial function|nil Optional token-by-token streaming callback.
function M.fetch_batch(full_text, tail_text, model_name, temperature,
                       max_predict, num_predictions, profile,
                       on_success, on_fail, request_id_provider, streaming, on_partial)

	local effective_temp = tonumber(temperature) or ApiCommon.DEFAULT_TEMPERATURE
	local system_prompt  = Profiles.resolve_system_prompt(profile, num_predictions)
	local tokens         = TokenBudget.for_call(tonumber(max_predict), num_predictions)
	local is_batch       = profile.batch
	local dedup_stats    = ApiCommon.new_dedup_stats()
	local post_fn        = streaming and post_and_parse_streaming or post_and_parse
	local initial_request_id = type(request_id_provider) == "function" and request_id_provider() or nil
	local function request_is_current()
		return type(request_id_provider) ~= "function"
			or initial_request_id == nil
			or request_id_provider() == initial_request_id
	end

	local t0 = TimerScheduler.now()
	post_fn(model_name, system_prompt, full_text, tail_text,
		effective_temp, tokens, num_predictions, is_batch,
		function(results)
			if not request_is_current() then return end
			local ms = math.floor((TimerScheduler.now() - t0) * 1000)
			ApiCommon.log_prediction_summary(Logger, LOG, "batch", num_predictions, dedup_stats, #results)
			-- With streaming OFF: reveal each prediction one by one (complete, no animation) so
			-- the user sees slot 1 fill, then slot 2, etc. rather than all appearing at once.
			-- Each doAfter(0) yields to the event loop so the tooltip renders between reveals.
			-- With streaming ON: on_partial_cb already showed each pred token by token;
			-- emit the final call directly to replace stream placeholders with diff colors.
			if not streaming and #results > 1 then
				ProgressiveReveal.deliver(results, on_success, ms, request_is_current)
			else
				if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results, ms, true) end
			end
		end,
		on_fail,
		dedup_stats,
		streaming and on_partial or nil)
end

--- Sends one non-streaming request and hands back the model's answer unparsed.
--- For callers that read their own answer format (the tone actions rewrite a
--- selection, not the typed buffer the prediction parser aligns against).
--- @param model_name string Name of the targeted local model.
--- @param system_prompt string The resolved system prompt.
--- @param full_text string PREFIX (or the context of a non PREFIX/TAIL prompt).
--- @param tail_text string TAIL.
--- @param temperature number Sampling temperature.
--- @param max_tokens number Output token budget.
--- @param on_raw function Receives the answer text, thinking blocks stripped.
--- @param on_fail function Called on a transport, HTTP or empty-answer failure.
--- @param options table|nil { chat = true }: a plain chat turn whose answer may
---        span several lines (the screen-reading answers), never line mode.
function M.request_raw(model_name, system_prompt, full_text, tail_text, temperature, max_tokens, on_raw, on_fail,
                       options)
	if type(on_raw) ~= "function" then error("api_ollama.request_raw: on_raw must be a function") end
	local force_chat = type(options) == "table" and options.chat == true
	post_and_parse(model_name, system_prompt, full_text, tail_text,
		temperature, max_tokens, 1, false, nil, on_fail, ApiCommon.new_dedup_stats(), on_raw, force_chat)
end

--- Posts one prebuilt request body (ai/engine/prediction/vision.lua build_request, format
--- "ollama") to the local server's /api/chat, whatever backend the AI menu uses
--- for text. The body carries private text or a screenshot: neither it nor the
--- answer is logged, only the server's own error.
--- A model is requested only once the local server listed it: a missing one
--- fails with MODEL_MISSING and its name, and so does a "model not found"
--- answer, so the caller can name it and offer its download.
--- @param client table The HTTP client that lists the models and posts the body.
--- @param label string What is requested, for the log ("Vision", "Agent").
--- @param body table The request body.
--- @param on_text function Receives the answer text, thinking blocks stripped.
--- @param on_fail function Receives a short reason when no answer came back,
---        and { model } for MODEL_MISSING.
--- @param continuation_check function|nil Exact producer authority before private dispatch.
local function request_prebuilt(client, label, body, on_text, on_fail, continuation_check)
	if type(body) ~= "table" or type(on_text) ~= "function" or type(on_fail) ~= "function" then
		error("api_ollama." .. label .. " request: a body, on_text and on_fail are required")
	end
	assert(continuation_check == nil or type(continuation_check) == "function",
		"api_ollama prebuilt continuation check must be a function or nil")
	local model = body.model
	if normalize_model_name(model) == nil then
		error("api_ollama." .. label .. " request: the body names no model")
	end
	_prebuilt_request_epoch = _prebuilt_request_epoch + 1
	local request_epoch = _prebuilt_request_epoch
	local service_current = M.capture_service_owner()
	local origin = M.get_base_url()
	local function request_current()
		return request_epoch == _prebuilt_request_epoch and source_current(origin, service_current)
			and request_epoch == _prebuilt_request_epoch
	end
	local encoded, encode_error = JsonCodec.encode(body)
	if not request_current() then
		return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
	end
	if not encoded then
		Logger.error(LOG, "%s request body encode failed: %s.", label, tostring(encode_error))
		ApiCommon.protected_call(on_fail, "on_fail", "encode_failed")
		return
	end
	local function post(receipt)
		local function current()
			return request_current() and listing_current(receipt)
				and receipt.origin == origin and _listed_models == receipt
		end
		if not current() then
			return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
		end
		local t0 = TimerScheduler.now()
		if not current() then
			return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
		end
		Logger.info(LOG, "%s request to the local server (model %s, %d byte(s)).", label, model, #encoded)
		-- The logger and timer are native boundaries too. Recheck immediately
		-- before handing private bytes to the captured endpoint's HTTP owner.
		if not current() then
			return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
		end
		if continuation_check ~= nil then
			local ok, admitted = pcall(continuation_check)
			if not ok then
				Logger.error(LOG, "%s request continuation check raised: %s.", label, tostring(admitted))
			end
			if not ok or admitted ~= true then
				return ApiCommon.protected_call(on_fail, "on_fail", "cancelled")
			end
			if not current() then
				return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
			end
		end
		client.post(origin .. "/api/chat", { ["Content-Type"] = "application/json" }, encoded,
			function(r)
				Logger.pcall(LOG, function()
					if not request_current() then
						return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
					end
					local ms = math.floor((TimerScheduler.now() - t0) * 1000)
					if not request_current() then
						return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
					end
					if r.status ~= 200 then
						local server_error = server_error_text(r)
						if not request_current() then
							return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
						end
						Logger.error(LOG, "%s request to the local server failed in %dms: HTTP %s (%s).",
							label, ms, tostring(r.status), server_error)
						if not request_current() then
							return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
						end
						local missing = missing_model_of(r.status, server_error)
						if missing then
							-- The listing that held it is stale: the next request lists again
							M.forget_local_models()
							ApiCommon.protected_call(on_fail, "on_fail", M.MODEL_MISSING, { model = missing })
							return
						end
						ApiCommon.protected_call(on_fail, "on_fail", "http_" .. tostring(r.status or "unknown"))
						return
					end
					local resp = JsonCodec.decode(r.body)
					if not request_current() then
						return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
					end
					local content = type(resp) == "table" and type(resp.message) == "table"
						and resp.message.content or nil
					local text = type(content) == "string" and Parser.strip_thinking(content) or ""
					if not request_current() then
						return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
					end
					if text == "" then
						Logger.warn(LOG, "%s answer of the local server holds no text (%dms).", label, ms)
						if not request_current() then
							return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
						end
						ApiCommon.protected_call(on_fail, "on_fail", "empty_answer")
						return
					end
					Logger.info(LOG, "%s answer of the local server received in %dms (%d char(s)).", label, ms, #text)
					require("core.logger.engine.perf_budget").judge(Logger, LOG, "llm.local", ms,
						function() return require("core.timing.engine.timings").ms("budgets", "llm_local_request_ms") end)
					if not request_current() then
						return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
					end
					ApiCommon.protected_call(on_text, "on_text", text)
				end)
			end)
	end
	if M.local_model_installed(model) == true then return post(_listed_models) end
	Logger.info(LOG, "%s request: checking that the local server holds model %s…", label, model)
	list_models(client, function(names, reason, receipt)
		if not request_current() then
			return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
		end
		if names == nil then
			ApiCommon.protected_call(on_fail, "on_fail", reason)
			return
		end
		if names[normalize_model_name(model)] ~= true then
			Logger.warn(LOG, "%s request not sent: the local server does not hold model %s.", label, model)
			if not request_current() or not listing_current(receipt) then
				return ApiCommon.protected_call(on_fail, "on_fail", "model_list_unavailable")
			end
			ApiCommon.protected_call(on_fail, "on_fail", M.MODEL_MISSING, { model = model })
			return
		end
		post(receipt)
	end, origin, service_current)
end

--- Posts one prebuilt vision request body (a screenshot and its prompt) to the
--- local server.
--- @param body table The request body.
--- @param on_text function Receives the answer text, thinking blocks stripped.
--- @param on_fail function Receives a short reason when no answer came back.
--- @param continuation_check function|nil Exact producer authority after model preflight.
function M.request_vision(body, on_text, on_fail, continuation_check)
	return request_prebuilt(_vision_client, "Vision", body, on_text, on_fail, continuation_check)
end

--- Posts one prebuilt text chat body (no image) to the local server: the AI
--- agent's System 1 and System 2 requests on the "local" backend.
--- @param body table The request body.
--- @param on_text function Receives the answer text, thinking blocks stripped.
--- @param on_fail function Receives a short reason when no answer came back.
--- @param continuation_check function|nil Exact producer authority after model preflight.
function M.request_chat(body, on_text, on_fail, continuation_check)
	return request_prebuilt(_vision_client, "Agent", body, on_text, on_fail, continuation_check)
end

--- Sends every candidate's request at once (the shared plan's `concurrent`).
--- Each candidate runs at its own ladder temperature, streams into its own row
--- (a stream identity marked `concurrent`), and keeps the sequential path's
--- dedup and retry budget: a failed candidate is retried once without streaming,
--- and a failed or duplicate one leaves its slot to the next variant while
--- attempts remain. The request finishes when every candidate settled.
--- @param full_text string The complete tracked context string.
--- @param tail_text string The most recent segment of the context.
--- @param model_name string Name of the targeted local model.
--- @param temperature number Base sampling temperature (the ladder carries each candidate's).
--- @param max_predict number Maximum allowed output tokens.
--- @param num_predictions number Request quantity for prediction arrays.
--- @param profile table Active profile mapping.
--- @param on_success function Function to execute on success.
--- @param on_fail function Function to execute on failure.
--- @param request_id_provider function Callback returning the current request identifier.
--- @param streaming boolean Whether to use token-by-token streaming.
--- @param on_partial function|nil Optional token-by-token streaming callback.
--- @param candidate_temperature function index -> temperature of that candidate.
function M.fetch_parallel(full_text, tail_text, model_name, temperature,
                          max_predict, num_predictions, profile,
                          on_success, on_fail, request_id_provider, streaming, on_partial,
                          candidate_temperature)
	if type(candidate_temperature) ~= "function" then
		error("fetch_parallel needs the candidate temperature ladder", 2)
	end
	-- One generation for the whole group, taken after the previous request's
	-- streams are gone: a successor or a cancellation advances it, and every
	-- candidate's late chunk and completion is then inert.
	if M.cancel_streaming() ~= true then
		Logger.error(LOG, "Cannot send the candidates while a previous request remains owned.")
		if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
		return
	end
	_stream_generation = _stream_generation + 1
	local group = { generation = _stream_generation }

	local system_prompt = Profiles.resolve_system_prompt(profile, 1)
	local t0            = TimerScheduler.now()
	local results       = {}
	local requested_predictions = math.max(1, math.floor(tonumber(num_predictions) or 1))
	local max_attempts = requested_predictions
	if RETRY_FAILED_PREDICTION_ENABLED == true then
		max_attempts = math.max(requested_predictions, requested_predictions * math.max(1, math.floor(tonumber(RETRY_FAILED_PREDICTION_MAX_MULTIPLIER))))
	end
	local primary_tokens = tonumber(max_predict)
	local dedup_stats    = ApiCommon.new_dedup_stats()
	local initial_request_id = type(request_id_provider) == "function" and request_id_provider() or nil
	local attempts_started, in_flight = 0, 0
	local launches_stopped, finished = false, false

	--- Whether the group still answers the current request.
	--- @return boolean
	local function group_current()
		if group.generation ~= _stream_generation then return false end
		if type(request_id_provider) == "function" and initial_request_id ~= nil
			and request_id_provider() ~= initial_request_id then
			return false
		end
		return true
	end

	--- Finishes the request once every candidate settled.
	local function settle()
		if finished or in_flight > 0 then return end
		finished = true
		if not group_current() then return end
		if #results == 0 then
			if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end
			return
		end
		ApiCommon.log_prediction_summary(Logger, LOG, "concurrent", requested_predictions, dedup_stats, #results)
		local ms = math.floor((TimerScheduler.now() - t0) * 1000)
		if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results, ms, true) end
	end

	local launch_next

	--- Sends one attempt of a candidate in its slot.
	--- @param slot number The candidate slot (its HTTP owner when not streamed).
	--- @param attempt number 1 for the first attempt, 2 for its quick retry.
	--- @param tokens number Output token budget.
	--- @param temp number Sampling temperature.
	local function launch(slot, attempt, tokens, temp)
		in_flight = in_flight + 1
		-- Only the first attempt streams: a retry is a new completion that does
		-- not extend the failed one's text and would overwrite its growing row.
		local stream_attempt = streaming and attempt == 1
		local stream_identity = { concurrent = true, slot = slot }
		local candidate_partial = (stream_attempt and type(on_partial) == "function")
			and function(partial_raw) return on_partial(partial_raw, stream_identity) end
			or nil
		local settled_once = false

		local function on_answer(preds)
			if settled_once then return end
			settled_once = true
			in_flight = in_flight - 1
			if not group_current() then return end
			-- The finished stream leaves its row to the answer that follows.
			if candidate_partial then ApiCommon.protected_call(on_partial, "on_partial", true, stream_identity) end
			if type(preds) == "table" and type(preds[1]) == "table" and #results < requested_predictions then
				ApiCommon.insert_prediction(results, preds[1], dedup_stats, DEDUPLICATION_ENABLED, Logger, LOG)
				local ms = math.floor((TimerScheduler.now() - t0) * 1000)
				if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results, ms, false) end
			end
			if not launch_next(slot) then settle() end
		end

		local function on_failure(failure)
			if settled_once then return end
			settled_once = true
			in_flight = in_flight - 1
			if not group_current() then return end
			-- The handler shows a stream's row until told otherwise: withdraw the
			-- failed one, or Tab types it while the retry runs (AIM-001).
			if candidate_partial then ApiCommon.protected_call(on_partial, "on_partial", false, stream_identity) end
			-- A refused key is refused again: no retry and no further candidate.
			if ApiCommon.is_authentication_failure(failure) then
				Logger.warn(LOG, "[%s] Candidate %d stopped: the credential was refused (no retry).",
					tostring(model_name), slot)
				launches_stopped = true
				settle()
				return
			end
			-- The quick retry is an attempt of the budget, as in the sequential path.
			if attempt < 2 and attempts_started < max_attempts and not launches_stopped then
				attempts_started = attempts_started + 1
				-- No budget given stays no budget: the retry adds room only to one.
				local retry_tokens = tokens and tokens + _RETRY_EXTRA_TOKENS
				local retry_temp   = math.min(1.30, (tonumber(temp) or ApiCommon.DEFAULT_TEMPERATURE) + _RETRY_TEMP_STEP)
				Logger.debug(LOG, "[%s] Candidate %d quick retry: tokens=%s temp=%.2f",
					tostring(model_name), slot, tostring(retry_tokens), retry_temp)
				launch(slot, attempt + 1, retry_tokens, retry_temp)
				return
			end
			if not launch_next(slot) then settle() end
		end

		if stream_attempt then
			post_and_parse_streaming(model_name, system_prompt, full_text, tail_text,
				temp, tokens, 1, false, on_answer, on_failure, ApiCommon.new_dedup_stats(), candidate_partial, group)
		else
			post_and_parse(model_name, system_prompt, full_text, tail_text,
				temp, tokens, 1, false, on_answer, on_failure, ApiCommon.new_dedup_stats(), nil, nil, candidate_client(slot))
		end
	end

	--- Starts the next variant in a free slot while predictions are missing.
	--- @param slot number The slot its previous candidate left.
	--- @return boolean started
	launch_next = function(slot)
		if finished or launches_stopped or not group_current() then return false end
		if #results + in_flight >= requested_predictions or attempts_started >= max_attempts then return false end
		attempts_started = attempts_started + 1
		launch(slot, 1, primary_tokens, candidate_temperature(attempts_started))
		return true
	end

	Logger.debug(LOG, "[%s] Sending %d candidate(s) at once.", tostring(model_name), requested_predictions)
	for slot = 1, requested_predictions do
		launch_next(slot)
	end
	settle()
end

--- Dispatches multiple sequential API requests to avoid parallel connection dropping.
--- @param full_text string The complete tracked context string.
--- @param tail_text string The most recent segment of the context.
--- @param model_name string Name of the targeted local model.
--- @param temperature number Base sampling temperature.
--- @param max_predict number Maximum allowed output tokens.
--- @param num_predictions number Request quantity for prediction arrays.
--- @param profile table Active profile mapping.
--- @param on_success function Function to execute on success.
--- @param on_fail function Function to execute on failure.
--- @param request_id_provider function Callback returning the current request identifier.
--- @param streaming boolean Whether to use token-by-token streaming.
--- @param on_partial function|nil Optional token-by-token streaming callback.
function M.fetch_sequential(full_text, tail_text, model_name, temperature,
                             max_predict, num_predictions, profile,
                             on_success, on_fail, request_id_provider, streaming, on_partial,
                             candidate_temperature)
	if type(candidate_temperature) ~= "function" then
		error("fetch_sequential needs the candidate temperature ladder", 2)
	end

	local system_prompt = Profiles.resolve_system_prompt(profile, 1)
	local t0            = TimerScheduler.now()
	local results       = {}
	local requested_predictions = math.max(1, math.floor(tonumber(num_predictions) or 1))
	local max_attempts = requested_predictions
	if RETRY_FAILED_PREDICTION_ENABLED == true then
		max_attempts = math.max(requested_predictions, requested_predictions * math.max(1, math.floor(tonumber(RETRY_FAILED_PREDICTION_MAX_MULTIPLIER))))
	end
	local attempt_index = 1
	local dedup_stats   = ApiCommon.new_dedup_stats()
	local initial_request_id = type(request_id_provider) == "function" and request_id_provider() or nil

	local function request_is_current()
		if type(request_id_provider) == "function" then
			local current_request_id = request_id_provider()
			if initial_request_id ~= nil and current_request_id ~= initial_request_id then
				Logger.debug(LOG, "Request batch cancelled: ID changed from %s to %s at step %d/%d",
					tostring(initial_request_id), tostring(current_request_id), attempt_index, max_attempts)
				return false
			end
		end
		return true
	end

	local function do_next()
		if not request_is_current() then return end

		if #results >= requested_predictions or attempt_index > max_attempts then
			if #results == 0 then if type(on_fail) == "function" then ApiCommon.protected_call(on_fail, "on_fail") end return end
			ApiCommon.log_prediction_summary(Logger, LOG, "sequential", requested_predictions, dedup_stats, #results)
			local ms = math.floor((TimerScheduler.now() - t0) * 1000)
			if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results, ms, true) end
			return
		end

		local variant_index  = attempt_index
		attempt_index        = attempt_index + 1
		local variant_temp   = candidate_temperature(variant_index)
		local primary_tokens = tonumber(max_predict)
		-- Each variant streams its tokens via on_partial so the tooltip shows each
		-- prediction building in its own slot; ../prediction/engine.lua keeps the cursor
		-- at slot 1 (or wherever the user navigated) regardless of which slot streams
		local function request_variant(attempt, tokens, temp)
			if not request_is_current() then return end
			-- Only the first attempt streams: a retry is a new completion that does
			-- not extend the failed one's text and would overwrite the growing preview.
			local stream_attempt = streaming and attempt == 1
			local post_fn = stream_attempt and post_and_parse_streaming or post_and_parse
			-- Every streamed variant is an independent completion. A fresh identity
			-- per stream lets the handler restart its cumulative-prefix filter at
			-- this boundary while still rejecting a broken prefix inside one stream.
			local stream_identity = {}
			local variant_partial = (stream_attempt and type(on_partial) == "function")
				and function(partial_raw) return on_partial(partial_raw, stream_identity) end
				or nil
			post_fn(model_name, system_prompt, full_text, tail_text,
				temp, tokens, 1, false,
				function(preds)
					if not request_is_current() then return end
					if type(preds) == "table" and type(preds[1]) == "table" then
						if #results < requested_predictions then
							ApiCommon.insert_prediction(results, preds[1], dedup_stats, DEDUPLICATION_ENABLED, Logger, LOG)
							local ms = math.floor((TimerScheduler.now() - t0) * 1000)
							if type(on_success) == "function" then ApiCommon.protected_call(on_success, "on_success", results, ms, false) end
						end
					end
					do_next()
				end,
				function(failure)
					-- The handler shows a stream's rows until told otherwise: withdraw
					-- the failed one, or Tab types it while the retry runs (AIM-001).
					if variant_partial then
						ApiCommon.protected_call(on_partial, "on_partial", false, stream_identity)
					end
					-- A refused key is refused again: neither a retry nor another variant.
					if ApiCommon.is_authentication_failure(failure) then
						Logger.warn(LOG, "[%s] Variant %d/%d stopped: the credential was refused (no retry).",
							tostring(model_name), variant_index, max_attempts)
						attempt_index = max_attempts + 1
						do_next()
						return
					end
					-- The quick retry is an attempt of the budget, as on Windows and Linux:
					-- outside it one prediction at multiplier 2 sent four requests, not two.
					if attempt < 2 and attempt_index <= max_attempts then
						attempt_index = attempt_index + 1
						-- No budget given stays no budget: the retry adds room only to one.
						local retry_tokens = tokens and tokens + _RETRY_EXTRA_TOKENS
						local retry_temp   = math.min(1.30, (tonumber(temp) or ApiCommon.DEFAULT_TEMPERATURE) + _RETRY_TEMP_STEP)
						Logger.debug(LOG, "[%s] Variant %d/%d quick retry: tokens=%s temp=%.2f",
							model_name, variant_index, max_attempts, tostring(retry_tokens), retry_temp)
						request_variant(attempt + 1, retry_tokens, retry_temp)
						return
					end
					do_next()
				end,
				ApiCommon.new_dedup_stats(),
				variant_partial)
		end

		request_variant(1, primary_tokens, variant_temp)
	end

	do_next()
end

--- Hands in the HttpClient that sends inference requests (engine init, the
--- HttpClient port of the shared request plan). The default stays this module's own client.
--- @param client table Offers post and cancel (llm.request_plan.ports).
function M.set_inference_client(client)
	_infer_client = Ports.check("HttpClient", client)
end

return M
