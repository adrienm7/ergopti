--- ai/ui/menu/models/manager_ollama.lua

--- ==============================================================================
--- MODULE: Ollama Models Manager
--- DESCRIPTION:
--- Manages Ollama models: installation status and downloads via the CLI.
---
--- FEATURES & RATIONALE:
--- 1. Subprocess Checks: Validates standard installation paths for the daemon.
--- 2. Lightweight Wrapping: No heavy dependencies outside system binaries.
--- ==============================================================================

local M = {}

local hs            = hs
local Errors = require("diagnostics.engine.adapter_errors")
local notifications = require("core.ui.engine.notifications")
local Logger        = require("core.logger.engine.logger")
local i18n          = require("core.i18n.engine.i18n")
local text_utils    = require("core.text.engine.utils")
local TableUtil     = require("core.text.engine.table_util")
local OllamaBinary = require("ai.engine.ollama.binary")
local RuntimeChoice = require("core.lifecycle.engine.core.ollama_runtime_choice")
local OllamaServerCommand = require("ai.engine.ollama.server_command")
local NetworkEnv = require("ai.engine.api.network_env")
local ManagedPullReceipt = require("ai.adapters.managed_ollama_pull")
local NetworkAdmission = require("ai.engine.api.opaque_network_admission")
local OllamaEndpoint = require("ai.engine.ollama.endpoint")
local ShellRunner = require("core.process.adapters.shell_runner")
local TaskLifecycle = require("core.process.adapters.task_lifecycle")
local TimerScheduler = require("core.events.timer_scheduler")
local HttpClient = require("core.network.adapters.http_client")
local RequirementRegistry = require("ai.ui.menu.requirement_operation_registry")
local LocalModelPolicy = require("ai.engine.ollama.local_model_policy")

-- GC-root table: hs.task objects pinned here survive until their callback fires.
local _active_tasks = {}

local LOG = "menu_llm.ollama"
local BASH_BIN = "/bin/bash"                         -- Async daemon worker and exact exec wrapper for an outgoing pull.
local CURL_BIN = "/usr/bin/curl"                    -- Absolute path: Hammerspoon does not inherit login PATH reliably.
local OLLAMA_READINESS_PROBE_TIMEOUT_SEC = 5         -- Bound each worker without blocking the Lua runloop.
local OLLAMA_READINESS_RETRY_DELAY_SEC = 0.5         -- Preserve the established daemon-start polling cadence.
local OLLAMA_READINESS_MAX_RETRIES = 30              -- Allow thirty bounded probes before terminal failure.

-- Readiness failures after which nothing answers at the Ollama endpoint: no
-- executable to start, a start that failed, or a start that never answered.
-- The ownership refusals (pause, overlap, a stale caller) are not the user's to fix.
--- Opens System Settings > Network, the click of a pull's network failure
--- notice: the PAC and the direct route are the user's or IT's to fix there.
--- @return boolean opened
local function open_network_settings()
	local Repair = require("ai.ui.menu.models.mlx_repair_offer")
	local ok, started = pcall(function()
		local handle = ShellRunner.spawn(Repair.OPEN_BIN, { Repair.NETWORK_SETTINGS_URL }, nil)
		return handle ~= nil and handle.start() == true
	end)
	if not ok or started ~= true then
		Logger.error(LOG, "The network settings could not be opened: %s.", tostring(started))
		return false
	end
	return true
end

local UNREACHABLE_READINESS = {
	restart_command_unavailable = true,
	restart_failed = true,
	readiness_timeout = true,
}

local ok_dw, download_window = pcall(require, "updater.ui.download_window")
if not ok_dw then download_window = nil end





-- ==============================
-- ==============================
-- ======= 1/ CLI Helpers =======
-- ==============================
-- ==============================

--- Reports whether original model requirements and retained tasks are idle.
--- Migration cannot borrow cancellation or signal authority from this query.
--- @return boolean idle
function M.migration_idle()
	return next(_active_tasks) == nil and RequirementRegistry.backend_idle("Ollama") == true
end

--- Finds the absolute path to the Ollama binary.
--- @return string|nil The path or nil if not found.
local function get_ollama_path()
	local path, _, source = OllamaBinary.resolve()
	return path, source
end

--- Resolves the executable for an action that cannot proceed without it.
--- @param operation string Developer-facing operation label.
--- @return string|nil path
local function require_ollama_path(operation)
	local path, resolve_err, source = OllamaBinary.resolve()
	if path then return path, source end
	Logger.error(LOG, "Cannot %s because Ollama executable resolution failed: %s",
		tostring(operation), tostring(resolve_err))
	return nil
end





-- ==================================
-- ==================================
-- ======= 2/ Manager Factory =======
-- ==================================
-- ==================================

--- Instantiates the Ollama models manager.
--- @param deps table Module dependencies.
--- @param presets table Global models presets.
--- @param ram_getter function Resolves RAM requirements.
--- @return table The Ollama manager instance.
function M.new(deps, presets, ram_getter)
	local obj = {}
	local requirement_registry = RequirementRegistry.new({
		backend = "Ollama",
		require_owned = deps.script_control ~= nil,
	})
	local maintenance_capability = requirement_registry.create_owner(
		"Ollama model maintenance")
	local maintenance_registration_required = type(deps.script_control) == "table"
		and type(deps.script_control.register_pause_owner) == "function"
	local maintenance_registered = maintenance_registration_required ~= true
	-- Set before joining descendants and clear only after the same capability has
	-- no physical cleanup debt. This keeps admission closed across a failed PAUSE
	-- rollback whose exact task/timer has not reported settlement yet.
	local maintenance_pause_owned = false
	local maintenance_pause_settled = false

	local function release_requirement_task(owner)
		if type(owner) ~= "table" or owner.settled == true then return false end
		owner.settled = true
		local task = owner.task
		if task ~= nil then _active_tasks[task] = nil end
		if type(owner.release_slot) == "function" then owner.release_slot(task) end
		if owner.requirement_registered == true
			and type(owner.requirement_lifecycle) == "table"
			and type(owner.requirement_lifecycle.settle) == "function" then
			owner.requirement_registered = false
			owner.requirement_lifecycle.settle(owner)
		end
		return true
	end

	local function requirement_task_proven_not_running(task, label)
		local ok_method, method = xpcall(function()
			return task and task.isRunning
		end, debug.traceback)
		if not ok_method or type(method) ~= "function" then return false end
		local ok_running, running = xpcall(function()
			return method(task)
		end, debug.traceback)
		if not ok_running then
			Logger.error(LOG, "%s running-state probe raised: %s.",
				tostring(label), tostring(running))
		end
		return ok_running == true and running == false
	end

	local function cancel_requirement_task(owner, label)
		if type(owner) ~= "table" or owner.settled == true then return true end
		owner.authorized = false
		if owner.termination_accepted == true then return false end
		local task = owner.task
		local ok, result = xpcall(function()
			if task == nil or type(task.terminate) ~= "function" then return false end
			return task:terminate()
		end, debug.traceback)
		if owner.settled == true then return true end
		if not ok or result == false or result == nil then
			Logger.error(LOG, "%s termination refused; exact handle retained: %s.",
				tostring(label), tostring(result))
			return false
		end
		owner.termination_accepted = true
		return false
	end

	local function cancel_task(task_key)
		local t = deps.active_tasks and deps.active_tasks[task_key]
		if not t then return true end
		if type(t.terminate) ~= "function" then
			Logger.error(LOG, "Cannot cancel task '%s': terminate() is unavailable.", tostring(task_key))
			return false
		end
		local ok, result = Logger.callback(LOG, "Cancel task " .. tostring(task_key), function()
			return t:terminate()
		end)
		if not ok or result == false or result == nil then
			Logger.error(LOG, "Cancellation of task '%s' was refused: %s.",
				tostring(task_key), tostring(result))
			return false
		end
		-- Native hs.task:terminate() returns the task userdata when SIGTERM was
		-- accepted. That is a signal request, not process settlement; the exact slot
		-- stays owned until its completion callback clears it.
		return true
	end

	local function cancel_pull_and_upgrade()
		local pull_ok = cancel_task("ollama_pull")
		local upgrade_ok = cancel_task("ollama_upgrade")
		return pull_ok == true and upgrade_ok == true
	end

	local function maintenance_admitted()
		if maintenance_registered ~= true then return false end
		if maintenance_pause_owned == true then return false end
		if maintenance_registration_required ~= true then return true end
		local control = deps.script_control
		if type(control.is_paused) ~= "function"
			or type(control.is_pause_transition_pending) ~= "function" then
			return false
		end
		local paused_ok, paused = xpcall(control.is_paused, debug.traceback)
		local pending_ok, pending = xpcall(
			control.is_pause_transition_pending, debug.traceback)
		return paused_ok == true and paused == false
			and pending_ok == true and pending == false
	end

	local function begin_maintenance(label)
		if maintenance_admitted() ~= true then
			Logger.debug(LOG, "%s rejected by model-maintenance pause admission.", label)
			return nil
		end
		local operation, reason = requirement_registry.begin(maintenance_capability)
		if operation == nil then
			Logger.error(LOG, "%s ownership acquisition refused: %s.",
				label, tostring(reason))
		end
		return operation
	end

	if maintenance_registration_required then
		local maintenance_owner = {
			pause = function()
				maintenance_pause_owned = true
				local settled = requirement_registry.pause(maintenance_capability)
				maintenance_pause_settled = settled == true
				return settled == true
			end,
			resume = function()
				-- A rollback may ask to reopen ACTIVE immediately after pause() retained
				-- an ambiguous native owner. Refuse without re-signalling it; the retained
				-- PAUSE step is the sole retry edge for that identical capability.
				if maintenance_pause_settled ~= true then return false end
				maintenance_pause_owned = false
				maintenance_pause_settled = false
				return true
			end,
		}
		local registered_ok, registered = xpcall(function()
			return deps.script_control.register_pause_owner(
				"ollama_model_maintenance", maintenance_owner)
		end, debug.traceback)
		maintenance_registered = registered_ok == true and registered == true
		if maintenance_registered ~= true then
			Logger.error(LOG, "Ollama model-maintenance pause-owner registration refused: %s.",
				tostring(registered))
		end
	end

	local function owns_progress_ui(owner)
		if owner.ui_session == nil then return false end
		local active_ok, active = Logger.callback(LOG,
			"Ollama progress visibility", download_window.is_active)
		local session_ok, session = Logger.callback(LOG,
			"Ollama progress session", download_window.session_id)
		local owned = active_ok and active == true and session_ok and session == owner.ui_session
		if not owned and owner.ui_discard_reported ~= true then
			owner.ui_discard_reported = true
			Logger.debug(LOG, "Discarding stale Ollama presentation updates (session=%d).", owner.ui_session)
		end
		return owned
	end

	local function show_progress_ui(owner, title, terminal_cmd, initial_message, cancel_cb, retry_cb)
		owner.ui_session = nil
		if not download_window or type(download_window.session_id) ~= "function"
			or type(download_window.is_active) ~= "function" then
			Logger.error(LOG, "Ollama progress window requires session ownership APIs.")
			return false
		end
		local prior_ok, prior_session = Logger.callback(LOG,
			"Ollama progress prior session", download_window.session_id)
		if not prior_ok or type(prior_session) ~= "number" or prior_session < 0
			or prior_session % 1 ~= 0 then return false end
		local shown_ok, shown = Logger.callback(LOG, "Ollama progress show", download_window.show, {
			kind = "ollama_model",
			model = title,
			terminal_cmd = terminal_cmd,
			on_abort = deps.mark_download_aborted,
			on_cancel = cancel_cb or cancel_pull_and_upgrade,
			on_retry_start = deps.clear_download_abort,
			on_retry = retry_cb,
		})
		if not shown_ok or shown ~= true then return false end
		local session_ok, session = Logger.callback(LOG,
			"Ollama progress session acquisition", download_window.session_id)
		if not session_ok or session ~= prior_session + 1 then
			Logger.error(LOG, "Ollama progress window returned no valid operation session.")
			return false
		end
		owner.ui_session = session
		if type(initial_message) == "string" and initial_message ~= "" then
			if owns_progress_ui(owner) then
				pcall(download_window.update, 0, nil, nil, initial_message)
			end
		end
		return true
	end

	local function update_progress_ui(owner, pct, message, bytes_done, bytes_total)
		if not owns_progress_ui(owner) then return end
		if type(message) ~= "string" or message == "" then return end
		pcall(download_window.update, tonumber(pct) or 0, bytes_done, bytes_total, message)
	end

	--- The byte counts of the managed pull's last "OLLAMA_PULL_BYTES <done> <total>"
	--- line (managed_ollama_pull.py), or nil when the chunk carries none.
	--- @param text string Sanitized stream chunk.
	--- @return number|nil done, number|nil total
	local function last_pull_bytes(text)
		local done, total
		for d, t in text:gmatch("OLLAMA_PULL_BYTES (%d+) (%d+)") do
			done, total = tonumber(d), tonumber(t)
		end
		if not done or not total or total <= 0 or done > total then return nil, nil end
		return done, total
	end

	local function complete_progress_ui(owner, success, title, error_kind)
		if not owns_progress_ui(owner) then return end
		pcall(download_window.complete, success == true, title, error_kind)
	end

	local function sanitize_terminal_stream(raw)
		if type(raw) ~= "string" or raw == "" then return "" end
		
		-- Remove all ANSI escape sequences and control characters systematically
		local clean = raw
		
		-- SCE[0-9;?]*[a-zA-Z] - Standard CSI sequences (cursor, erase, etc)
		clean = clean:gsub("\27%[[%d;?]*[%a]", "")
		
		-- ESC[0-9;?]*m - Color/style codes
		clean = clean:gsub("\27%[[^m]*m", "")
		
		-- ESC] ... BEL - OSC sequences (title, etc)
		clean = clean:gsub("\27%][^\7]*\7", "")
		
		-- ESC ( or ESC ) - Charset selection
		clean = clean:gsub("\27[()][%w]", "")
		
		-- All remaining ESC sequences with non-standard endings
		clean = clean:gsub("\27[^[].-[\128-\255]", "")
		
		-- Remove ALL control characters including CR, but preserve LF (10) and TAB (9)
		-- This handles invisible spinners, progress markers, etc.
		clean = clean:gsub("[\0-\8\11-\31\127]", "")
		
		-- Remove carriage returns explicitly (common in progress bars)
		clean = clean:gsub("\r", "")
		
		-- Clean up redundant whitespace
		clean = clean:gsub("[ \t]+\n", "\n")             -- Trailing spaces/tabs
		clean = clean:gsub("\n[ \t]*\n", "\n")           -- Blank lines
		
		return clean
	end


	-- One manager instance owns one readiness transaction. Callers join this
	-- single-flight operation with independent freshness predicates and terminal
	-- callbacks; a rapid A -> B switch therefore cannot launch two Ollama daemons.
	local readiness_operation = nil

	--- Ensures the Ollama daemon is running, starts it otherwise.
	--- @param on_ready function Callback executed when ready.
	--- @param on_fail function Callback executed when failed.
	--- @param opts table|nil Operation options, including the live generation predicate.
	--- @return boolean accepted True when the waiter joined or owned the readiness operation.
	local function ensure_ollama_running(on_ready, on_fail, opts)
		local requirement_lifecycle = type(opts) == "table"
			and opts._requirement_lifecycle or nil
		local waiter = {
			is_current = type(opts) == "table" and opts.is_current or function() return true end,
			on_ready = on_ready,
			on_fail = on_fail,
			terminal_sent = false,
			requirement_lifecycle = requirement_lifecycle,
			requirement_registered = false,
			-- The caller turns a failed start into its own error, which names the fix
			reports_unreachable = type(opts) == "table" and opts.reports_unreachable == true,
		}

		local function waiter_is_current(candidate)
			local ok, current = Logger.callback(LOG,
				"Ollama readiness waiter freshness check", candidate.is_current)
			return ok == true and current == true
		end

		local function settle_waiter(candidate, ready, reason)
			if candidate.terminal_sent then return false end
			candidate.terminal_sent = true
			local callback = ready and candidate.on_ready or candidate.on_fail
			if type(callback) ~= "function" then return true end
			local label = ready and "Ollama daemon ready" or "Ollama daemon failure"
			local ok, result
			if ready then
				ok, result = Logger.callback(LOG, label, callback)
			else
				ok, result = Logger.callback(LOG, label, callback, reason)
			end
			return ok == true and result ~= false
		end

		if not waiter_is_current(waiter) then
			settle_waiter(waiter, false, "stale")
			return false
		end

		local existing = readiness_operation
		if existing ~= nil and existing.terminal_sent == true then
			settle_waiter(waiter, false, "prior_readiness_unsettled")
			return false
		end
		if existing ~= nil then
			existing.waiters[#existing.waiters + 1] = waiter
			if type(existing.attach_requirement_waiter) == "function"
				and existing.attach_requirement_waiter(waiter) ~= true then
				settle_waiter(waiter, false, "requirement_owner_adoption_refused")
				return false
			end
			return true
		end

		local operation = {
			command = nil,
			retry_timer = nil,
			retries = 0,
			restart_requested = false,
			terminal_sent = false,
			settled = false,
			waiters = {waiter},
			requirement_waiters = {},
		}
		readiness_operation = operation

		local function owns_operation()
			return readiness_operation == operation and operation.terminal_sent ~= true
		end

		local release_operation
		local function release_retry_timer(owner)
			if type(owner) ~= "table" or owner.settled == true then return true end
			if owner.acquiring == true then return false end
			local handle = owner.handle
			if type(handle) == "table" and handle.timer ~= nil then return false end
			owner.settled = true
			if operation.retry_timer == owner then operation.retry_timer = nil end
			if type(release_operation) == "function" then release_operation() end
			return true
		end

		local function observe_retry_timer(owner)
			if type(owner) ~= "table" or owner.settled == true then return true end
			if owner.observer_attached == true then return true end
			local handle = owner.handle
			if type(handle) ~= "table" then return false end
			-- Publish before registration because onSettled() may deliver inline
			owner.observer_attached = true
			local observed_ok, observed = xpcall(function()
				return TimerScheduler.onSettled(handle, function()
					owner.observer_attached = false
					owner.native_settled = true
					if owner.delivery_requested == true
						and type(owner.deliver) == "function" then
						owner.deliver()
					elseif owner.cancel_requested == true
						or owner.acquisition_valid ~= true then
						release_retry_timer(owner)
					end
				end)
			end, debug.traceback)
			if observed_ok ~= true or observed ~= true then
				owner.observer_attached = false
				return false
			end
			return true
		end

		local function cancel_retry_timer()
			local owner = operation.retry_timer
			if not owner then return true end
			owner.cancel_requested = true
			if owner.acquiring == true then return false end
			local handle = owner.handle
			if type(handle) ~= "table" or handle.timer == nil then
				return release_retry_timer(owner)
			end
			local ok, cancelled = Logger.callback(LOG,
				"Ollama readiness retry timer cancellation", TimerScheduler.cancel, handle)
			if ok == true and cancelled == true then
				return release_retry_timer(owner)
			end
			Logger.error(LOG, "Ollama readiness retry timer refused cancellation; exact handle retained.")
			observe_retry_timer(owner)
			return false
		end

		local function release_requirement_waiter(candidate)
			if operation.requirement_waiters[candidate] ~= true then return false end
			operation.requirement_waiters[candidate] = nil
			if candidate.requirement_registered == true
				and type(candidate.requirement_lifecycle) == "table"
				and type(candidate.requirement_lifecycle.settle) == "function" then
				candidate.requirement_registered = false
				candidate.requirement_lifecycle.settle(candidate)
			end
			return true
		end

		release_operation = function()
			if operation.settled == true then return true end
			if operation.command ~= nil or operation.retry_timer ~= nil then return false end
			operation.settled = true
			if readiness_operation == operation then readiness_operation = nil end
			local requirement_waiters = {}
			for candidate in pairs(operation.requirement_waiters) do
				requirement_waiters[#requirement_waiters + 1] = candidate
			end
			for _, candidate in ipairs(requirement_waiters) do
				release_requirement_waiter(candidate)
			end
			return true
		end

		local function settle_operation(ready, reason)
			if operation.terminal_sent then return false end
			operation.terminal_sent = true
			if operation.retry_timer ~= nil then cancel_retry_timer() end
			local delivered = false
			local all_accepted = true
			local waiters = operation.waiters
			operation.waiters = {}
			-- Release the exact readiness owner before invoking business callbacks.
			-- A callback may synchronously start a successor requirement; keeping the
			-- terminal predecessor published until after delivery would reject that
			-- legitimate re-entry as `prior_readiness_unsettled`.
			release_operation()
			for _, candidate in ipairs(waiters) do
				if not candidate.terminal_sent then
					local candidate_ready = ready and waiter_is_current(candidate)
					local candidate_reason = reason
					if ready and not candidate_ready then candidate_reason = "stale" end
					if not ready and not waiter_is_current(candidate) then candidate_reason = "stale" end
					delivered = true
					if settle_waiter(candidate, candidate_ready, candidate_reason) ~= true then
						all_accepted = false
					end
				end
			end
			return delivered and all_accepted
		end

		local function observe_command_settlement(command)
			if operation.command_observed == command then return true end
			if type(command) ~= "table" or type(command.onSettled) ~= "function" then
				return false
			end
			local observed = command.onSettled(function()
				if operation.command == command then operation.command = nil end
				if operation.command_observed == command then
					operation.command_observed = nil
				end
				release_operation()
			end)
			if observed == true and operation.command == command then
				operation.command_observed = command
			end
			return observed == true
		end

		local function cancel_owned_command()
			local command = operation.command
			if command == nil then return true end
			if type(command.isSettled) == "function" and command.isSettled() == true then
				if operation.command == command then operation.command = nil end
				return true
			end
			if type(command.terminate) ~= "function" then return false end
			local ok, accepted, state = xpcall(function()
				return command.terminate()
			end, debug.traceback)
			if operation.command ~= command then return true end
			if type(command.isSettled) == "function" and command.isSettled() == true then
				operation.command = nil
				return true
			end
			observe_command_settlement(command)
			if not ok or accepted ~= true or state ~= "settled" then return false end
			operation.command = nil
			return true
		end

		local function has_current_waiter(excluded)
			for _, candidate in ipairs(operation.waiters) do
				if candidate ~= excluded and not candidate.terminal_sent
					and waiter_is_current(candidate) then
					return true
				end
			end
			return false
		end

		local function cancel_exact_operation(reason)
			if operation.terminal_sent ~= true then
				operation.terminal_sent = true
				for _, candidate in ipairs(operation.waiters) do
					if not candidate.terminal_sent then
						settle_waiter(candidate, false, reason or "stale")
					end
				end
			end
			local timer_settled = cancel_retry_timer()
			local command_settled = cancel_owned_command()
			release_operation()
			return timer_settled == true and command_settled == true
				and operation.settled == true
		end

		operation.attach_requirement_waiter = function(candidate)
			local lifecycle = candidate.requirement_lifecycle
			if type(lifecycle) ~= "table" or type(lifecycle.adopt) ~= "function" then
				return true
			end
			operation.requirement_waiters[candidate] = true
			candidate.pause_join = function()
				if candidate.requirement_registered ~= true then return true end
				candidate.terminal_sent = true
				if has_current_waiter(candidate) then
					release_requirement_waiter(candidate)
					return true
				end
				cancel_exact_operation("script_paused")
				return candidate.requirement_registered ~= true
			end
			if lifecycle.adopt(candidate, candidate.pause_join,
				"Ollama requirement readiness") ~= true then
				operation.requirement_waiters[candidate] = nil
				return false
			end
			candidate.requirement_registered = true
			return true
		end

		local function retain_current_waiters()
			if not owns_operation() then return false end
			local limit = #operation.waiters
			for index = 1, limit do
				local candidate = operation.waiters[index]
				if not candidate.terminal_sent and not waiter_is_current(candidate) then
					settle_waiter(candidate, false, "stale")
				end
			end
			for _, candidate in ipairs(operation.waiters) do
				if not candidate.terminal_sent then return true end
			end
			cancel_exact_operation("stale")
			return false
		end

		--- Posts the generic "Ollama failed" notice, unless every waiter turns the
		--- failure into its own error with the fix: two notices would say one thing.
		--- @param message_key string Locale key of the notice body.
		--- @return boolean reported True when the callers report the failure.
		local function notify_start_failure(message_key)
			local reported = #operation.waiters > 0
			for _, candidate in ipairs(operation.waiters) do
				if candidate.reports_unreachable ~= true then reported = false end
			end
			if reported then
				Logger.debug(LOG, "Ollama start failure (%s) is reported by its caller.", message_key)
				return true
			end
			pcall(notifications.notify, i18n.get("ollama.fail_title"), i18n.get(message_key), "error")
			return false
		end

		local start_probe
		local start_restart
		local schedule_retry

		local function start_owned_command(label, executable, args, on_done, refusal_reason)
			if not retain_current_waiters() then return false end
			if operation.command ~= nil then
				Logger.error(LOG, "%s refused because another readiness command is still owned.", label)
				settle_operation(false, "readiness_command_overlap")
				return false
			end

			local command
			local start_in_progress = true
			local pending_completion = nil
			local function finish_command(exit_code, stdout, stderr)
				if operation.command ~= command then return false end
				operation.command = nil
				if not retain_current_waiters() then return false end
				local done_ok, done_result = Logger.callback(LOG,
					label .. " completion", on_done, exit_code, stdout, stderr)
				if not done_ok then
					settle_operation(false, label .. "_callback_failed")
					return false
				end
				if done_result == false and owns_operation() then
					settle_operation(false, label .. "_completion_refused")
				end
				return done_result ~= false
			end
			local built_ok, candidate = Logger.callback(LOG, label .. " construction",
				ShellRunner.spawn, executable, args, function(exit_code, stdout, stderr)
					-- A hostile/native-faithful task double may deliver completion from
					-- inside :start() before :start() reports whether acquisition
					-- committed.  Buffer that completion until the exact true result;
					-- otherwise downstream model work can start and then be contradicted
					-- by a start-refusal terminal from this same command.
					if start_in_progress then
						if pending_completion == nil then
							pending_completion = table.pack(exit_code, stdout, stderr)
						end
						return true
					end
					return finish_command(exit_code, stdout, stderr)
				end)
			if not built_ok or type(candidate) ~= "table" or type(candidate.start) ~= "function" then
				settle_operation(false, refusal_reason)
				return false
			end

			command = candidate
			operation.command = command
			local start_ok, started = Logger.callback(LOG, label .. " start", command.start)
			start_in_progress = false
			if not start_ok or started ~= true then
				if type(command.isSettled) == "function" and command.isSettled() == true then
					if operation.command == command then operation.command = nil end
				else
					observe_command_settlement(command)
				end
				settle_operation(false, refusal_reason)
				return false
			end
			if pending_completion ~= nil then
				return finish_command(table.unpack(pending_completion, 1, pending_completion.n))
			end
			return true
		end

		schedule_retry = function()
			if not retain_current_waiters() then return false end
			if operation.retry_timer ~= nil then
				Logger.error(LOG, "Ollama readiness retry refused because a timer is already owned.")
				settle_operation(false, "retry_timer_overlap")
				return false
			end

			local owner = {
				handle = nil,
				acquiring = true,
				cancel_requested = false,
				acquisition_valid = false,
				delivery_requested = false,
				delivery_seen = false,
				delivery_during_acquisition = false,
				native_settled = false,
				settled = false,
			}
			operation.retry_timer = owner
			owner.deliver = function()
				if owner.delivery_seen == true or operation.retry_timer ~= owner then
					return false
				end
				owner.delivery_requested = true
				if owner.acquiring == true then
					owner.delivery_during_acquisition = true
					return false
				end
				local handle = owner.handle
				if type(handle) == "table" and handle.timer ~= nil then
					observe_retry_timer(owner)
					return false
				end
				owner.delivery_seen = true
				owner.settled = true
				operation.retry_timer = nil
				if owner.acquisition_valid ~= true
					or owner.cancel_requested == true or not owns_operation() then
					release_operation()
					return false
				end
				if not retain_current_waiters() then
					release_operation()
					return false
				end
				operation.retries = operation.retries + 1
				return start_probe(true)
			end
			local timer_ok, candidate, committed = Logger.callback(LOG,
				"Ollama readiness retry timer", TimerScheduler.after,
				OLLAMA_READINESS_RETRY_DELAY_SEC, function()
					return owner.deliver()
				end)
			if type(candidate) == "table" then owner.handle = candidate end
			owner.acquiring = false
			local acquisition_committed = timer_ok == true
				and type(candidate) == "table" and committed == true
				and candidate.timer ~= nil and operation.retry_timer == owner
				and owner.delivery_during_acquisition ~= true
				and owner.cancel_requested ~= true and owns_operation()
			if acquisition_committed ~= true then
				owner.cancel_requested = true
				if operation.terminal_sent == true then
					cancel_retry_timer()
				else
					settle_operation(false, "retry_timer_refused")
				end
				return false
			end
			owner.acquisition_valid = true
			observe_retry_timer(owner)
			return true
		end

		start_restart = function()
			-- Delegate to the same foreground daemon owner as ordinary inference.
			-- This readiness transaction owns only unpublished startup, not a
			-- detached shell or permission to stop an external Ollama service.
			local ApiOllama = require("ai.engine.api.ollama")
			local accepted = ApiOllama.ensure_running({
				is_authorized = function()
					return owns_operation() and retain_current_waiters()
				end,
				on_acquired = function(handle)
					if not owns_operation() or not retain_current_waiters() then return false end
					operation.command = handle
					if observe_command_settlement(handle) ~= true then return false end
					return owns_operation() and operation.command == handle
				end,
				on_settled = function(published, reason)
					if not owns_operation() then return end
					if published ~= true then
						notify_start_failure(reason == Errors.OLLAMA_EXTERNAL_RUNTIME_MANUAL
							and "ollama.external_manual_start_body" or "ollama.daemon_fail")
						-- Native pre-publication exit retains the established unreachable
						-- readiness class; ownership/manual refusals keep their reason.
						settle_operation(false, reason == Errors.OLLAMA_SERVER_EXITED_BEFORE_PUBLICATION
							and "restart_failed" or reason or "restart_failed")
						return
					end
					-- Exact READY publication transfers the retained daemon lifetime
					-- to ApiOllama; the manager now owns its existing HTTP probe only.
					operation.command = nil
					operation.command_observed = nil
					if retain_current_waiters() then schedule_retry() end
				end,
			})
			if accepted ~= true and owns_operation() then
				settle_operation(false, "restart_refused")
			end
			return accepted == true
		end

		start_probe = function(is_retry)
			return start_owned_command("Ollama readiness probe", CURL_BIN,
				{"-s", "--max-time", tostring(OLLAMA_READINESS_PROBE_TIMEOUT_SEC),
					OllamaEndpoint.get_base_url() .. "/api/version"},
				function(exit_code, stdout)
					if exit_code == 0 and type(stdout) == "string"
						and stdout:find('"version"', 1, true) then
						return settle_operation(true)
					end
					if not is_retry and not operation.restart_requested then
						operation.restart_requested = true
						pcall(notifications.notify, i18n.get("ollama.starting_title"),
							i18n.get("ollama.service_stopped"), "info")
						return start_restart()
					end
					if operation.retries < OLLAMA_READINESS_MAX_RETRIES then return schedule_retry() end
					if notify_start_failure("ollama.start_fail") then
						-- The caller's error names the fix; this is its log line
						Logger.warn(LOG, "Ollama daemon stayed unavailable after %d readiness probes.",
							OLLAMA_READINESS_MAX_RETRIES)
					else
						Logger.error(LOG, "Ollama daemon stayed unavailable after %d readiness probes.",
							OLLAMA_READINESS_MAX_RETRIES)
					end
					settle_operation(false, "readiness_timeout")
					return false
				end, "readiness_probe_start_refused")
		end

		if operation.attach_requirement_waiter(waiter) ~= true then
			settle_operation(false, "requirement_owner_adoption_refused")
			return false
		end
		return start_probe(false)
	end

	local function get_ollama_repo(model_name)
		for _, provider in ipairs(presets) do
			for _, family in ipairs(provider.families or {}) do
				for _, m in ipairs(family.models or {}) do
					if m.name == model_name and m.urls and m.urls.ollama then
						local url = m.urls.ollama
						local repo = url:gsub("^https?://ollama%.com/library/", "")
						repo = repo:gsub("^https?://ollama%.com/", "")
						return repo
					end
				end
			end
		end
		return model_name
	end

	local function needs_ollama_upgrade(output)
		if type(output) ~= "string" or output == "" then return false end
		local s = output:lower()
		if s:find("requires a newer version of ollama", 1, true) then return true end
		if s:find("please download the latest version", 1, true) then return true end
		if s:find("412", 1, true) and s:find("newer version", 1, true) then return true end
		return false
	end


	local _installed_cache = nil
	local _installed_cache_time = 0
	local INSTALLED_CACHE_TTL = 30  -- Cache valid for 30s; avoids repeated 'ollama list' on same menu open
	local _installed_loading = false
	local _installed_refresh_owner = nil
	local _initial_refresh_timer_owner = nil

	--- Refreshes the installed models cache asynchronously (fire-and-forget).
	local function refresh_installed_async()
		-- The zero-delay warmup owns this identical cache refresh until its timer
		-- settles. A menu read during a refused one-shot self-stop may return stale
		-- cache, but it cannot launch a sibling refresh around that live capability.
		if type(_initial_refresh_timer_owner) == "table"
			and _initial_refresh_timer_owner.settled ~= true then
			return true
		end
		if _installed_loading then
			-- A refused/mutated start deliberately keeps the loading slot and its
			-- exact task pinned. A later menu read is the natural retry edge for
			-- that same cleanup capability, never permission to launch a sibling.
			local retained = _installed_refresh_owner
			if type(retained) == "table" and retained.settled ~= true
				and retained.authorized ~= true then
				cancel_requirement_task(retained,
					"Ollama installed-model refresh cleanup retry")
			end
			return true
		end
		local operation = begin_maintenance("Ollama installed-model refresh")
		if operation == nil then return false end
		_installed_loading = true
		-- Ollama is optional: it is installed only once its backend is chosen
		-- (project-macos-ai-runtimes-install-on-selection). Without it no model is
		-- installed, which is the answer, not a failure: this refresh runs at every
		-- start, and an ERROR here opened the error window on every Mac without
		-- Ollama (hardening-a-startup-zero-error).
		local bin = get_ollama_path()
		if not bin then
			_installed_cache = {}
			_installed_cache_time = hs.timer.secondsSinceEpoch()
			_installed_loading = false
			operation.finish(nil, "Ollama installed-model refresh without Ollama")
			Logger.debug(LOG, "Installed Ollama models: none, Ollama is not installed.")
			return true
		end
		-- hs.task is non-blocking unlike hs.execute.
		-- Pinned to _active_tasks so the GC cannot SIGTERM it before the callback
		-- fires and resets _installed_loading — a GC kill would deadlock the lock.
		local owner = {
			task = nil,
			authorized = true,
			start_committed = false,
			dispatching = true,
			pending_terminal = nil,
			settled = false,
			termination_accepted = false,
			requirement_lifecycle = operation.lifecycle,
			requirement_registered = false,
		}
		owner.release_slot = function(task)
			if _installed_refresh_owner == owner then _installed_refresh_owner = nil end
			if task == owner.task then _installed_loading = false end
		end
		local task
		local function finish_refresh(code, stdout)
			if owner.settled == true then return false end
			local authorized = owner.authorized == true
				and owner.start_committed == true
				and operation.is_authorized() == true
			release_requirement_task(owner)
			operation.finish(nil, "Ollama installed-model refresh terminal")
			if authorized ~= true then return false end
			local installed = {}
			if code == 0 and type(stdout) == "string" then
				for line in stdout:gmatch("[^\r\n]+") do
					local name = line:match("^(%S+)")
					if name and name ~= "NAME" then installed[name] = true end
				end
			end
			_installed_cache = installed
			_installed_cache_time = hs.timer.secondsSinceEpoch()
			return true
		end
		task = TaskLifecycle.native("Ollama installed-model refresh", bin, function(...)
			if owner.dispatching == true then
				if owner.pending_terminal == nil then
					owner.pending_terminal = table.pack(...)
				end
				return true
			end
			return finish_refresh(...)
		end, {"list"})
		owner.task = task
		if task then
			_installed_refresh_owner = owner
			_active_tasks[task] = true
			owner.pause_join = function()
				return cancel_requirement_task(owner,
					"Ollama installed-model refresh pause")
			end
			if operation.lifecycle.adopt(owner, owner.pause_join,
				"Ollama installed-model refresh") ~= true then
				owner.authorized = false
				if requirement_task_proven_not_running(task,
					"Ollama refresh adoption refusal") then
					release_requirement_task(owner)
				else
					cancel_requirement_task(owner,
						"Ollama refresh adoption refusal")
				end
				operation.finish(nil, "Ollama refresh adoption refusal")
				return false
			end
			owner.requirement_registered = true
			local start_ok, started = xpcall(function()
				return TaskLifecycle.start(task, "Ollama installed-model refresh")
			end, debug.traceback)
			owner.dispatching = false
			if start_ok ~= true or started ~= true then
				if start_ok ~= true then
					Logger.error(LOG,
						"Ollama installed-model refresh start raised; exact task retained: %s.",
						tostring(started))
				end
				owner.authorized = false
				if owner.pending_terminal ~= nil then
					local terminal = owner.pending_terminal
					owner.pending_terminal = nil
					finish_refresh(table.unpack(terminal, 1, terminal.n))
				elseif requirement_task_proven_not_running(task,
					"Ollama installed-model refresh start refusal") then
					release_requirement_task(owner)
				else
					cancel_requirement_task(owner,
						"Ollama installed-model refresh start refusal")
				end
				operation.finish(nil, "Ollama installed-model refresh start refusal")
				return false
			end
			owner.start_committed = true
			if operation.is_authorized() ~= true then
				owner.authorized = false
				cancel_requirement_task(owner,
					"Ollama installed-model refresh post-start fence")
				operation.finish(nil, "Ollama installed-model refresh revoked")
				return false
			end
			if owner.pending_terminal ~= nil then
				local terminal = owner.pending_terminal
				owner.pending_terminal = nil
				return finish_refresh(table.unpack(terminal, 1, terminal.n))
			end
			return true
		else
			owner.dispatching = false
			owner.settled = true
			_installed_loading = false
			operation.finish(nil, "Ollama installed-model refresh construction refusal")
			return false
		end
	end

	--- Whether the user switched the AI on. With it off nothing of Ollama runs:
	--- a menu build used to start `ollama list` on every Mac (ai-off-inert-macos).
	--- @return boolean
	local function ai_enabled()
		return type(deps.state) == "table" and deps.state.llm_enabled == true
	end

	function obj.get_installed_models()
		local now = hs.timer.secondsSinceEpoch()
		-- Return cached result if still valid
		if _installed_cache and (now - _installed_cache_time) < INSTALLED_CACHE_TTL then
			return _installed_cache
		end
		if not ai_enabled() then return _installed_cache or {} end
		-- Trigger async refresh for next menu open; return stale cache or empty table now
		refresh_installed_async()
		return _installed_cache or {}
	end

	--- The installed models the last `ollama list` read, nil before any read:
	--- the uninstall deletes them (OLL-11).
	--- @return table|nil names Sorted model names.
	function obj.installed_model_names()
		if type(_installed_cache) ~= "table" then return nil end
		return TableUtil.sorted_keys(_installed_cache)
	end

	--- Pre-warms the installed models cache under the same exact pause owner.
	local function schedule_initial_refresh()
		local operation = begin_maintenance("Ollama initial installed-model refresh")
		if operation == nil then return false end
		local owner = {
			handle = nil,
			acquiring = true,
			cancel_requested = false,
			authorized = true,
			start_committed = false,
			settled = false,
			delivery_requested = false,
			delivery_seen = false,
			delivery_during_acquisition = false,
		}
		_initial_refresh_timer_owner = owner
		local function release_owner()
			if owner.settled == true then return false end
			owner.settled = true
			if _initial_refresh_timer_owner == owner then
				_initial_refresh_timer_owner = nil
			end
			operation.lifecycle.settle(owner)
			return true
		end
		local deliver_owner
		local function observe_settlement()
			if owner.observer_attached == true then return true end
			if type(owner.handle) ~= "table" then return false end
			owner.observer_attached = true
			local observed_ok, observed = xpcall(function()
				return TimerScheduler.onSettled(owner.handle, function()
					owner.observer_attached = false
					if owner.delivery_requested == true then
						deliver_owner()
					else
						release_owner()
					end
				end)
			end, debug.traceback)
			if observed_ok ~= true or observed ~= true then
				owner.observer_attached = false
				return false
			end
			return true
		end
		deliver_owner = function()
			if owner.delivery_seen == true or owner.settled == true
				or owner.acquiring == true then
				return false
			end
			if type(owner.handle) == "table" and owner.handle.timer ~= nil then
				observe_settlement()
				return false
			end
			owner.delivery_seen = true
			local authorized = owner.authorized == true
				and owner.start_committed == true
				and operation.is_authorized() == true
			release_owner()
			operation.finish(nil, "Ollama initial installed-model refresh terminal")
			if authorized ~= true then return false end
			return refresh_installed_async()
		end
		local function cancel_owner()
			owner.authorized = false
			if owner.acquiring == true then
				owner.cancel_requested = true
				return false
			end
			if type(owner.handle) ~= "table" or owner.handle.timer == nil then
				if owner.delivery_requested == true then deliver_owner()
				else release_owner() end
				return true
			end
			local cancel_ok, settled = xpcall(function()
				return TimerScheduler.cancel(owner.handle)
			end, debug.traceback)
			if cancel_ok == true and settled == true then
				if owner.delivery_requested == true then deliver_owner()
				else release_owner() end
				return true
			end
			observe_settlement()
			return false
		end
		owner.pause_join = cancel_owner
		if operation.lifecycle.adopt(owner, owner.pause_join,
			"Ollama initial installed-model refresh") ~= true then
			owner.acquiring = false
			owner.authorized = false
			release_owner()
			operation.finish(nil, "Ollama initial refresh adoption refusal")
			return false
		end
		local timer_ok, handle_or_error, committed = xpcall(function()
			return TimerScheduler.after(0, function()
				owner.delivery_requested = true
				if owner.acquiring == true then
					owner.delivery_during_acquisition = true
					return false
				end
				return deliver_owner()
			end)
		end, debug.traceback)
		if timer_ok and type(handle_or_error) == "table" then
			owner.handle = handle_or_error
		end
		owner.acquiring = false
		if timer_ok ~= true or committed ~= true
			or type(owner.handle) ~= "table" or owner.handle.timer == nil
			or owner.delivery_during_acquisition == true
			or owner.cancel_requested == true or owner.authorized ~= true
			or operation.is_authorized() ~= true
			or _initial_refresh_timer_owner ~= owner then
			cancel_owner()
			operation.finish(nil, "Ollama initial refresh timer refusal")
			return false
		end
		owner.start_committed = true
		if owner.delivery_requested == true then return deliver_owner() end
		return true
	end

	-- With the AI off the first read after the switch-on refreshes the cache
	if ai_enabled() then schedule_initial_refresh() end

	local function check_model_loadable(target_model, on_success, on_fail, opts)
		local origin = OllamaEndpoint.get_base_url()
		local is_current = type(opts) == "table" and opts.is_current or function() return true end
		local requirement_lifecycle = type(opts) == "table"
			and opts._requirement_lifecycle or nil
		local terminal_sent = false
		local function settle(callback, label, ...)
			if terminal_sent then return false end
			terminal_sent = true
			if type(callback) ~= "function" then return true end
			local ok, result = Logger.callback(LOG, label, callback, ...)
			return ok and result ~= false
		end
		local function settle_failure(...)
			return settle(on_fail, "Ollama model-load failure", ...)
		end
		local function still_current()
			local ok, current = Logger.callback(LOG,
				"Ollama model-load freshness check", is_current)
			return ok == true and current == true
		end
		local function current_or_cancel()
			if still_current() and origin == OllamaEndpoint.get_base_url() then return true end
			settle_failure("stale", false)
			return false
		end

		if not current_or_cancel() then return false end
		if type(target_model) ~= "string" or target_model == "" then
			settle_failure("invalid_model", false)
			return false
		end

		local payload = {
			model = target_model,
			messages = {{ role = "user", content = "ok" }},
			stream = false,
			-- Its one token must not open a reasoning block
			think = require("ai.engine.api.thinking_families").ollama_think(target_model),
			options = {
				num_predict = 1,
				thinking_budget = 0,
			},
		}

		local ok_enc, body = pcall(hs.json.encode, payload)
		if not ok_enc or type(body) ~= "string" then
			settle_failure("encode_error", false)
			return false
		end

		if not current_or_cancel() then return false end
		local client = HttpClient.new()
		local requirement_registered = false
		local requirement_settled = false
		local function settle_requirement_client()
			if requirement_settled then return false end
			requirement_settled = true
			if requirement_registered and type(requirement_lifecycle) == "table"
				and type(requirement_lifecycle.settle) == "function" then
				requirement_registered = false
				requirement_lifecycle.settle(client)
			end
			return true
		end
		local function pause_requirement_client()
			local ok, settled = xpcall(client.cancel, debug.traceback)
			if ok == true and settled == true then
				settle_requirement_client()
				return true
			end
			return false
		end
		if type(requirement_lifecycle) == "table"
			and type(requirement_lifecycle.adopt) == "function" then
			if requirement_lifecycle.adopt(client, pause_requirement_client,
				"Ollama requirement loadability HTTP") ~= true then
				settle_failure("requirement_owner_adoption_refused", false)
				return false
			end
			requirement_registered = true
		end
		local accepted = client.post(origin .. "/api/chat",
			{ ["Content-Type"] = "application/json" }, body, function(result)
				if not current_or_cancel() then return end
				if type(result) == "table" and result.status == 200 then
					settle(on_success, "Ollama model-load success")
					return
				end

				local err_text = type(result) == "table"
					and type(result.body) == "string" and result.body or ""
				-- The rule the three drivers share: such a model is pulled once more.
				local load_error = LocalModelPolicy.load_failed(
					type(result) == "table" and result.status or nil, err_text)
				settle_failure(err_text, load_error)
			end)
		if type(client.onSettled) == "function" then
			client.onSettled(settle_requirement_client)
		end
		if accepted ~= true then
			pause_requirement_client()
			settle_failure("http_dispatch_refused", false)
			return false
		end
		return true
	end


	local pending_cleanup = setmetatable({}, { __mode = "k" })

	--- Joins cleanup only for the exact original pending managed pull or preparation.
	--- This API never retries a model, changes selection or publishes success.
	--- @param expected_task userdata|table Exact occupied original pull owner.
	--- @return boolean settled Cleanup was dispatched or pre-dispatch rollback settled.
	function obj.cleanup_pending_pull(expected_task)
		if expected_task == nil or type(deps.active_tasks) ~= "table"
			or deps.active_tasks.ollama_pull ~= expected_task then return false end
		local perform = pending_cleanup[expected_task]
		if type(perform) ~= "function" then return false end
		return perform()
	end

	function obj.pull_model(target_model, repo, on_success, on_cancel, opts)
		local is_current = type(opts) == "table" and opts.is_current or function() return true end
		local requirement_lifecycle = type(opts) == "table"
			and opts._requirement_lifecycle or nil
		local terminal_sent = false
		local owner = {
			cancel_requested = false,
			completion_seen = false,
			completion_dispatching = false,
			authorized = true,
			settled = false,
			task_settled = false,
			start_committed = false,
			termination_accepted = false,
			retry_timer = nil,
			retry_timer_observed = nil,
			retry_delivery_seen = false,
			retry_requested = false,
			retry_started = false,
			retry_acquiring = false,
			retry_cancel_requested = false,
			retry_acquisition_valid = false,
			retry_awaiting_delivery = false,
			requirement_lifecycle = requirement_lifecycle,
			requirement_registered = false,
		}
		local task
		local function settle(callback, label, ...)
			if terminal_sent then return false end
			terminal_sent = true
			if type(callback) ~= "function" then return true end
			local ok, result = Logger.callback(LOG, label, callback, ...)
			return ok and result ~= false
		end
		local function settle_cancel(...)
			return settle(on_cancel, "Ollama pull cancellation", ...)
		end
		local function still_current()
			local ok, current = Logger.callback(LOG,
				"Ollama pull freshness check", is_current)
			return ok == true and current == true
		end
		local function current_or_cancel()
			if owner.cancel_requested then return false end
			if still_current() then return true end
			settle_cancel("stale")
			return false
		end
		local function settle_success(...)
			if not current_or_cancel() then return false end
			return settle(on_success, "Ollama pull success", ...)
		end

		if not current_or_cancel() then return false end
		deps.active_tasks = deps.active_tasks or {}
		if deps.active_tasks["ollama_pull"] then
			Logger.warn(LOG, "Ollama pull for %s refused while another pull owns the slot.",
				tostring(target_model))
			settle_cancel("busy")
			return false
		end
		local bin, bin_source = require_ollama_path("pull a model")
		if not bin then
			pcall(notifications.notify, i18n.get("ollama.fail_title"),
				string.format(i18n.get("ollama.download_error"), tostring(target_model)), "error")
			settle_cancel("binary_unavailable")
			return false
		end
		local managed = type(bin_source) == "string"
			and bin_source == OllamaBinary.SOURCE_NATIVE_MANAGED
			and ManagedPullReceipt.handles(bin) == true
		local managed_handle
		local pull_executable, pull_arguments, pull_command
		if managed ~= true then
			-- `ollama pull` only asks the daemon to fetch. A daemon Ergopti did not
			-- start (Ollama.app, Homebrew, PATH) downloads with its own network
			-- settings, so refusing a PAC or WPAD route here only guaranteed that the
			-- model never came (issue #100); its own failure is reported instead.
			local foreign_daemon = RuntimeChoice.classify(bin_source) == "foreign"
			local network, network_err
			if foreign_daemon then
				network, network_err = NetworkEnv.prelude("OLLAMA-PULL")
			else
				-- The daemon Ergopti started runs without its proxy after a refused
				-- sign-in: the models on disk work, and only the pull is refused.
				local refusal_key, refusal = require("ai.engine.api.proxy_relay_receipt").pull_refusal()
				if refusal_key then
					Logger.error(LOG, "The Ollama model pull is refused: the proxy sign-in relay refused (%s).", refusal)
					pcall(notifications.notify, i18n.get("ollama.fail_title"), i18n.get(refusal_key), "error")
					settle_cancel("proxy_relay_refused")
					return false
				end
				-- The daemon Ergopti started reads only HTTPS_PROXY: a company PAC is
				-- resolved for the registry by the launcher instead of refusing the pull.
				network, network_err = NetworkEnv.opaque_prelude("OLLAMA-PULL",
					{ pac_probe_client = "ollama" })
			end
			if not network then
				Logger.error(LOG, "The Ollama model pull cannot start: %s.", tostring(network_err))
				settle_cancel("network_policy_missing")
				return false
			end
			-- This is the original pull task, not a separate preflight lifecycle.
			-- exec preserves its PID, cancellation, adoption and retry ownership.
			-- The daemon retains its existing static environment; this refuses an
			-- unsupported automatic route before asking that daemon to fetch.
			pull_command = network .. "exec " .. text_utils.shell_quote(bin)
				.. " pull " .. text_utils.shell_quote(repo)
		end
		local network_admission = NetworkAdmission.new()
		local pull_output = ""
		-- The head of the raw stderr, where the admission prints its PAC fallback marker.
		local pac_fallback_scan = ""
		local function scan_pac_fallback(stderr)
			if #pac_fallback_scan < 8192 then
				pac_fallback_scan = (pac_fallback_scan .. (stderr or "")):sub(1, 8192)
			end
		end
		local maybe_release_pull_owner
		local launch_retry
		local function settle_pull_task(callback_status)
			if owner.task_settled == true or owner.receipt_joining == true then return false end
			owner.receipt_joining = true
			if owner.start_attempted ~= true and managed_handle ~= nil then
				local rolled_back, closed = pcall(managed_handle.rollback)
				if not rolled_back or closed ~= true then
					owner.receipt_joining = false
					return false
				end
			end
			local join = owner.start_attempted == true
				and ManagedPullReceipt.retire or ManagedPullReceipt.rollback
			local joined, retired, refusal = pcall(join, task, callback_status)
			owner.receipt_joining = false
			if joined ~= true or retired ~= true then
				Logger.error(LOG, "Managed model pull retirement is pending (%s); exact task slot retained.",
					joined and tostring(refusal or "no reason given") or "the receipt check raised")
				return false
			end
			owner.task_settled = true
			if type(owner.release_task_pin) == "function" then
				owner.release_task_pin()
			else
				_active_tasks[task] = nil
			end
			pending_cleanup[task] = nil
			if deps.active_tasks["ollama_pull"] == task then
				deps.active_tasks["ollama_pull"] = nil
			end
			if owner.task == task then owner.task = nil end
			if type(maybe_release_pull_owner) == "function" then
				maybe_release_pull_owner()
			end
			return true
		end
		maybe_release_pull_owner = function()
			if owner.settled == true then return true end
			if owner.task_settled ~= true
				or owner.retry_timer ~= nil
				or owner.retry_acquiring == true
				or owner.retry_awaiting_delivery == true
				or owner.completion_dispatching == true
				or owner.cleanup ~= nil then
				return false
			end
			return release_requirement_task(owner)
		end
		local function observe_retry_timer(handle)
			if owner.retry_timer_observed == handle then return true end
			local ok, observed = Logger.callback(LOG,
				"Ollama pull retry settlement observation",
				TimerScheduler.onSettled, handle, function()
					if owner.retry_timer == handle then owner.retry_timer = nil end
					if owner.retry_timer_observed == handle then
						owner.retry_timer_observed = nil
					end
					if owner.retry_delivery_seen == true
						and owner.retry_acquisition_valid == true
						and type(launch_retry) == "function" then
						launch_retry()
					else
						maybe_release_pull_owner()
					end
				end)
			if ok == true and observed == true and owner.retry_timer == handle then
				owner.retry_timer_observed = handle
			end
			return ok == true and observed == true
		end
		local function cancel_retry_timer()
			owner.retry_acquisition_valid = false
			owner.retry_awaiting_delivery = false
			if owner.retry_acquiring == true then
				owner.retry_cancel_requested = true
				return false
			end
			local handle = owner.retry_timer
			if handle == nil then return true end
			local ok, settled = Logger.callback(LOG,
				"Ollama pull retry cancellation", TimerScheduler.cancel, handle)
			if ok == true and settled == true then
				if owner.retry_timer == handle then owner.retry_timer = nil end
				maybe_release_pull_owner()
				return true
			end
			observe_retry_timer(handle)
			Logger.error(LOG,
				"Ollama pull retry cancellation refused; exact timer retained.")
			return false
		end
		local function cancel_current_pull()
			if owner.task_settled == true then return true end
			if not task or deps.active_tasks["ollama_pull"] ~= task then return false end
			owner.cancel_requested = true
			owner.authorized = false
			if owner.termination_accepted == true then return true end
			if type(task.terminate) ~= "function" then
				Logger.error(LOG, "Ollama pull cancellation refused: terminate() is unavailable.")
				settle_cancel("termination_refused")
				complete_progress_ui(owner, false, target_model)
				return false
			end
			local ok, result = Logger.callback(LOG, "Ollama pull termination", function()
				return task:terminate()
			end)
			if owner.task_settled == true then return true end
			if not ok or result == false or result == nil then
				Logger.error(LOG, "Ollama pull cancellation was refused: %s.", tostring(result))
				settle_cancel("termination_refused")
				complete_progress_ui(owner, false, target_model)
				return false
			end
			owner.termination_accepted = true
			return true
		end

		launch_retry = function()
			if owner.retry_started == true then return false end
			if owner.retry_acquisition_valid ~= true then return false end
			owner.retry_started = true
			owner.retry_acquisition_valid = false
			owner.retry_awaiting_delivery = false
			owner.retry_timer = nil
			owner.retry_timer_observed = nil
			if not owns_progress_ui(owner) then
				maybe_release_pull_owner()
				return false
			end
			local detached = owner.retry_detached == true
			if not detached and not current_or_cancel() then
				maybe_release_pull_owner()
				return false
			end
			local accepted
			if detached then
				accepted = obj.pull_model(target_model, repo)
			else
				accepted = obj.pull_model(target_model, repo, on_success, on_cancel, opts)
			end
			maybe_release_pull_owner()
			return accepted == true
		end

		local function do_retry()
			if not owns_progress_ui(owner) then return false end
			if owner.cancel_requested then return false end
			-- A requirement ends with its failed pull and has had its answer: the
			-- button is then the user's own download, which no caller hears from
			local detached = terminal_sent and requirement_lifecycle ~= nil and not still_current()
			if not detached and not current_or_cancel() then return false end
			if owner.task_settled ~= true then return false end
			if deps.active_tasks and deps.active_tasks["ollama_pull"] then return false end
			if owner.retry_timer ~= nil or owner.retry_started == true then return false end
			owner.retry_detached = detached or nil
			owner.retry_delivery_seen = false
			owner.retry_cancel_requested = false
			owner.retry_acquisition_valid = false
			owner.retry_acquiring = true
			owner.retry_awaiting_delivery = true
			local retry_handle
			local ok, candidate, committed = Logger.callback(LOG,
				"Ollama pull retry timer", TimerScheduler.after, 0.05, function()
					if owner.retry_started == true then return false end
					owner.retry_delivery_seen = true
					if type(retry_handle) == "table" and retry_handle.timer ~= nil then
						-- TimerScheduler fenced user delivery, but a refused native stop
						-- remains exact cleanup debt. Its settlement observer launches the
						-- successor only after the identical timer is truly gone.
						return false
					end
					return launch_retry()
				end)
			if type(candidate) == "table" and candidate.timer ~= nil then
				owner.retry_timer = candidate
				observe_retry_timer(candidate)
			end
			owner.retry_acquiring = false
			local acquisition_committed = ok == true
				and type(candidate) == "table" and candidate.timer ~= nil
				and committed == true and owner.retry_timer == candidate
				and owner.retry_cancel_requested ~= true
				and owner.cancel_requested ~= true and owner.authorized == true
				and (detached or still_current())
			if acquisition_committed ~= true then
				owner.retry_awaiting_delivery = false
				cancel_retry_timer()
				maybe_release_pull_owner()
				return false
			end
			retry_handle = candidate
			owner.retry_acquisition_valid = true
			owner.retry_requested = true
			if owner.retry_delivery_seen == true and candidate.timer == nil then
				return launch_retry()
			end
			return true
		end
		
		show_progress_ui(owner, target_model, "ollama pull " .. text_utils.shell_quote(repo), i18n.get("ollama.downloading"), cancel_current_pull, do_retry)
		
		if not current_or_cancel() then return false end
		local start_in_progress = true
		local pending_completion = nil
		local pending_chunks = {}
		local function finish_pull(code, stdout, stderr)
			if owner.completion_dispatching == true or owner.receipt_joining == true then return false end
			if owner.completion_seen and (owner.task_settled == true
				or owner.callback_status ~= code) then return false end
			if deps.active_tasks["ollama_pull"] ~= task then return false end
			owner.completion_seen = true
			owner.callback_status = code
			owner.completion_dispatching = true
			local authorized = owner.authorized == true
				and owner.start_committed == true
			if settle_pull_task(code) ~= true then
				-- The helper's own refusal line is the only trace of why it left no
				-- retirement receipt (field run of 2026-10-30 20:47: nothing named it).
				local helper_said = ""
				local tail = pull_output .. sanitize_terminal_stream((stdout or "") .. (stderr or ""))
				for line in tail:gmatch("[^\r\n]+") do
					if line:match("%S") then helper_said = line end
				end
				Logger.error(LOG, "The Ollama pull of %s ended (code %s) but its task could not be settled; last output: %s.",
					tostring(target_model), tostring(code),
					helper_said ~= "" and helper_said:sub(1, 300) or "none")
				owner.authorized = false
				owner.completion_dispatching = false
				complete_progress_ui(owner, false, target_model)
				settle_cancel(owner.cancel_requested and "user_cancelled" or "process_failed")
				return false
			end
			local function finish_result(result)
				owner.completion_dispatching = false
				maybe_release_pull_owner()
				return result
			end
			if owner.cancel_requested then
				pcall(notifications.notify, i18n.get("ollama.cancelled_title"),
					i18n.get("ollama.download_cancelled"), "warning")
				complete_progress_ui(owner, false, target_model)
				settle_cancel("user_cancelled")
				return finish_result(false)
			end
			if not authorized then return finish_result(true) end
			local function abandon()
				complete_progress_ui(owner, code == 0, target_model)
				return finish_result(false)
			end
			if not current_or_cancel() then return abandon() end
			network_admission.push(stderr or "")
			scan_pac_fallback(stderr)
			local pac_fallback = NetworkAdmission.pac_fallback_stage(pac_fallback_scan)
			local network_receipt = network_admission.finish(code)
			local network_report
			if network_receipt then
				local reported, report = Logger.callback(LOG, "Ollama owned network admission report",
					NetworkAdmission.report, network_receipt, {})
				if reported then network_report = report end
			end
			if not current_or_cancel() then return abandon() end
			if code == 0 then
				if pac_fallback then
					Logger.info(LOG, "The direct connection worked after the automatic network configuration failed (%s).",
						pac_fallback)
				end
				complete_progress_ui(owner, true, target_model)
				
				-- Pre-load the model in Ollama immediately after pulling without reloading the OS state
				check_model_loadable(target_model, function()
					pcall(notifications.notify, i18n.get("ollama.model_installed_title"), string.format(i18n.get("ollama.model_ready"), target_model), "success")
					settle_success()
				end, function(reason)
					if reason ~= "stale" then
						Logger.error(LOG, "The Ollama model %s was pulled but does not load: %s.",
							tostring(target_model), tostring(reason))
					end
					settle_cancel(reason == "stale" and "stale" or "model_load_failed")
				end, opts)
			elseif code == 15 then
				pcall(notifications.notify, i18n.get("ollama.cancelled_title"), i18n.get("ollama.download_cancelled"), "warning")
				complete_progress_ui(owner, false, target_model)
				settle_cancel("terminated")
				return finish_result(false)
			else
				-- The CLI prints its refusal (e.g. the 412 "newer version of Ollama") on
				-- the final stderr, which the stream callback may never have seen (#101).
				pull_output = pull_output .. sanitize_terminal_stream((stdout or "") .. (stderr or ""))
				-- The cause is the last line the pull printed, often after a 100%
				-- progress line (digest or manifest refusal); the notice alone left
				-- no trace in the log.
				local last_line = ""
				for line in pull_output:gmatch("[^\r\n]+") do
					if line:match("%S") then last_line = line end
				end
				-- An Ollama too old for the model is the user's to upgrade, and the
				-- notice below says so: not an error window on top of it (#101). A
				-- network report outranks it, as in the notice.
				local requires_upgrade = network_report == nil and needs_ollama_upgrade(pull_output)
				-- The worker's closing OUTCOME line only says that a row failed: the
				-- class of that row and the stage it ended on are the cause (field run
				-- 2026-11-01 logged "error_row" and nothing else).
				local managed_error, managed_stage = nil, nil
				for line in pull_output:gmatch("[^\r\n]+") do
					managed_error = line:match("^OLLAMA_PULL_ERROR (%S+)") or managed_error
					managed_stage = line:match("^OLLAMA_PULL_STATUS (%S+)") or managed_stage
				end
				if managed_error ~= nil then
					last_line = string.format("OLLAMA_PULL_ERROR %s after %s", managed_error, tostring(managed_stage))
				end
				local pull_cause = last_line ~= "" and last_line:sub(1, 300) or "no output"
				-- A pull that filled the disk or found no network names it, as the
				-- runtime install does (OLL-14); its level says whether it is a fault.
				local install_key, install_level = nil, nil
				if managed_error ~= nil then
					local key, _, level = require("ai.engine.ollama.install_error_messages").for_pull(managed_error)
					install_key, install_level = key, level
				end
				-- An offline Mac is no fault (maintainer report 2026-12-18): INFO and a
				-- calm notice, as the update check does for the same report kind. The
				-- receipt decides when there is one; else Ollama's own error class.
				local offline = type(network_report) == "table" and network_report.kind == "offline"
					or (network_report == nil and install_level == "info")
				if requires_upgrade then
					Logger.warn(LOG, "The Ollama pull of %s was refused: the installed Ollama is too old (code %s): %s.",
						tostring(target_model), tostring(code), pull_cause)
				elseif offline then
					Logger.info(LOG, "The Ollama pull of %s found no network (cause %s, code %s): %s.",
						tostring(target_model), network_report and tostring(network_report.cause) or tostring(managed_error),
						tostring(code), pull_cause)
				else
					Logger.error(LOG, "The Ollama pull of %s failed (code %s): %s.", tostring(target_model),
						tostring(code), pull_cause)
				end
				local connection_error = pull_output:lower():find("could not connect") or pull_output:lower():find("connection refused")
				-- Ollama deletes a layer whose sha256 does not match before it
				-- reports the mismatch, so one more pull downloads it afresh
				-- (field run 2026-10-31: a fresh 366 MB layer failed its check).
				local digest_mismatch = pull_output:find("OLLAMA_PULL_ERROR digest_mismatch", 1, true) ~= nil
				local digest_retried = type(opts) == "table" and opts.digest_mismatch_retried == true

				if network_report then
					pcall(notifications.notify, i18n.get("ollama.fail_title"),
						i18n.get(network_report.message_key), offline and "info" or "error")
					complete_progress_ui(owner, false, target_model)
				elseif requires_upgrade then
					pcall(notifications.notify, i18n.get("ollama.upgrade_required_title"),
						i18n.get("ollama.upgrade_required_body"), "warning")
					complete_progress_ui(owner, false, target_model)
				elseif connection_error then
					pcall(notifications.notify, i18n.get("ollama.fail_title"), i18n.get("ollama.service_disconnected"), "error")
					complete_progress_ui(owner, false, target_model)
				elseif digest_mismatch and not digest_retried then
					local retry_opts = {}
					for key, value in pairs(type(opts) == "table" and opts or {}) do retry_opts[key] = value end
					retry_opts.digest_mismatch_retried = true
					opts = retry_opts
					if do_retry() == true then
						Logger.warn(LOG, "The Ollama pull of %s failed its digest check; Ollama removed the layer, so it is pulled once more.",
							tostring(target_model))
					else
						Logger.error(LOG, "The Ollama pull of %s failed its digest check and its single retry could not start.",
							tostring(target_model))
						pcall(notifications.notify, i18n.get("ollama.fail_title"),
							string.format(i18n.get("ollama.digest_mismatch"), target_model), "error")
						complete_progress_ui(owner, false, target_model)
					end
				elseif digest_mismatch then
					pcall(notifications.notify, i18n.get("ollama.fail_title"),
						string.format(i18n.get("ollama.digest_mismatch"), target_model), "error")
					complete_progress_ui(owner, false, target_model)
				elseif install_key then
					pcall(notifications.notify, i18n.get("ollama.fail_title"),
						string.format(i18n.get(install_key), target_model), install_level == "info" and "info" or "error")
					complete_progress_ui(owner, false, target_model)
				elseif pac_fallback then
					-- Both causes: the PAC could not be used, then the direct try failed too.
					Logger.error(LOG, "The automatic network configuration was unreachable (%s) and the direct connection failed (code %s).",
						pac_fallback, tostring(code))
					pcall(notifications.notify, i18n.get("ollama.fail_title"),
						i18n.get("network.failure.pac_unreachable_direct_failed"), "error", open_network_settings)
					complete_progress_ui(owner, false, target_model)
				else
					pcall(notifications.notify, i18n.get("ollama.fail_title"), string.format(i18n.get("ollama.download_error"), target_model), "error")
					complete_progress_ui(owner, false, target_model)
				end
				if owner.retry_requested ~= true then
					settle_cancel(requires_upgrade and RequirementRegistry.CANCEL_RUNTIME_UPGRADE_REQUIRED
						or "process_failed")
				end
				return finish_result(owner.retry_requested == true)
			end
			return finish_result(true)
		end

		local function process_pull_stream(_, stdout, stderr)
			if owner.start_committed ~= true or owner.authorized ~= true
				or owner.completion_seen == true or terminal_sent == true then
				return true
			end
			if not current_or_cancel() then return false end
			network_admission.push(stderr or "")
			scan_pac_fallback(stderr)
			local out = sanitize_terminal_stream((stdout or "") .. (stderr or ""))
			pull_output = pull_output .. out
			if out ~= "" then
				-- Extract the last valid line to display
				local last_line = ""
				for line in out:gmatch("([^\n]+)") do
					if line:len() > 0 then last_line = line end
				end
				-- The managed pull reports bytes, not a percent: the window
				-- computes the percent, speed and time left from them
				-- A chunk with only a status row ("verifying_digest", "writing_manifest",
				-- a new layer's first frame) keeps the last byte figures: passing none
				-- dropped the bar to 0 % and hid the size until the pull ended.
				local done, total = last_pull_bytes(out)
				if done then
					owner.pull_bytes_done, owner.pull_bytes_total = done, total
				else
					done, total = owner.pull_bytes_done, owner.pull_bytes_total
				end
				-- A layer whose size only now joins the pull's sum does not take
				-- back the percentage already shown.
				local pct = math.max(done and (done * 100 / total) or 0, owner.pull_percent or 0)
				owner.pull_percent = pct
				-- No print here: the console tee logged every chunk, about one each
				-- 60 ms (1508 of a 4736-line field log, 2026-10-31); the window shows
				-- the progress and the end-of-pull line names the last output
				if last_line ~= "" then update_progress_ui(owner, pct, last_line, done, total) end
			end
			return true
		end

		local function query_pending_cleanup()
			if owner.start_attempted ~= true then
				if not requirement_task_proven_not_running(task,
					"Undispatched managed Ollama pull") then return false end
				return settle_pull_task()
			end
			local recorded = owner.cleanup
			if recorded ~= nil and recorded.callback_seen == true and recorded.joining ~= true
				and type(recorded.receive) == "function" then
				return recorded.receive(recorded.callback_status)
			end
			if owner.cleanup ~= nil and owner.cleanup.start_attempted ~= true then
				local existing = owner.cleanup
				if existing.task ~= nil and not requirement_task_proven_not_running(existing.task,
					"Undispatched Ollama cleanup") then return false end
				local rolled_back, closed = pcall(existing.handle.rollback)
				if rolled_back and closed == true then
					if existing.task ~= nil then
						_active_tasks[existing.task] = nil
						if deps.active_tasks.ollama_pull_cleanup == existing.task then deps.active_tasks.ollama_pull_cleanup = nil end
					end
					owner.cleanup = nil
				end
				return false
			end
			if owner.callback_status ~= 78 or owner.completion_seen ~= true
				or owner.completion_dispatching == true or owner.receipt_joining == true
				or owner.task_settled == true or owner.cleanup ~= nil
				or not requirement_task_proven_not_running(task, "Original pending Ollama pull") then return false end
			local prepared, handle, ready = pcall(ManagedPullReceipt.prepare_cleanup, task)
			if not prepared or type(handle) ~= "table" or ready ~= true then
				if type(handle) == "table" and type(handle.rollback) == "function" then
					local rolled_back, closed = pcall(handle.rollback)
					if not rolled_back or closed ~= true then owner.cleanup = { handle = handle } end
				end
				return false
			end
			local cleanup = { handle = handle, acquiring = true, dispatching = false,
				callback_seen = false, joining = false, start_attempted = false }
			owner.cleanup = cleanup
			local function receive(code)
				if owner.cleanup ~= cleanup or cleanup.joining or owner.receipt_joining then return false end
				if cleanup.acquiring or cleanup.dispatching then
					if cleanup.pending == nil then cleanup.pending = code end
					return false
				end
				if cleanup.callback_seen and cleanup.callback_status ~= code then return false end
				cleanup.callback_seen, cleanup.callback_status = true, code
				if not requirement_task_proven_not_running(cleanup.task, "Explicit Ollama cleanup") then return false end
				cleanup.joining = true
				local joined, retired, closed = pcall(ManagedPullReceipt.finish_cleanup, task, cleanup.task, code)
				if joined ~= true or closed ~= true then cleanup.joining = false; return false end
				_active_tasks[cleanup.task] = nil
				if deps.active_tasks.ollama_pull_cleanup == cleanup.task then deps.active_tasks.ollama_pull_cleanup = nil end
				owner.cleanup = nil
				cleanup.joining = false
				if retired == true then return settle_pull_task(78) end
				return false
			end
			cleanup.receive = receive
			local constructed, child = pcall(TaskLifecycle.native, "Ollama pending pull cleanup",
				handle.executable, receive, nil, handle.arguments)
			cleanup.acquiring = false
			if not constructed or child == nil then
				local rolled_back, closed = pcall(handle.rollback)
				if rolled_back and closed == true then owner.cleanup = nil end
				return false
			end
			cleanup.task = child
			_active_tasks[child] = true
			deps.active_tasks.ollama_pull_cleanup = child
			local bound, assigned = pcall(handle.bind_input, child)
			if not bound or assigned ~= true then
				if not requirement_task_proven_not_running(child, "Unbound Ollama cleanup") then return false end
				local rolled_back, closed = pcall(handle.rollback)
				if rolled_back and closed == true then
					_active_tasks[child], deps.active_tasks.ollama_pull_cleanup, owner.cleanup = nil, nil, nil
				end
				return false
			end
			cleanup.dispatching = true
			local marked, admitted = pcall(handle.mark_start_attempted)
			local launched, started = false, false
			if marked and admitted == true then
				cleanup.start_attempted = true
				launched, started = pcall(function()
					return TaskLifecycle.start(child, "Ollama pending pull cleanup")
				end)
			end
			cleanup.dispatching = false
			if cleanup.pending ~= nil then
				local code = cleanup.pending
				cleanup.pending = nil
				receive(code)
			end
			if launched ~= true or started ~= true then
				-- A refused dispatch can still have acquired a native process.
				-- Signal the exact retained child; only its receipt releases roots.
				if cleanup.callback_seen ~= true and cleanup.termination_accepted ~= true then
					local signaled, accepted = pcall(TaskLifecycle.terminate, child, "Ollama pending pull cleanup")
					if signaled and accepted == true then cleanup.termination_accepted = true end
				end
				return false
			end
			return true
		end

		local function retain_preparation()
			if managed_handle == nil then return true end
			local function rollback()
				if owner.receipt_joining == true then return false end
				owner.receipt_joining = true
				local rolled_back, closed = pcall(managed_handle.rollback)
				owner.receipt_joining = false
				if not rolled_back or closed ~= true then return false end
				_active_tasks[owner], pending_cleanup[owner] = nil, nil
				if deps.active_tasks.ollama_pull == owner then deps.active_tasks.ollama_pull = nil end
				return release_requirement_task(owner)
			end
			-- A partial preparation owns real private files even without a task.
			-- Keep its exact capability in the same admission slot until rollback.
			_active_tasks[owner], deps.active_tasks.ollama_pull = true, owner
			pending_cleanup[owner], owner.pause_join = rollback, rollback
			owner.task = owner
			owner.authorized = false
			if type(requirement_lifecycle) == "table"
				and type(requirement_lifecycle.adopt) == "function" then
				if requirement_lifecycle.adopt(owner, owner.pause_join,
					"Ollama managed pull preparation") == true then
					owner.requirement_registered = true
				end
			end
			return rollback()
		end

		if managed then
			local resolved, python = pcall(function()
				return require("ai.engine.bootstrap.managed_native_python").resolve()
			end)
			if not resolved or type(python) ~= "string" then
				complete_progress_ui(owner, false, target_model)
				settle_cancel("native_interpreter_unavailable")
				return false
			end
			local prepared, handle, ready = pcall(ManagedPullReceipt.prepare_owned,
				repo, OllamaEndpoint.get_port(), python)
			if type(handle) == "table" then managed_handle = handle end
			if not prepared or managed_handle == nil or ready ~= true then
				retain_preparation()
				complete_progress_ui(owner, false, target_model)
				settle_cancel("managed_preparation_refused")
				return false
			end
			pull_executable, pull_arguments = handle.executable, handle.arguments
		end

		local function receive_pull(code, stdout, stderr)
			-- A native-faithful double can invoke completion from inside :start()
			-- before :start() reports whether launch committed. Buffer that result so
			-- a refused launch cannot publish model state from an unowned callback.
			if start_in_progress then
				if pending_completion == nil then pending_completion = table.pack(code, stdout, stderr) end
				return true
			end
			return finish_pull(code, stdout, stderr)
		end
		local function receive_pull_stream(...)
			if start_in_progress == true then
				if pending_completion == nil then
					pending_chunks[#pending_chunks + 1] = table.pack(...)
				end
				return true
			end
			return process_pull_stream(...)
		end
		local function ollama_pull_start_owned_task(owner, task, managed_handle)
			if task then
				if managed ~= true and not current_or_cancel() then return false end
				_active_tasks[task] = true
				deps.active_tasks["ollama_pull"] = task
				owner.task = task

				pending_cleanup[task] = query_pending_cleanup
				owner.release_slot = function(exact_task)
					if deps.active_tasks["ollama_pull"] == exact_task then
						deps.active_tasks["ollama_pull"] = nil
					end
				end
				owner.pause_join = function()
					owner.authorized = false
					local cleanup = owner.cleanup
					if cleanup ~= nil and cleanup.task ~= nil and cleanup.termination_accepted ~= true then
						local signaled, accepted = pcall(function() return cleanup.task:terminate() end)
						if signaled and accepted ~= nil and accepted ~= false then cleanup.termination_accepted = true end
					end
					cancel_current_pull()
					cancel_retry_timer()
					maybe_release_pull_owner()
					return owner.settled == true
				end
				if type(requirement_lifecycle) == "table"
					and type(requirement_lifecycle.adopt) == "function" then
					if requirement_lifecycle.adopt(owner, owner.pause_join,
						"Ollama requirement pull") ~= true then
						owner.authorized = false
						owner.cancel_requested = true
						if requirement_task_proven_not_running(task,
							"Ollama pull adoption refusal") then
							settle_pull_task()
						else
							cancel_current_pull()
						end
						settle_cancel("requirement_owner_adoption_refused")
						return false
					end
					owner.requirement_registered = true
				end
				if managed_handle ~= nil then
					local bound, assigned = pcall(managed_handle.bind_input, task)
					if not bound or assigned ~= true or not current_or_cancel() then
						owner.authorized = false
						owner.cancel_requested = true
						if requirement_task_proven_not_running(task, "Managed Ollama input refusal") then
							settle_pull_task()
						else
							cancel_current_pull()
						end
						complete_progress_ui(owner, false, target_model)
						settle_cancel("managed_input_refused")
						return false
					end
				end
				owner.start_attempted = true
				local marked, ready = pcall(ManagedPullReceipt.mark_start_attempted, task)
				local started = marked == true and ready == true
					and TaskLifecycle.start(task, "Ollama model pull")
				-- Post-dispatch callbacks release this exact pin only through the
				-- physical receipt gate in settle_pull_task. Pre-start refusals keep
				-- its original direct release because dispatch has not occurred.
				owner.release_task_pin = function()
					_active_tasks[task] = nil
				end
				start_in_progress = false
				if started ~= true then
					owner.authorized = false
					owner.cancel_requested = true
					pending_chunks = {}
					if pending_completion ~= nil then
						local callback_status = pending_completion[1]
						pending_completion = nil
						owner.completion_seen = true
						owner.callback_status = callback_status
						settle_pull_task(callback_status)
					elseif requirement_task_proven_not_running(task,
						"Ollama pull start refusal") then
						settle_pull_task()
					else
						cancel_current_pull()
					end
					complete_progress_ui(owner, false, target_model)
					settle_cancel("task_start_refused")
					return false
				end
				owner.start_committed = true
				if managed_handle ~= nil then
					-- A streaming task keeps stdin open after setInput, and the pull
					-- owner reads its request to EOF: without this close it waited
					-- its 30 s admission budget and refused (field run 2026-10-30 20:47).
					local closed, result = pcall(function() return task:closeInput() end)
					if not closed or result == nil or result == false then
						Logger.error(LOG, "The managed Ollama pull's request input could not be closed: %s.",
							tostring(result))
						owner.authorized = false
						owner.cancel_requested = true
						cancel_current_pull()
						complete_progress_ui(owner, false, target_model)
						settle_cancel("managed_input_close_refused")
						return false
					end
				end
				local committed_chunks = pending_chunks
				pending_chunks = {}
				for _, chunk in ipairs(committed_chunks) do
					local keep_streaming = process_pull_stream(
						table.unpack(chunk, 1, chunk.n))
					if keep_streaming == false then
						cancel_current_pull()
						break
					end
				end
				if pending_completion ~= nil then
					return finish_pull(table.unpack(pending_completion, 1, pending_completion.n))
				end
				if not current_or_cancel() then
					cancel_current_pull()
					return false
				end
			else
				retain_preparation()
				complete_progress_ui(owner, false, target_model)
				settle_cancel("task_construction_failed")
				return false
			end
			return true
		end
		if managed_handle ~= nil then
			local constructed = pcall(function()
				task = TaskLifecycle.native("Ollama model pull",
					pull_executable, receive_pull, receive_pull_stream, pull_arguments)
			end)
			if constructed ~= true then task = nil end
			return ollama_pull_start_owned_task(owner, task, managed_handle)
		else
			task = TaskLifecycle.native("Ollama model pull", BASH_BIN, function(...)
				return receive_pull(...)
			end, function(...)
				return receive_pull_stream(...)
			end, {"-c", pull_command})
			return ollama_pull_start_owned_task(owner, task, managed_handle)
		end
	end

	function obj.install_ollama_then_pull(target_model, repo, on_success, on_cancel, opts)
		local is_current = type(opts) == "table" and opts.is_current or function() return true end
		local ok_current, current = Logger.callback(LOG,
			"Ollama install freshness check", is_current)
		if not (ok_current == true and current == true) then
			if type(on_cancel) == "function" then
				Logger.callback(LOG, "Stale Ollama install cancellation", on_cancel, "stale")
			end
			return false
		end
		-- Only Ergopti's own runtime is ever used: the notice carries the click
		-- that offers its install, never the stock Ollama download page
		-- (owned-runtimes row "Ollama", PIN).
		local ok, err = pcall(function()
			return require("ai.ui.menu.runtime_install_offer").notify_if_missing("ollama")
		end)
		if not ok then Logger.error(LOG, "The missing Ollama runtime notice raised: %s.", tostring(err)) end
		return false
	end

	--- Verifies if the target model is installed, triggering the download prompt otherwise.
	--- @param target_model string The model to check.
	--- @param on_success function Callback executed when ready.
	--- @param on_cancel function Callback executed when cancelled.
	--- @param opts table|nil Options: `silent_notifications` (boolean) suppresses repair toasts.
	function obj.create_requirement_owner(label)
		return requirement_registry.create_owner(label)
	end

	function obj.pause_requirements(capability)
		return requirement_registry.pause(capability)
	end

	function obj.check_requirements(target_model, on_success, on_cancel, opts)
		local capability = type(opts) == "table" and opts.requirement_owner or nil
		local operation, refusal_reason = requirement_registry.begin(capability)
		if operation == nil then
			if type(on_cancel) == "function" then
				Logger.callback(LOG, "Ollama requirement ownership refusal",
					on_cancel, refusal_reason)
			end
			return false
		end
		local caller_is_current = type(opts) == "table" and opts.is_current
			or function() return true end
		local operation_opts = {}
		if type(opts) == "table" then
			for key, value in pairs(opts) do operation_opts[key] = value end
		end
		operation_opts._requirement_lifecycle = operation.lifecycle
		operation_opts.is_current = function()
			if operation.is_authorized() ~= true then return false end
			local ok, current = Logger.callback(LOG,
				"Ollama caller requirement freshness check", caller_is_current)
			return ok == true and current == true
		end
		opts = operation_opts
		local is_current = operation_opts.is_current
		local function settle(callback, label, ...)
			return operation.finish(callback, label, ...)
		end
		local function settle_cancel(...)
			return settle(on_cancel, "Ollama requirement cancellation", ...)
		end
		local function still_current()
			local ok, current = Logger.callback(LOG,
				"Ollama requirement freshness check", is_current)
			return ok == true and current == true
		end
		local function current_or_cancel()
			if still_current() then return true end
			settle_cancel("stale")
			return false
		end
		local function settle_child_failure(reason, ...)
			if reason == "stale" then return settle_cancel(reason, ...) end
			if not current_or_cancel() then return false end
			return settle_cancel(reason, ...)
		end
		local function settle_success(...)
			if not current_or_cancel() then return false end
			return settle(on_success, "Ollama requirement success", ...)
		end
		--- A start that never answered is one reason for the caller, whatever
		--- step gave up: it offers the fixes of an unreachable Ollama.
		--- @param reason string Readiness failure reason.
		local function settle_readiness_failure(reason, ...)
			if UNREACHABLE_READINESS[reason] then
				return settle_cancel(OllamaEndpoint.UNREACHABLE, reason)
			end
			return settle_cancel(reason, ...)
		end
		if not current_or_cancel() then return false end
		if not target_model or target_model == "" then return settle_success() end
		local silent = type(opts) == "table" and opts.silent_notifications == true
		Logger.debug(LOG, string.format("Checking Ollama requirements for %s…", target_model))
		
		local readiness_accepted = ensure_ollama_running(function()
			if not current_or_cancel() then return false end
			local bin = require_ollama_path("check model requirements")
			if not bin then
				settle_cancel("binary_unavailable")
				return false
			end
			local task_owner = {
				task = nil,
				authorized = true,
				settled = false,
				start_committed = false,
				dispatching = true,
				pending_terminal = nil,
				termination_accepted = false,
				requirement_lifecycle = operation.lifecycle,
				requirement_registered = false,
			}
			local task
			local finish_list_task
			finish_list_task = function(code, stdout)
				if task_owner.settled == true then return false end
				if task_owner.dispatching == true then
					if task_owner.pending_terminal == nil then
						task_owner.pending_terminal = table.pack(code, stdout)
					end
					return true
				end
				local authorized = task_owner.authorized == true
					and task_owner.start_committed == true
					and operation.is_authorized() == true
				release_requirement_task(task_owner)
				if not authorized then return true end
				if not current_or_cancel() then return end
				local installed = {}
				if code == 0 and type(stdout) == "string" then
					for line in stdout:gmatch("[^\r\n]+") do
						local name = line:match("^(%S+)")
						if name and name ~= "NAME" then installed[name] = true end
					end
				end

				local repo = get_ollama_repo(target_model)
				-- Resolve the actual Ollama name (repo may differ from display name, e.g. "gemma-4-E2B-it" vs "gemma4:e2b")
				local actual_model = (repo and repo ~= target_model) and repo or target_model

				if installed[actual_model] or installed[actual_model .. ":latest"] or installed[repo] or installed[repo .. ":latest"] then
					check_model_loadable(actual_model, function()
						settle_success()
					end, function(_, is_load_error)
						if not current_or_cancel() then return end
						if is_load_error and get_ollama_path() then
							if not silent then
								pcall(notifications.notify, i18n.get("ollama.model_repair_title"), string.format(i18n.get("ollama.model_repair"), target_model), "info")
							end
							if not current_or_cancel() then return end
							local accepted = obj.pull_model(target_model, repo,
								settle_success, settle_child_failure, opts)
							if accepted == false then settle_cancel("repair_pull_refused") end
							return
						end
						settle_cancel("model_load_failed")
					end, opts)
				else
					if type(deps.shared_system_check) == "function" then
						local check_ok, accepted = Logger.callback(LOG, "Ollama shared system check",
							deps.shared_system_check, target_model, "Ollama", repo, function()
							if not current_or_cancel() then return false end
							if get_ollama_path() then
								return obj.pull_model(target_model, repo,
									settle_success, settle_child_failure, opts)
							end
							return obj.install_ollama_then_pull(target_model, repo,
								settle_success, settle_child_failure, opts)
						end, settle_cancel, opts)
						if not check_ok or accepted ~= true then
							settle_cancel("system_check_refused")
						end
					else
						if not current_or_cancel() then return end
						local accepted
						if get_ollama_path() then
							accepted = obj.pull_model(target_model, repo,
								settle_success, settle_child_failure, opts)
						else
							accepted = obj.install_ollama_then_pull(target_model, repo,
								settle_success, settle_child_failure, opts)
						end
						if accepted == false then settle_cancel("download_dispatch_refused") end
					end
				end
			end
			task = TaskLifecycle.native("Ollama model requirement check", bin,
				finish_list_task, {"list"})
			task_owner.task = task
			if task then
				if not current_or_cancel() then return false end
				_active_tasks[task] = true
				task_owner.pause_join = function()
					return cancel_requirement_task(task_owner,
						"Ollama model-list requirement")
				end
				if operation.lifecycle.adopt(task_owner, task_owner.pause_join,
					"Ollama model-list requirement") ~= true then
					if requirement_task_proven_not_running(task,
						"Ollama model-list adoption refusal") then
						release_requirement_task(task_owner)
					else
						cancel_requirement_task(task_owner,
							"Ollama model-list adoption refusal")
					end
					settle_cancel("requirement_owner_adoption_refused")
					return false
				end
				task_owner.requirement_registered = true
				local started = TaskLifecycle.start(task,
					"Ollama model requirement check")
				task_owner.dispatching = false
				if started ~= true then
					task_owner.authorized = false
					if task_owner.pending_terminal ~= nil then
						task_owner.pending_terminal = nil
						release_requirement_task(task_owner)
					elseif requirement_task_proven_not_running(task,
						"Ollama model-list start refusal") then
						release_requirement_task(task_owner)
					else
						cancel_requirement_task(task_owner,
							"Ollama model-list start refusal")
					end
					settle_cancel("task_start_refused")
					return false
				end
				task_owner.start_committed = true
				if task_owner.pending_terminal ~= nil then
					local terminal = task_owner.pending_terminal
					task_owner.pending_terminal = nil
					finish_list_task(table.unpack(terminal, 1, terminal.n))
				end
			else
				settle_cancel("task_construction_failed")
				return false
			end
			return true
		end, settle_readiness_failure, opts)
		if readiness_accepted ~= true then
			settle_cancel("readiness_dispatch_refused")
			return false
		end
		return true
	end

	--- Removes one installed model through `ollama rm`.
	--- @param model_name string Ollama model name.
	--- @param on_done function|nil Told once whether the model is gone: the
	---   uninstall deletes the models one after the other (OLL-11).
	--- @return boolean accepted
	function obj.delete_model(model_name, on_done)
		local answered, deleted = false, false
		local function told(succeeded)
			if answered or type(on_done) ~= "function" then return end
			answered = true
			Logger.callback(LOG, "Ollama model deletion caller", on_done, succeeded == true)
		end
		if not model_name or model_name == "" then told(false); return false end
		local operation = begin_maintenance("Ollama model deletion")
		if operation == nil then told(false); return false end
		-- Every terminal of a deletion, refusals included, ends its operation.
		local finish_operation = operation.finish
		operation.finish = function(...)
			local result = table.pack(finish_operation(...))
			told(deleted)
			return table.unpack(result, 1, result.n)
		end
		Logger.debug(LOG, string.format("Deleting Ollama model %s…", model_name))
		
		local readiness_accepted = ensure_ollama_running(function()
			if operation.is_authorized() ~= true then return false end
			local bin = require_ollama_path("delete a model")
			if not bin then
				pcall(notifications.notify, i18n.get("ollama.delete_fail_title"),
					string.format(i18n.get("ollama.delete_error"), model_name,
						i18n.get("ollama.delete_reason_executable")), "error")
				operation.finish(nil, "Ollama deletion executable refusal")
				return false
			end
			local owner = {
				task = nil,
				authorized = true,
				start_committed = false,
				dispatching = true,
				pending_terminal = nil,
				settled = false,
				termination_accepted = false,
				requirement_lifecycle = operation.lifecycle,
				requirement_registered = false,
			}
			local task
			local function cancel_delete_timeout()
				local handle = owner.timeout_handle
				owner.timeout_handle = nil
				if type(handle) ~= "table" or handle.timer == nil then return true end
				local ok, settled = xpcall(function()
					return TimerScheduler.cancel(handle)
				end, debug.traceback)
				if ok ~= true or settled ~= true then
					-- The callback still checks owner.settled, so a late fire is inert.
					Logger.error(LOG, "Ollama model deletion timeout refused cancellation: %s.",
						tostring(settled))
					return false
				end
				return true
			end
			local function finish_delete(code, stdout)
				if owner.settled == true then return false end
				local authorized = owner.authorized == true
					and owner.start_committed == true
					and operation.is_authorized() == true
				cancel_delete_timeout()
				release_requirement_task(owner)
				deleted = authorized == true and code == 0
				operation.finish(nil, "Ollama model deletion terminal")
				if authorized ~= true then return false end
				if code == 0 then
					pcall(notifications.notify, i18n.get("ollama.deleted_title"), string.format(i18n.get("ollama.model_deleted"), model_name), "success")
					if type(deps.update_menu) == "function" then
						Logger.callback(LOG, "Ollama deletion menu refresh", deps.update_menu)
					end
					Logger.info(LOG, string.format("Ollama model %s deleted successfully.", model_name))
					return true
				end
				-- Ollama's own output is English detail: the log keeps it.
				Logger.error(LOG, "Ollama could not delete %s (exit %s): %s", model_name, tostring(code), tostring(stdout))
				pcall(notifications.notify, i18n.get("ollama.delete_fail_title"), string.format(i18n.get("ollama.delete_error"), model_name,
					i18n.get("ollama.delete_reason_failed")), "error")
				return false
			end
			task = TaskLifecycle.native("Ollama model delete", bin, function(code, stdout)
				if owner.dispatching then
					if owner.pending_terminal == nil then
						owner.pending_terminal = table.pack(code, stdout)
					end
					return true
				end
				return finish_delete(code, stdout)
			end, {"rm", model_name})
			owner.task = task
			if task then
				_active_tasks[task] = true
				owner.pause_join = function()
					return cancel_requirement_task(owner,
						"Ollama model deletion pause")
				end
				if operation.lifecycle.adopt(owner, owner.pause_join,
					"Ollama model deletion") ~= true then
					owner.authorized = false
					if requirement_task_proven_not_running(task,
						"Ollama deletion adoption refusal") then
						release_requirement_task(owner)
					else
						cancel_requirement_task(owner,
							"Ollama deletion adoption refusal")
					end
					operation.finish(nil, "Ollama deletion adoption refusal")
					return false
				end
				owner.requirement_registered = true
				local start_ok, started = xpcall(function()
					return TaskLifecycle.start(task, "Ollama model delete")
				end, debug.traceback)
				owner.dispatching = false
				if start_ok ~= true or started ~= true then
					if start_ok ~= true then
						Logger.error(LOG,
							"Ollama model deletion start raised; exact task retained: %s.",
							tostring(started))
					end
					owner.authorized = false
					if owner.pending_terminal ~= nil then
						local terminal = owner.pending_terminal
						owner.pending_terminal = nil
						finish_delete(table.unpack(terminal, 1, terminal.n))
					elseif requirement_task_proven_not_running(task,
						"Ollama model deletion start refusal") then
						release_requirement_task(owner)
					else
						cancel_requirement_task(owner,
							"Ollama model deletion start refusal")
					end
					operation.finish(nil, "Ollama model deletion start refusal")
					pcall(notifications.notify, i18n.get("ollama.delete_fail_title"),
						string.format(i18n.get("ollama.delete_error"), model_name,
							i18n.get("ollama.delete_reason_start")), "error")
					return false
				end
				owner.start_committed = true
				-- The ceiling Windows and Linux put on their DELETE /api/delete round
				-- trip: a CLI that never returns would otherwise hold the slot forever.
				-- Read at dispatch, as the registry is only needed by a deletion.
				local timeout_ms
				local timeout_ok, timeout_handle, timeout_committed = xpcall(function()
					timeout_ms = require("core.timing.engine.timings")
						.ms("llm", "ollama_delete_timeout_ms")
					return TimerScheduler.after(timeout_ms / 1000, function()
						if owner.settled == true or owner.authorized ~= true then return false end
						local notify = operation.is_authorized() == true
						Logger.warn(LOG, "Ollama model %s deletion exceeded %d ms; stopping it.",
							model_name, timeout_ms)
						-- Revokes the owner first, so the terminal the stop produces is silent.
						cancel_requirement_task(owner, "Ollama model deletion timeout")
						if notify then
							pcall(notifications.notify, i18n.get("ollama.delete_fail_title"),
								string.format(i18n.get("ollama.delete_error"), model_name,
									i18n.get("ollama.delete_reason_timeout")), "error")
						end
						return true
					end)
				end, debug.traceback)
				if timeout_ok == true and type(timeout_handle) == "table" then
					owner.timeout_handle = timeout_handle
				end
				if timeout_ok ~= true or timeout_committed ~= true
					or type(timeout_handle) ~= "table" then
					Logger.error(LOG, "Ollama model deletion timeout could not be armed: %s.",
						tostring(timeout_handle))
					cancel_delete_timeout()
					cancel_requirement_task(owner, "Ollama model deletion timeout refusal")
					if owner.pending_terminal ~= nil then
						local terminal = owner.pending_terminal
						owner.pending_terminal = nil
						finish_delete(table.unpack(terminal, 1, terminal.n))
					end
					operation.finish(nil, "Ollama model deletion timeout refusal")
					pcall(notifications.notify, i18n.get("ollama.delete_fail_title"),
						string.format(i18n.get("ollama.delete_error"), model_name,
							i18n.get("ollama.delete_reason_start")), "error")
					return false
				end
				if operation.is_authorized() ~= true then
					owner.authorized = false
					cancel_requirement_task(owner,
						"Ollama model deletion post-start fence")
					operation.finish(nil, "Ollama model deletion revoked")
					return false
				end
				if owner.pending_terminal ~= nil then
					local terminal = owner.pending_terminal
					owner.pending_terminal = nil
					return finish_delete(table.unpack(terminal, 1, terminal.n))
				end
				return true
			end
			owner.dispatching = false
			owner.settled = true
			operation.finish(nil, "Ollama model deletion construction refusal")
			pcall(notifications.notify, i18n.get("ollama.delete_fail_title"),
				string.format(i18n.get("ollama.delete_error"), model_name,
					i18n.get("ollama.delete_reason_creation")), "error")
			return false
		end, function(reason)
			local authorized = operation.is_authorized() == true
			operation.finish(nil, "Ollama model deletion readiness refusal")
			-- The readiness code is English detail: the log keeps it.
			Logger.error(LOG, "Ollama was not ready to delete %s: %s.", model_name, tostring(reason))
			if authorized then
				pcall(notifications.notify, i18n.get("ollama.delete_fail_title"),
					string.format(i18n.get("ollama.delete_error"), model_name,
						i18n.get("ollama.delete_reason_readiness")), "error")
			end
			return true
		end, {
			is_current = operation.is_authorized,
			_requirement_lifecycle = operation.lifecycle,
		})
		if readiness_accepted ~= true then
			operation.finish(nil, "Ollama model deletion readiness dispatch refusal")
		end
		return readiness_accepted == true
	end

	return obj
end

return M
