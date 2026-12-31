--- core/lifecycle/engine/shutdown/coordinator.lua

--- ==============================================================================
--- MODULE: Linux Shutdown Coordinator
--- DESCRIPTION:
--- Quiesces every external event-loop owner before stopping input and asking
--- the loop to return. The coordinator is a factory so tests and daemon instances
--- have independent one-shot ownership.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "core.lifecycle.engine.shutdown.coordinator"

-- EX_SOFTWARE, as the macOS runtime failure exit: systemd's Restart=on-failure
-- restarts a daemon whose input stopped at run time instead of reading it as done.
M.RUNTIME_FAILURE_EXIT_CODE = 70

--- The stop of an owner that only some sessions load. What it exports is read at
--- the first request and kept: a later export cannot replace a cleanup under way.
--- @param loaded table The modules already loaded (package.loaded).
--- @param name string The owner's module.
--- @return function stop Returns whether the owner, when there is one, is stopped.
function M.stop_when_loaded(loaded, name)
	local resolved, owner, stop = false, nil, nil
	return function()
		if not resolved then
			resolved, owner = true, loaded[name]
			stop = owner and owner.shutdown
		end
		return not owner or (type(stop) == "function" and stop() == true)
	end
end

--- Builds one shutdown owner.
--- @param opts table { pre_wait, final_wait (optional strict-ACK registry), keyboard_hook, event_loop }
--- @return table
function M.new(opts)
	if type(opts) ~= "table" then error("shutdown coordinator options must be a table", 2) end
	local pre_wait = opts.pre_wait
	local final_wait = opts.final_wait
	if final_wait == nil then final_wait = {} end
	local keyboard_hook = opts.keyboard_hook
	local event_loop = opts.event_loop
	if type(pre_wait) ~= "table" then error("shutdown pre_wait registry must be a table", 2) end
	if type(keyboard_hook) ~= "table" or type(keyboard_hook.isRunning) ~= "function"
		or type(keyboard_hook.stop) ~= "function" or type(keyboard_hook.emergency_stop) ~= "function" then
		error("shutdown keyboard_hook contract is incomplete", 2)
	end
	if type(event_loop) ~= "table" or type(event_loop.stop) ~= "function" then
		error("shutdown event_loop contract is incomplete", 2)
	end
	if type(final_wait) ~= "table" then error("shutdown final_wait registry must be a table", 2) end
	for index, owner in ipairs(final_wait) do
		if type(owner) ~= "table" or type(owner.name) ~= "string" or owner.name == ""
			or type(owner.stop) ~= "function" then
			error(string.format("shutdown final_wait owner %d is invalid", index), 2)
		end
	end
	for index, owner in ipairs(pre_wait) do
		if type(owner) ~= "table" or type(owner.name) ~= "string" or owner.name == ""
			or type(owner.stop) ~= "function" then
			error(string.format("shutdown pre_wait owner %d is invalid", index), 2)
		end
	end

	local requested, complete = false, false
	local failure = nil
	-- Set once every owner was asked; busy while one of them is being asked.
	local input_stopped, busy
	local pending, native_claims, final_claims = {}, {}, {}
	local final_started = false
	local coordinator = {}
	local preparation, dispatch

	local finish

	--- Rechecks one immutable native claim without recursively borrowing its acknowledgment.
	--- @param claim table Captured cleanup and observer callbacks.
	local function acknowledge(claim)
		if not pending[claim] or claim.checking then return end
		claim.checking = true
		local ok, settled = xpcall(claim.stop, debug.traceback)
		claim.checking = false
		if ok and settled == true then pending[claim] = nil end
		finish()
	end


	--- Names the owners still waited for, each once: the polls that follow ask them
	--- again many times a second, and an exit that never ends must say who holds it.
	local function report_wait()
		local names = {}
		for _, claim in ipairs(native_claims) do
			if pending[claim] and not claim.named then
				claim.named = true
				names[#names + 1] = claim.name
			end
		end
		-- The log never decides whether a native owner is waited for.
		if #names > 0 then pcall(Logger.info, LOG, "Shutdown waits for: %s.", table.concat(names, ", ")) end
	end

	-- Terminal signal watchers must survive the external cleanup barrier: a second
	-- TERM while native owners retire still belongs to this transaction.
	finish = function()
		if complete or busy or not input_stopped then return end
		if next(pending) ~= nil then report_wait() return end
		if not final_started then
			final_started, busy = true, true
			for _, claim in ipairs(final_claims) do
				native_claims[#native_claims + 1] = claim
				pending[claim] = true
				acknowledge(claim)
				if pending[claim] and type(claim.when_settled) == "function" then
					pcall(claim.when_settled, function() acknowledge(claim) end)
				end
			end
			busy = false
			if next(pending) ~= nil then report_wait() return end
		end
		complete = true
		event_loop.stop()
		Logger.success(LOG, "Shutdown quiescence complete.")
	end

	--- Quiesces every registered owner exactly once.
	--- @param reason string Human-readable shutdown trigger.
	--- @param emergency_reason string|nil Passed to the hook's emergency stop.
	--- @return boolean started True only for the first request.
	function coordinator.request(reason, emergency_reason)
		if requested then return false end
		requested = true
		-- Pin both polling and observer owners before diagnostics or earlier cleanup can reenter.
		local owners, claims, waits_for_native = {}, {}, false
		for index, owner in ipairs(final_wait) do
			final_claims[index] = { name = owner.name, stop = owner.stop, when_settled = owner.when_settled }
		end
		if #final_claims > 0 then waits_for_native = true end
		for index, owner in ipairs(pre_wait) do
			owners[index] = { name = owner.name, stop = owner.stop }
			if owner.wait_for_ack == true or type(owner.when_settled) == "function" then
				local claim = { name = owner.name, stop = owner.stop, when_settled = owner.when_settled }
				claims[index] = claim
				native_claims[#native_claims + 1] = claim
				waits_for_native = true
			end
		end
		dispatch = function()
			if waits_for_native then
				pcall(Logger.start, LOG, "Shutdown quiescence started (%s).", tostring(reason or "unspecified"))
			else
				Logger.start(LOG, "Shutdown quiescence started (%s).", tostring(reason or "unspecified"))
			end

			for index, owner in ipairs(owners) do
				local claim = claims[index]
				local stop, name = claim and claim.stop or owner.stop, claim and claim.name or owner.name
				local ok, failure = xpcall(stop, debug.traceback)
				if claim and (not ok or failure ~= true) then pending[claim] = true end
				if not ok then
					if claim then claim.named = true end
					if waits_for_native then
						pcall(Logger.error, LOG, "Shutdown owner '%s' failed: %s", name, tostring(failure))
					else
						Logger.error(LOG, "Shutdown owner '%s' failed: %s", name, tostring(failure))
					end
				end
				if claim and pending[claim] and type(claim.when_settled) == "function" then
					pcall(claim.when_settled, function() acknowledge(claim) end)
				end
			end

			if keyboard_hook.isRunning() or (type(keyboard_hook.isRecovering) == "function" and keyboard_hook.isRecovering()) then
				if type(emergency_reason) == "string" and emergency_reason ~= "" then
					keyboard_hook.emergency_stop(emergency_reason)
				else
					keyboard_hook.stop()
				end
			end
			input_stopped = true
			finish()
		end
		if not preparation then dispatch() end
		return true
	end

	--- Starts the shutdown for a run-time failure, so the process exits non-zero.
	--- A failure seen once an exit already owns the process changes nothing.
	--- @param reason string Human-readable failure.
	--- @param emergency_reason string|nil Passed to the hook's emergency stop.
	--- @return boolean started True only for the first request.
	function coordinator.request_failure(reason, emergency_reason)
		if type(reason) ~= "string" or reason == "" then error("a run-time failure names its cause", 2) end
		if requested then return false end
		failure = reason
		return coordinator.request(reason, emergency_reason)
	end

	--- Reports the run-time failure that started the shutdown, if any.
	--- @return string|nil reason
	function coordinator.failure() return failure end

	--- Retains startup acquisitions until their native constructor frames return.
	--- @return table|nil token Exact opaque ownership, or nil when admission is closed.
	function coordinator.begin_preparation()
		if preparation or requested then return nil end
		preparation = {}
		return preparation
	end

	--- Releases only the owned preparation and dispatches an already captured request.
	--- @param token table Exact value returned by begin_preparation.
	--- @return boolean released
	function coordinator.finish_preparation(token)
		if not preparation or not rawequal(token, preparation) then return false end
		preparation = nil
		if dispatch then dispatch() end
		return true
	end

	--- Retries only opt-in native owners while the existing event loop remains alive.
	--- Ordinary owners retain their original one-shot cleanup contract.
	--- @return boolean complete Every opt-in owner acknowledged physical retirement.
	function coordinator.poll()
		if complete or busy or not input_stopped then return complete end
		busy = true
		for _, claim in ipairs(native_claims) do acknowledge(claim) end
		busy = false
		finish()
		return complete
	end

	--- Reports the retained native cleanup barrier independently of first request.
	--- @return boolean pending
	function coordinator.is_pending() return requested and not complete end

	--- Reports whether a request already owns shutdown.
	--- @return boolean
	function coordinator.is_requested()
		return requested
	end

	return coordinator
end

return M
