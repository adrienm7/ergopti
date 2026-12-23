--- _shared/ai/engine/runtimes/server_lifecycle.lua

--- ==============================================================================
--- MODULE: Local Model Server Lifecycle
--- DESCRIPTION:
--- One local inference server Ergopti starts for a (runtime, model) pair: it
--- launches the server's command, waits until its readiness endpoint answers,
--- and stops it. The driver injects the process, HTTP and timer ports, so the
--- same state machine runs an MTPLX server on macOS, a benchmark server, or a
--- fake server in the tests.
---
--- FEATURES & RATIONALE:
--- 1. Settles once: start's callback receives exactly one outcome, ready or a
---    named failure (spawn_failed, exited, timeout, stopped); a late probe or
---    exit after that outcome changes nothing.
--- 2. Ready means answering: the server is ready only when its readiness path
---    answers 200 and the injected check accepts the body (an MTPLX listing
---    names the loaded model), never when the process merely started.
--- 3. A server that exits while starting fails at once with its exit status,
---    instead of the caller waiting for the whole readiness deadline.
--- 4. Bounded stop: stop sends the terminate signal, then the kill signal when
---    the process outlives the grace period, and reports when it has exited;
---    a stop during start also settles the start as "stopped".
--- ==============================================================================

local M = {}

M.STATE_IDLE     = "idle"
M.STATE_STARTING = "starting"
M.STATE_READY    = "ready"
M.STATE_STOPPING = "stopping"
M.STATE_STOPPED  = "stopped"
M.STATE_FAILED   = "failed"

-- Why a start did not become ready
M.FAILURE_SPAWN   = "spawn_failed"
M.FAILURE_EXITED  = "exited"
M.FAILURE_TIMEOUT = "timeout"
M.FAILURE_STOPPED = "stopped"

local REQUIRED_PORTS = { "spawn", "probe", "after" }





-- ==================================
-- ==================================
-- ======= 1/ Spec Validation =======
-- ==================================
-- ==================================

--- Whether a value is a finite positive number.
--- @param value any Candidate.
--- @return boolean positive
local function positive_number(value)
	return type(value) == "number" and value == value and value > 0 and value < math.huge
end

--- Rejects an incomplete port table or spec before anything starts.
--- @param ports table Injected ports.
--- @param spec table Server spec.
local function validate(ports, spec)
	if type(ports) ~= "table" then error("server_lifecycle.new: ports must be a table", 3) end
	for _, name in ipairs(REQUIRED_PORTS) do
		if type(ports[name]) ~= "function" then error("server_lifecycle.new: ports." .. name .. " is required", 3) end
	end
	if type(spec) ~= "table" then error("server_lifecycle.new: spec must be a table", 3) end
	if type(spec.command) ~= "string" or spec.command == "" then
		error("server_lifecycle.new: spec.command is required", 3)
	end
	if type(spec.arguments) ~= "table" then error("server_lifecycle.new: spec.arguments is required", 3) end
	if type(spec.base_url) ~= "string" or not spec.base_url:match("^http://") then
		error("server_lifecycle.new: spec.base_url must be an http URL", 3)
	end
	if type(spec.ready_path) ~= "string" or spec.ready_path:sub(1, 1) ~= "/" then
		error("server_lifecycle.new: spec.ready_path must start with /", 3)
	end
	for _, name in ipairs({ "ready_timeout_sec", "poll_interval_sec", "stop_grace_sec" }) do
		if not positive_number(spec[name]) then error("server_lifecycle.new: spec." .. name .. " must be positive", 3) end
	end
	if spec.ready_check ~= nil and type(spec.ready_check) ~= "function" then
		error("server_lifecycle.new: spec.ready_check must be a function", 3)
	end
end





-- ================================
-- ================================
-- ======= 2/ Server Object =======
-- ================================
-- ================================

--- Creates the lifecycle of one server.
--- @param ports table {
---   spawn = function(spec, on_exit) -> handle|nil, err; handle = { terminate = fn() -> boolean, kill = fn() -> boolean },
---           on_exit(status) is called once when the process exits,
---   probe = function(url, on_result) with on_result(status, body); status 0 when nothing answered,
---   after = function(seconds, fn) -> cancel function }.
--- @param spec table { label, command, arguments, environment, base_url, ready_path,
---   ready_timeout_sec, poll_interval_sec, stop_grace_sec, ready_check = function(status, body) -> boolean }.
--- @return table server { start, stop, state, failure, base_url }
function M.new(ports, spec)
	validate(ports, spec)
	local server = { base_url = spec.base_url, label = spec.label or spec.command }
	local state = M.STATE_IDLE
	local failure = nil
	local handle = nil
	local exited = false
	local on_ready = nil
	local stop_waiters = {}
	local cancels = {}

	local function cancel_timers()
		for _, cancel in ipairs(cancels) do
			if type(cancel) == "function" then pcall(cancel) end
		end
		cancels = {}
	end

	local function schedule(seconds, fn)
		cancels[#cancels + 1] = ports.after(seconds, fn)
	end

	--- Delivers the start outcome once.
	local function settle_start(ok, reason, detail)
		local callback = on_ready
		on_ready = nil
		if callback then callback(ok, reason, detail) end
	end

	local function settle_stop()
		local waiters = stop_waiters
		stop_waiters = {}
		for _, waiter in ipairs(waiters) do waiter() end
	end

	local function fail(reason, detail)
		if state ~= M.STATE_STARTING then return end
		state = M.STATE_FAILED
		failure = reason
		cancel_timers()
		if handle and not exited then pcall(handle.terminate) end
		settle_start(false, reason, detail)
	end

	local function on_exit(status)
		if exited then return end
		exited = true
		if state == M.STATE_STARTING then
			fail(M.FAILURE_EXITED, status)
			return
		end
		if state == M.STATE_STOPPING then
			cancel_timers()
			state = M.STATE_STOPPED
			settle_stop()
			return
		end
		-- A ready server that exits on its own is no longer serving.
		if state == M.STATE_READY then
			state = M.STATE_FAILED
			failure = M.FAILURE_EXITED
		end
	end

	local function poll()
		if state ~= M.STATE_STARTING then return end
		ports.probe(spec.base_url .. spec.ready_path, function(status, body)
			if state ~= M.STATE_STARTING then return end
			local accepted = status == 200
			if accepted and spec.ready_check then
				local ok, verdict = pcall(spec.ready_check, status, body)
				accepted = ok and verdict == true
			end
			if accepted then
				state = M.STATE_READY
				cancel_timers()
				settle_start(true, nil, server.base_url)
				return
			end
			schedule(spec.poll_interval_sec, poll)
		end)
	end

	--- Launches the server and waits until it answers.
	--- @param callback function on_ready(ok, reason, detail): detail is the base URL when ready.
	--- @return boolean started False when this server was already started.
	function server.start(callback)
		if state ~= M.STATE_IDLE then return false end
		on_ready = callback
		state = M.STATE_STARTING
		local spawned, spawn_error = ports.spawn(spec, on_exit)
		if not spawned then
			fail(M.FAILURE_SPAWN, spawn_error)
			return true
		end
		handle = spawned
		if exited then return true end
		schedule(spec.ready_timeout_sec, function() fail(M.FAILURE_TIMEOUT, spec.ready_timeout_sec) end)
		poll()
		return true
	end

	--- Stops the server: terminate, then kill after the grace period.
	--- @param callback function|nil Called once the process has exited.
	function server.stop(callback)
		if type(callback) == "function" then stop_waiters[#stop_waiters + 1] = callback end
		if state == M.STATE_STOPPING then return end
		if state == M.STATE_STARTING then
			state = M.STATE_STOPPING
			cancel_timers()
			settle_start(false, M.FAILURE_STOPPED)
		elseif state == M.STATE_IDLE or exited or handle == nil then
			cancel_timers()
			state = M.STATE_STOPPED
			settle_stop()
			return
		else
			state = M.STATE_STOPPING
		end
		if exited then
			state = M.STATE_STOPPED
			settle_stop()
			return
		end
		pcall(handle.terminate)
		schedule(spec.stop_grace_sec, function()
			if exited or state ~= M.STATE_STOPPING then return end
			pcall(handle.kill)
		end)
	end

	--- The current lifecycle state (one of M.STATE_*).
	function server.state() return state end

	--- Why the server failed, or nil.
	function server.failure() return failure end

	return server
end

return M
