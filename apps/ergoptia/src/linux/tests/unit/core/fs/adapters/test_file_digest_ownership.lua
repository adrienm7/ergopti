--- tests/unit/core/fs/adapters/test_file_digest_ownership.lua

--- ==============================================================================
--- MODULE: File Digest Ownership Tests (Linux)
--- DESCRIPTION:
--- Drives core/fs/adapters/file_digest.lua through a recording libuv double.
--- Every native handle is released exactly once, a refused step reports one
--- result and leaves nothing running, and an event that arrives after the
--- result neither publishes again nor signals a process group whose number may
--- already belong to something else.
---
--- FEATURES & RATIONALE:
--- 1. The double refuses what libuv refuses (a second close, a program that is
---    not a string), so a careless release fails the case.
--- 2. The real sha256sum is covered by the native fixtures of
---    test_http_client_curl_file_digest_asynchronous.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.fs.adapters.file_digest"
local PATH = "/tmp/release.part"
local HASH = string.rep("a1", 32)
local DEFAULT_TIMEOUT_MS = require("core.timing.engine.timings").ms("adapters", "default_timeout_ms")
local OUTPUT_BYTES = require("core.timing.engine.timings").count("limits", "file_digest_output_bytes")

--- Builds the libuv surface the adapter uses, recording every call.
--- @param overrides table|nil Native functions to replace; false removes one.
--- @return table luv
--- @return table state { handles, kills, requests, closes, timer_start }
local function native(overrides)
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
local function load_digest(luv)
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
local function recorder()
	local results = {}
	return function(value, err) results[#results + 1] = { value or false, err or false } end, results
end

--- Ends both output streams.
--- @param request table
local function end_streams(request)
	request.stdout.read(nil, nil)
	request.stderr.read(nil, nil)
end

--- Asserts that every allocated handle was closed exactly once.
--- @param state table
--- @param label string
local function assert_released(state, label)
	for index, handle in ipairs(state.handles) do
		helpers.assert_eq(handle.closes, 1, label .. ": " .. handle.kind .. " " .. index)
	end
	helpers.assert_eq(state.foreign, 0, label .. ": a call on a handle that was never allocated")
end

helpers.describe("file digest: requests", function()
	helpers.it("runs the trusted sha256sum in its own group with a bounded wait", function()
		local luv, state = native()
		local digest, records = load_digest(luv)
		local callback, results = recorder()
		helpers.assert_eq(digest.HAS_ASYNC, true)
		helpers.assert_eq(digest.sha256(PATH, nil, callback), true)
		local request = state.requests[1]
		helpers.assert_eq(request.program, require("core.process.engine.system_commands").path("sha256sum"))
		helpers.assert_eq(request.options.args, { "--binary", "--zero", "--", PATH })
		helpers.assert_eq(request.options.detached, true)
		helpers.assert_nil(request.options.stdio[1])
		helpers.assert_eq({ request.stdout.kind, request.stderr.kind }, { "pipe", "pipe" })
		helpers.assert_true(request.stdout ~= request.stderr)
		helpers.assert_eq({ request.stdout.detail, request.stderr.detail }, { false, false })
		helpers.assert_eq({ state.timer.timeout_ms, state.timer.repeat_ms }, { DEFAULT_TIMEOUT_MS, 0 })
		helpers.assert_eq(results, {})
		helpers.assert_eq(records, { "debug" })
	end)

	helpers.it("completes once the exit and both ends of stream arrived, in any order", function()
		local steps = {
			stdout = function(request) request.stdout.read(nil, nil) end,
			stderr = function(request) request.stderr.read(nil, nil) end,
			exit = function(request) request.exit(0, 0) end,
		}
		for _, order in ipairs({ { "stdout", "stderr", "exit" }, { "exit", "stderr", "stdout" }, { "stdout", "exit", "stderr" },
			{ "stderr", "exit", "stdout" } }) do
			local label = table.concat(order, ", ")
			local luv, state = native()
			local digest, records = load_digest(luv)
			local callback, results = recorder()
			digest.sha256(PATH, {}, callback)
			local request = state.requests[1]
			request.stdout.read(nil, HASH:upper():sub(1, 20))
			request.stdout.read(nil, HASH:upper():sub(21) .. " *" .. PATH .. "\0")
			for index = 1, 2 do steps[order[index]](request) end
			helpers.assert_eq(results, {}, label)
			helpers.assert_eq(digest.isActive(), true, label)
			steps[order[3]](request)
			helpers.assert_eq(results, { { HASH, false } }, label)
			helpers.assert_eq(digest.isActive(), false, label)
			assert_released(state, label)
			helpers.assert_eq(state.read_stops, { request.stdout, request.stderr }, label)
			helpers.assert_eq(state.timer_stops, { state.timer.handle }, label)
			helpers.assert_eq(state.kills, {}, label)
			helpers.assert_eq(records, { "debug" }, label)
		end
	end)

	helpers.it("names a failed child by its message, its exit code or its signal", function()
		for _, case in ipairs({
			{ "sha256sum: no such file\n", 1, 0, "sha256sum: no such file\n" },
			{ "", 1, 0, "sha256sum exited with code 1" },
			{ "", 0, 9, "sha256sum exited with code 137" },
		}) do
			local luv, state = native()
			local digest, records = load_digest(luv)
			local callback, results = recorder()
			digest.sha256(PATH, {}, callback)
			state.requests[1].stdout.read(nil, HASH .. " *" .. PATH .. "\0")
			if case[1] ~= "" then state.requests[1].stderr.read(nil, case[1]) end
			end_streams(state.requests[1])
			state.requests[1].exit(case[2], case[3])
			helpers.assert_eq(results, { { false, case[4] } })
			assert_released(state, case[4])
			helpers.assert_eq(records, { "debug", "error" })
		end
	end)

	helpers.it("accepts only one complete SHA-256 receipt", function()
		for _, output in ipairs({ "", HASH, HASH:sub(2) .. " *x", HASH .. "a *x", "\\" .. HASH .. " *x", HASH .. "  x", HASH .. " x" }) do
			local luv, state = native()
			local digest = load_digest(luv)
			local callback, results = recorder()
			digest.sha256(PATH, {}, callback)
			if output ~= "" then state.requests[1].stdout.read(nil, output) end
			end_streams(state.requests[1])
			state.requests[1].exit(0, 0)
			-- Text mode writes two spaces and binary mode a space and a star.
			local expected = output == HASH .. "  x" and { HASH, false } or { false, "invalid sha256sum output" }
			helpers.assert_eq(results, { expected }, output)
			assert_released(state, output)
		end
	end)

	helpers.it("reads output up to its bound, the path's own bytes apart", function()
		local luv, state = native()
		local digest = load_digest(luv)
		local callback, results = recorder()
		digest.sha256(PATH, {}, callback)
		local receipt = HASH .. " *"
		state.requests[1].stdout.read(nil, receipt .. string.rep("p", OUTPUT_BYTES + #PATH - #receipt))
		state.requests[1].stderr.read(nil, string.rep("w", OUTPUT_BYTES))
		end_streams(state.requests[1])
		state.requests[1].exit(0, 0)
		helpers.assert_eq(results, { { HASH, false } })
		helpers.assert_eq(state.kills, {})
		for _, stream in ipairs({ "stdout", "stderr" }) do
			luv, state = native()
			digest = load_digest(luv)
			callback, results = recorder()
			digest.sha256(PATH, {}, callback)
			state.requests[1][stream].read(nil, string.rep("x", OUTPUT_BYTES + (stream == "stdout" and #PATH or 0)))
			helpers.assert_eq(results, {}, stream)
			state.requests[1][stream].read(nil, "x")
			helpers.assert_eq(results, { { false, "sha256sum output exceeds limit" } }, stream)
			helpers.assert_eq(state.kills, { { -500, "sigterm" }, { -500, "sigkill" } }, stream)
		end
	end)
end)

helpers.describe("file digest: refusals", function()
	helpers.it("refuses a path or a deadline before it touches the current request", function()
		local luv, state = native()
		local digest = load_digest(luv)
		local callback, results = recorder()
		helpers.assert_eq(digest.sha256(PATH, {}, callback), true)
		local handles = #state.handles
		local cases = {
			{ "relative", {}, "invalid digest path" }, { "", {}, "invalid digest path" }, { 7, {}, "invalid digest path" },
			{ PATH, { timeout_ms = 0 }, "invalid digest deadline" }, { PATH, { timeout_ms = -1 }, "invalid digest deadline" },
			{ PATH, { timeout_ms = "25" }, "invalid digest deadline" }, { PATH, { timeout_ms = 0 / 0 }, "invalid digest deadline" },
			{ PATH, { timeout_ms = 2 ^ 54 }, "invalid digest deadline" }, { PATH, { timeout_ms = false }, "invalid digest deadline" },
		}
		for _, case in ipairs(cases) do
			local refused, refusals = recorder()
			helpers.assert_eq(digest.sha256(case[1], case[2], refused), false, case[3])
			helpers.assert_eq(refusals, { { false, case[3] } })
			-- The refusal is the answer when no callback was given.
			helpers.assert_eq(digest.sha256(case[1], case[2]), false)
		end
		local refused, refusals = recorder()
		helpers.assert_eq(digest.sha256("/tmp/a\0b", {}, refused), false)
		helpers.assert_eq(#refusals, 1)
		helpers.assert_contains(refusals[1][2], "sha256sum argument vector refused: ")
		helpers.assert_true(#refusals[1][2] > #"sha256sum argument vector refused: ")
		helpers.assert_eq({ #state.handles, #state.kills, #results, state.foreign }, { handles, 0, 0, 0 })
		helpers.assert_eq(digest.isActive(), true)
	end)

	helpers.it("admits the smallest deadline and passes it on", function()
		for _, timeout_ms in ipairs({ 0.5, 1, 2 ^ 53 }) do
			local luv, state = native()
			helpers.assert_eq(load_digest(luv).sha256(PATH, { timeout_ms = timeout_ms }, function() end), true)
			helpers.assert_eq(state.timer.timeout_ms, timeout_ms)
		end
	end)

	helpers.it("reports an unavailable runtime instead of blocking", function()
		for _, luv in ipairs({ false, (native({ spawn = false })) }) do
			local digest = load_digest(luv)
			local callback, results = recorder()
			helpers.assert_eq(digest.HAS_ASYNC, luv ~= false)
			helpers.assert_eq(digest.sha256(PATH, {}, callback), false)
			helpers.assert_eq(results, { { false, "asynchronous digest unavailable" } })
			helpers.assert_eq(digest.isActive(), false)
		end
	end)

	helpers.it("stops at the first refused native step and releases what it had", function()
		local function none() return nil, "ENOMEM: not enough memory", "ENOMEM" end
		local function raises() error("native refusal") end
		local function refuses() return false end
		--- Refuses only the nth read_start.
		local function nth_read(count, refusal)
			local calls, luv = 0, native()
			return function(pipe, callback)
				calls = calls + 1
				if calls == count then return refusal() end
				return luv.read_start(pipe, callback)
			end
		end
		local cases = {
			{ "timer constructor", { new_timer = none }, 2, "libuv handle allocation failed" },
			{ "timer constructor raises", { new_timer = raises }, 2, "libuv handle allocation failed" },
			{ "stdout constructor", { new_pipe = none }, 0, "libuv handle allocation failed" },
			{ "deadline nil", { timer_start = none }, 3, "timeout activation failed" },
			{ "deadline false", { timer_start = refuses }, 3, "timeout activation failed" },
			{ "deadline raises", { timer_start = raises }, 3, "timeout activation failed" },
			{ "spawn", { spawn = function() return nil, "EACCES: permission denied", "EACCES" end }, 3, "sha256sum spawn failed: EACCES" },
			{ "spawn raises", { spawn = function() error("no memory", 0) end }, 3, "sha256sum spawn failed: no memory" },
		}
		for _, refusal in ipairs({ none, refuses, raises }) do
			for count = 1, 2 do
				cases[#cases + 1] = { "read " .. count, { read_start = nth_read(count, refusal) }, 4, "pipe activation failed", true }
			end
		end
		for _, case in ipairs(cases) do
			local luv, state = native(case[2])
			local digest, records = load_digest(luv)
			local callback, results = recorder()
			helpers.assert_eq(digest.sha256(PATH, {}, callback), false, case[1])
			helpers.assert_eq(results, { { false, case[4] } }, case[1])
			helpers.assert_eq(#state.handles, case[3], case[1])
			helpers.assert_eq(digest.isActive(), false, case[1])
			helpers.assert_eq(records, { "error" }, case[1])
			if case[5] then
				helpers.assert_eq(state.kills, { { -500, "sigterm" }, { -500, "sigkill" } }, case[1])
				helpers.assert_eq(state.requests[1].process.closes, 0, "the process stays owned until it exits")
				state.requests[1].exit(0, 15)
			end
			assert_released(state, case[1])
			helpers.assert_eq(#results, 1, case[1])
		end
	end)

	helpers.it("stops allocating at the refused pipe", function()
		for refused = 1, 2 do
			local calls = 0
			local luv, state = native()
			local new_pipe = luv.new_pipe
			luv.new_pipe = function(ipc)
				calls = calls + 1
				if calls == refused then return nil end
				return new_pipe(ipc)
			end
			local callback, results = recorder()
			helpers.assert_eq(load_digest(luv).sha256(PATH, {}, callback), false)
			helpers.assert_eq(results, { { false, "libuv handle allocation failed" } })
			helpers.assert_eq(#state.handles, refused - 1, "pipe " .. refused)
			assert_released(state, "pipe " .. refused)
		end
	end)

	helpers.it("refuses when the host has no trusted sha256sum", function()
		local luv, state = native()
		local digest = load_digest(luv)
		local callback, results = recorder()
		local dispatched = helpers.with_available_programs({ sha256sum = false }, function()
			return digest.sha256(PATH, {}, callback)
		end)
		helpers.assert_eq(dispatched, false)
		helpers.assert_eq(#results, 1)
		helpers.assert_contains(results[1][2], "sha256sum spawn failed: ")
		assert_released(state, "absent program")
	end)
end)

helpers.describe("file digest: end of a request", function()
	helpers.it("keeps its first result whatever arrives later, and signals nothing", function()
		local luv, state = native()
		local digest = load_digest(luv)
		local callback, results = recorder()
		digest.sha256(PATH, {}, callback)
		local request = state.requests[1]
		request.stdout.read(nil, HASH .. " *" .. PATH .. "\0")
		end_streams(request)
		request.exit(0, 0)
		state.timer.fire()
		request.stdout.read("EIO", nil)
		request.stderr.read(nil, string.rep("x", OUTPUT_BYTES + 1))
		request.exit(1, 0)
		helpers.assert_eq(results, { { HASH, false } })
		helpers.assert_eq(state.kills, {})
		assert_released(state, "late events")
	end)

	helpers.it("ends a request on its deadline or on a read error, once", function()
		for _, case in ipairs({
			{ "timeout", function(state) state.timer.fire() end },
			{ "EIO", function(state) state.requests[1].stdout.read("EIO", nil) end },
			{ "EPIPE", function(state) state.requests[1].stderr.read("EPIPE", nil) end },
		}) do
			local luv, state = native()
			local digest = load_digest(luv)
			local callback, results = recorder()
			digest.sha256(PATH, {}, callback)
			case[2](state)
			helpers.assert_eq(results, { { false, case[1] } })
			helpers.assert_eq(state.kills, { { -500, "sigterm" }, { -500, "sigkill" } })
			helpers.assert_eq(digest.isActive(), false)
			helpers.assert_eq(state.requests[1].process.closes, 0, "the process stays owned until it exits")
			state.requests[1].exit(0, 15)
			helpers.assert_eq(#results, 1)
			assert_released(state, case[1])
		end
	end)

	helpers.it("keeps the first cause while a refused signal leaves the child alive", function()
		local luv, state = native()
		local digest = load_digest(luv)
		local callback, results = recorder()
		digest.sha256(PATH, {}, callback)
		state.refuse_kills = true
		local request = state.requests[1]
		request.stdout.read("EIO", nil)
		request.stderr.read("EPIPE", nil)
		request.stdout.read(nil, HASH .. " *" .. PATH .. "\0")
		helpers.assert_eq({ #results, #state.kills, digest.isActive() }, { 0, 1, true })
		end_streams(request)
		request.exit(0, 0)
		helpers.assert_eq(results, { { false, "EIO" } })
		helpers.assert_eq(digest.isActive(), false)
		assert_released(state, "refused signal")
	end)

	helpers.it("releases a handle once when libuv cannot say whether it closes", function()
		for _, is_closing in ipairs({ false, function() error("no answer") end, function() return nil end }) do
			local luv, state = native({ is_closing = is_closing })
			local digest = load_digest(luv)
			local callback, results = recorder()
			digest.sha256(PATH, {}, callback)
			end_streams(state.requests[1])
			state.requests[1].exit(1, 0)
			helpers.assert_eq(#results, 1)
			assert_released(state, "is_closing " .. tostring(is_closing))
		end
		-- A handle the loop's own shutdown already closed is left alone.
		local luv, state = native()
		local digest = load_digest(luv)
		digest.sha256(PATH, {}, function() end)
		luv.close(state.timer.handle)
		digest.cancel()
		helpers.assert_eq(state.timer.handle.closes, 1)
	end)

	helpers.it("works on a binding that has no read_stop", function()
		local luv, state = native({ read_stop = false })
		local digest = load_digest(luv)
		local callback, results = recorder()
		digest.sha256(PATH, {}, callback)
		end_streams(state.requests[1])
		state.requests[1].exit(1, 0)
		helpers.assert_eq(#results, 1)
		assert_released(state, "no read_stop")
	end)

	helpers.it("lets the callback start the next digest of the same owner, and contains its error", function()
		local luv, state = native()
		local digest, records = load_digest(luv)
		local active, dispatched
		digest.sha256(PATH, { owner = "updater" }, function()
			active = digest.isActive("updater")
			dispatched = digest.sha256("/tmp/next.part", { owner = "updater" }, function() end)
			error("callback failure")
		end)
		end_streams(state.requests[1])
		state.requests[1].exit(1, 0)
		helpers.assert_eq({ active, dispatched, digest.isActive("updater") }, { false, true, true })
		helpers.assert_eq(state.requests[2].options.args[4], "/tmp/next.part")
		helpers.assert_eq(records, { "debug", "error", "debug", "error" })
		-- A digest nobody waits for still ends cleanly.
		digest.sha256(PATH, { owner = "silent" }, nil)
		end_streams(state.requests[3])
		state.requests[3].exit(1, 0)
		helpers.assert_eq(digest.isActive("silent"), false)
		helpers.assert_eq(#records, 6, "a missing callback is no error of its own")
	end)
end)

helpers.describe("file digest: owners", function()
	helpers.it("replaces and cancels only the request of the same owner, silently", function()
		local luv, state = native()
		local digest, records = load_digest(luv)
		local first, first_results = recorder()
		local second, second_results = recorder()
		local other, other_results = recorder()
		digest.sha256(PATH, { owner = "" }, first)
		digest.sha256(PATH, { owner = "other" }, other)
		helpers.assert_eq(digest.sha256(PATH, { owner = 7 }, second), true)
		helpers.assert_eq(state.kills, { { -500, "sigterm" }, { -500, "sigkill" } })
		for _, unnamed in ipairs({ "", "default", 7, false }) do
			helpers.assert_eq(digest.isActive(unnamed), true, "unnamed owner " .. tostring(unnamed))
		end
		helpers.assert_eq({ digest.isActive("other"), digest.isActive("absent") }, { true, false })
		helpers.assert_eq(digest.cancel(), true)
		helpers.assert_eq(digest.cancel(), true, "nothing left to cancel")
		helpers.assert_eq(#state.kills, 4)
		helpers.assert_eq({ digest.isActive(), digest.isActive("other") }, { false, true })
		for _, request in ipairs(state.requests) do end_streams(request); request.exit(0, 15) end
		helpers.assert_eq({ first_results, second_results, #other_results }, { {}, {}, 1 })
		helpers.assert_eq(records, { "debug", "debug", "debug", "error" }, "only the other owner's failure is an error")
		assert_released(state, "cancelled requests")
	end)

	helpers.it("keeps a request whose process group refuses the signal", function()
		local luv, state = native()
		local digest, records = load_digest(luv)
		local callback, results = recorder()
		digest.sha256(PATH, {}, callback)
		state.refuse_kills = true
		helpers.assert_eq(digest.cancel(), false)
		local refused, refusals = recorder()
		helpers.assert_eq(digest.sha256(PATH, {}, refused), false)
		helpers.assert_eq(refusals, { { false, "previous digest cancellation failed" } })
		helpers.assert_eq({ digest.isActive(), #state.requests, #results }, { true, 1, 0 })
		helpers.assert_eq(records, { "debug", "error", "error" })
		state.refuse_kills = false
		helpers.assert_eq(digest.cancel(), true)
		helpers.assert_eq({ digest.isActive(), #results }, { false, 0 })
	end)
end)
