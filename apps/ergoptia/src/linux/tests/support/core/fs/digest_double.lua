--- tests/support/core/fs/digest_double.lua

--- ==============================================================================
--- MODULE: File Digest Double
--- DESCRIPTION:
--- A recording libuv for the tests of core/fs/adapters/file_digest.lua, and a
--- private adapter loaded on it.
---
--- FEATURES & RATIONALE:
--- 1. The double refuses what libuv refuses (a call on something that is no
---    handle, a program that is not a string), so a careless release fails.
--- 2. Every close is counted on its handle: a case asserts one, not "closed".
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.fs.adapters.file_digest"

local M = {}

-- The file every case hashes, and its hash.
M.PATH = "/tmp/release.part"
M.HASH = string.rep("a1", 32)
-- The most bytes one stream may give.
M.OUTPUT_BYTES = require("core.timing.engine.timings").count("limits", "file_digest_output_bytes")

--- Builds the libuv surface the adapter uses, recording every call.
--- @param overrides table|nil Native functions to replace; false removes one.
--- @return table luv
--- @return table state { handles, kills, requests, closes, timer_start }
function M.native(overrides)
	local state = { handles = {}, kills = {}, requests = {}, read_stops = {}, timer_stops = {}, foreign = 0 }
	local luv = {}

	--- Records a new native handle.
	local function handle(kind, detail)
		local value = { kind = kind, detail = detail, closes = 0 }
		state.handles[#state.handles + 1] = value
		return value
	end

	--- Refuses, as libuv does, a call on something that is no handle.
	local function admitted(value)
		if type(value) ~= "table" then state.foreign = state.foreign + 1; error("bad argument #1 (expected uv handle)") end
	end

	function luv.new_pipe(ipc) return handle("pipe", ipc) end
	function luv.new_timer() return handle("timer") end
	function luv.update_time() end
	function luv.timer_start(timer, timeout_ms, repeat_ms, callback)
		state.timer = { handle = timer, timeout_ms = timeout_ms, repeat_ms = repeat_ms, fire = callback }
		return 0
	end
	function luv.timer_stop(timer) admitted(timer); state.timer_stops[#state.timer_stops + 1] = timer; return 0 end
	function luv.read_start(pipe, callback) pipe.read = callback; return 0 end
	function luv.read_stop(pipe) admitted(pipe); state.read_stops[#state.read_stops + 1] = pipe; return 0 end
	function luv.is_closing(value) admitted(value); return value.closes > 0 end
	function luv.close(value)
		admitted(value)
		value.closes = value.closes + 1
	end
	function luv.kill(pid, signal)
		state.kills[#state.kills + 1] = { pid, signal }
		if state.refuse_kills then return nil, "EPERM: operation not permitted", "EPERM" end
		return 0
	end
	function luv.spawn(program, options, callback)
		if type(program) ~= "string" then error("bad argument #1 to 'spawn' (string expected)") end
		local pid = 500 + #state.requests
		local process = handle("process")
		state.requests[#state.requests + 1] = { program = program, options = options, exit = callback, process = process,
			stdout = options.stdio[2], stderr = options.stdio[3], pid = pid }
		return process, pid
	end
	for name, replacement in pairs(overrides or {}) do luv[name] = replacement or nil end
	return luv, state
end

--- Loads a private adapter on a libuv double and a recording logger.
--- @param luv table|false The double; false makes the binding unavailable.
--- @return table digest
--- @return table records Level of each record, "error" or "debug".
function M.load(luv)
	local restore = helpers.keep_loaded({ "luv", "core.logger.engine.shim" })
	local records, logger = {}, helpers.make_logger_stub()
	for _, level in ipairs({ "error", "debug" }) do
		logger[level] = function(owner)
			helpers.assert_eq(owner, MODULE)
			records[#records + 1] = level
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	local preload = package.preload.luv
	package.loaded.luv = luv or nil
	if not luv then package.preload.luv = function() error("luv is not installed") end end
	local ok, digest = pcall(helpers.fresh_module, MODULE)
	package.preload.luv = preload
	restore()
	if not ok then error(digest, 0) end
	return digest, records
end

--- A callback that records each result it receives.
--- @return function callback
--- @return table results List of { digest, error }.
function M.recorder()
	local results = {}
	return function(value, err) results[#results + 1] = { value or false, err or false } end, results
end

--- Ends both output streams.
--- @param request table
function M.end_streams(request)
	request.stdout.read(nil, nil)
	request.stderr.read(nil, nil)
end

--- Asserts that every allocated handle was closed exactly once.
--- @param state table
--- @param label string
function M.assert_released(state, label)
	for index, handle in ipairs(state.handles) do
		helpers.assert_eq(handle.closes, 1, label .. ": " .. handle.kind .. " " .. index)
	end
	helpers.assert_eq(state.foreign, 0, label .. ": a call on a handle that was never allocated")
end

return M
