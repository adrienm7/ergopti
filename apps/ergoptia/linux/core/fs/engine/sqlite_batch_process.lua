--- core/fs/engine/sqlite_batch_process.lua
--- ==============================================================================
--- MODULE: Private SQLite Batch Process
--- DESCRIPTION:
--- Runs the metrics store's asynchronous scripts on one long-lived sqlite3,
--- through an owned stdin pipe and independently of the shell argv limit. A
--- flush is three scripts (reservation, commit, marker cleanup): a process for
--- each held the loop that reads the keyboard for its start, every 5 seconds.
---
--- FEATURES & RATIONALE:
--- 1. One worker per store, started by the first script. Each script is
---    acknowledged by its own token (sqlite_frame.lua), read off the loop.
--- 2. `-bail` ends the worker on the first refused statement and rolls its
---    batch back, as one process per script did. A script whose worker ended
---    before the token is not acknowledged, and the next one starts a worker.
--- 3. A script past its deadline, a cancelled one and an answer out of frame
---    end the worker: its state is unknown. Their request settles only with
---    that native process.
--- 4. Only the caller's small protocol stdout is staged; native errors and
---    private SQL never enter process output tails or logs.
--- 5. The worker binds its life to the daemon before it becomes sqlite3
---    (sqlite_process_worker.lua). M.close() ends it at the end of the session.
--- ==============================================================================

local M = {}
local OwnedProcess = require("core.process.adapters.owned_process")
local Frame = require("core.fs.engine.sqlite_frame")
local Monotonic = require("core.logger.engine.monotonic")
local Paths = require("core.fs.engine.paths")
local loaded, Native = pcall(require, "luv")
if not loaded then Native = nil end

-- The scripts answer an id, a count or nothing: more is not their protocol.
local MAX_ANSWER_BYTES = require("core.timing.engine.timings").count("limits", "sqlite_flush_protocol_bytes")
-- The process owner bounds what a child may print over its whole life. A worker
-- is replaced between two scripts well before it, never cut inside one.
local RECYCLE_FRACTION = 0.5

-- The worker that takes the next script, or nil.
local _worker = nil
-- Workers asked to end whose process is not settled yet.
local _retiring = {}





-- =========================
-- =========================
-- ======= 1/ Worker =======
-- =========================
-- =========================

--- The owner of the worker's standard input. The pipe stays open between
--- scripts, so it settles when the worker is retired, not after a script.
local function new_input(pipe)
	local input = { handle = pipe }
	local state = { pending = 0, ended = false, failed = false, listeners = {} }

	local function settle()
		if not input:is_settled() then return end
		local listeners = state.listeners
		state.listeners = {}
		for _, listener in ipairs(listeners) do pcall(listener) end
	end

	-- A throwing native submit may already own work. Only its captured callback
	-- can retire that exact request; failure cannot invent a cleanup receipt.
	local function submit(invoke, callback)
		local live = true
		state.pending = state.pending + 1
		local function retire(err)
			if not live then return end
			live = false
			state.pending = state.pending - 1
			if err then state.failed, state.ended = true, true end
			callback(err)
			settle()
		end
		local called, request = pcall(invoke, retire)
		if called and not request then retire("native stdin submission refused") end
	end

	--- Queues one script; callback(err) comes once its bytes left the daemon.
	function input:write(text, callback)
		submit(function(done) return Native.write(pipe, text, done) end, callback)
	end
	--- Ends the input after what is queued, which ends an idle sqlite3.
	function input:finish()
		if state.ended then return end
		submit(function(done) return Native.shutdown(pipe, done) end, function() state.ended = true end)
	end
	--- The process is gone or going: nothing more is written.
	function input:release()
		state.ended = true
		settle()
	end
	function input:is_settled() return state.ended and state.pending == 0 end
	function input:can_close() return self:is_settled() end
	function input:result() return { ok = not state.failed } end
	function input:on_settled(listener)
		if type(listener) ~= "function" then return false end
		if self:is_settled() then pcall(listener) else state.listeners[#state.listeners + 1] = listener end
		return true
	end
	function input:cancel()
		state.failed = true
		self:release()
		return self:is_settled()
	end
	return input
end

--- Hands stdout to the script being run; a byte outside one is out of frame.
local function receive(worker, chunk)
	local request = worker.request
	if not request or request.acknowledged then
		worker.operation:cancel()
		return
	end
	request.received = request.received .. chunk
	local body, trailing = Frame.split(request.received, request.token)
	if body and trailing == "" and #body <= MAX_ANSWER_BYTES then
		request.acknowledged, request.received = body, ""
	elseif body or #request.received > MAX_ANSWER_BYTES + #request.token + 1 then
		request.received = ""
		worker.operation:cancel()
	end
end

--- Starts one parent-bound sqlite3 on a store.
--- @return table|nil worker Nil when no pipe could be allocated.
local function start_worker(path)
	-- libuv timer_start uses cached loop time. Synchronous reads/initialization
	-- may precede the first loop tick; anchor this NEW operation to now before
	-- acquiring any native resource. Never refresh or reset a running deadline.
	Native.update_time()
	-- Production is LuaJIT. A PUC Lua parent used by the native compatibility
	-- suite still launches the installation's required LuaJIT for this FFI-only
	-- pre-exec binding; it never substitutes an unbound SQLite process.
	local executable = rawget(_G, "jit") and Native.exepath() or "luajit"
	local pipe = Native.new_pipe(false)
	if not pipe then return nil end
	local limit = require("ai.engine.policy.process_limits").defaults().max_output_bytes
	local worker = { path = path, input = new_input(pipe), printed = 0, recycle_bytes = limit * RECYCLE_FRACTION }
	-- A cancelled operation can end inside its own start.
	worker.operation = { cancel = function() worker.cancel_early = true end }
	worker.operation = OwnedProcess.start(executable, {
		Paths.driver_root() .. "/core/process/adapters/sqlite_process_worker.lua", string.format("%d", Native.os_getpid()),
		path:sub(1, 1) == "/" and path or ("./" .. path),
	}, {
		owner = "sqlite-batch-worker:" .. tostring(worker), stdin_owner = worker.input,
		capture_output = false, max_output_bytes = limit,
		on_output = function(chunk, stream)
			worker.printed = worker.printed + #chunk
			if stream == "stdout" then receive(worker, chunk) end
		end,
	}, function() end)
	if worker.cancel_early then worker.operation:cancel() end
	return worker
end

--- Whether a worker's process is still there to take or finish a script.
--- An exit seen here releases the input, which the process owner waits for.
local function is_alive(worker)
	if worker.operation:is_settled() then return false end
	if worker.operation:is_running() then return true end
	worker.input:release()
	return false
end

--- Takes a worker out of service: it ends at the end of its input.
local function retire(worker)
	if _worker == worker then _worker = nil end
	if worker.operation:is_settled() then return end
	_retiring[#_retiring + 1] = worker
	if is_alive(worker) then worker.input:finish() end
end

--- Forgets the retired workers whose process is settled.
--- @param on_waiting function|nil Called with each one still ending.
local function prune_retired(on_waiting)
	local left = {}
	for _, worker in ipairs(_retiring) do
		if is_alive(worker) and on_waiting then on_waiting(worker) end
		if not worker.operation:is_settled() then left[#left + 1] = worker end
	end
	_retiring = left
end

--- The worker for the next script on this store.
local function worker_for(path)
	prune_retired()
	local worker = _worker
	if worker and (worker.path ~= path or worker.printed >= worker.recycle_bytes or not is_alive(worker)) then
		retire(worker)
	end
	_worker = _worker or start_worker(path)
	return _worker
end





-- =============================
-- =============================
-- ======= 2/ Public API =======
-- =============================
-- =============================

--- Returns whether the required native event-loop transport is installed.
--- @return boolean
function M.is_available()
	return type(Native) == "table" and type(Native.update_time) == "function"
end

--- Runs one script with private in-memory SQL input. One at a time: the caller
--- polls a script to its end before the next.
--- @param path string Exact database path.
--- @param sql string Complete SQL script.
--- @param options table { timeout_ms }.
--- @return table|nil Retained request with poll(), cancel(), and is_settled().
function M.start(path, sql, options)
	assert(type(path) == "string" and path ~= "" and not path:find("\0", 1, true))
	assert(type(sql) == "string" and sql ~= "" and not sql:find("\0", 1, true))
	assert(type(options) == "table" and type(options.timeout_ms) == "number" and options.timeout_ms > 0)
	if not M.is_available() then return nil end
	assert(not (_worker and _worker.request), "the previous SQLite script is not settled")
	local worker = worker_for(path)
	if not worker then return nil end
	local started_at = Monotonic.now_ms()
	local state = { token = Frame.draw_token(sql), received = "", acknowledged = nil, written = false }
	local request, result = {}, nil
	worker.request = state

	local function finish(outcome)
		worker.request, result = nil, outcome
		if not outcome.ok then retire(worker) end
		return outcome
	end

	function request:poll()
		if result then return result end
		if state.acknowledged and state.written then return finish({ ok = true, output = state.acknowledged }) end
		if not is_alive(worker) then
			-- The refused script is over once its process and pipes are.
			if not worker.operation:is_settled() then return nil end
			return finish({ ok = false, exit_code = (worker.operation.result or {}).exit_code })
		end
		if Monotonic.now_ms() - started_at >= options.timeout_ms then worker.operation:cancel() end
		return nil
	end
	function request:is_settled() return self:poll() ~= nil end
	function request:cancel()
		if not result then worker.operation:cancel() end
		return self:is_settled()
	end

	if worker.operation.started == true then
		worker.input:write(Frame.payload(sql, state.token), function(err)
			state.written = err == nil
			if err then worker.operation:cancel() end
		end)
	end
	return request
end

--- Ends the worker, which holds the store open. Call again until it is true:
--- the process ends on the loop, and one that outlives its deadline is ended.
--- @param timeout_ms number Longest wait for a worker to end by itself.
--- @return boolean ended True when no process is left.
function M.close(timeout_ms)
	assert(type(timeout_ms) == "number" and timeout_ms > 0)
	if _worker and _worker.request then return false end
	if _worker then retire(_worker) end
	local now = Monotonic.now_ms()
	prune_retired(function(worker)
		worker.ending_since = worker.ending_since or now
		if now - worker.ending_since >= timeout_ms then worker.operation:cancel() end
	end)
	return #_retiring == 0
end

return M
