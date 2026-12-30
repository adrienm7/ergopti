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
local Digest = require("tests.support.core.fs.digest_double")

local PATH, HASH, OUTPUT_BYTES = Digest.PATH, Digest.HASH, Digest.OUTPUT_BYTES
local native, load_digest, recorder = Digest.native, Digest.load, Digest.recorder
local end_streams, assert_released = Digest.end_streams, Digest.assert_released
local DEFAULT_TIMEOUT_MS = require("core.timing.engine.timings").ms("adapters", "default_timeout_ms")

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
end)

helpers.describe("file digest: answers of the child", function()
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
end)

helpers.describe("file digest: refused native steps", function()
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
