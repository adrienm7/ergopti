--- tests/unit/core/process/test_shell_runner_async_answers.lua

--- ==============================================================================
--- MODULE: Answers of a Program Run Without Blocking
--- DESCRIPTION:
--- What the shell runner asks of the native owner, how it words each of its
--- endings, and what a caller holds when a start was refused or came to an end
--- before it was over.
--- ==============================================================================

local h = require("tests.helpers")
local World = require("tests.support.core.shell_world")
local Errors = require("diagnostics.engine.adapter_errors")

--- Runs a case over a scripted native owner; w.finish(result) ends its child.
--- @param operation table Fields of the operation it answers with.
--- @param body function Receives (runner, w).
--- @param early table|nil A result delivered before the start returns.
local function with_owner(operation, body, early)
	local owned = {}
	World.run({ owned = owned, luv = {} }, function(runner, w)
		local listeners = {}
		w.cancels, w.answers = 0, {}
		function operation.cancel(self) assert(self == operation); w.cancels = w.cancels + 1; return "cancel answer" end
		function operation.is_settled(self) assert(self == operation); return operation.settled == true end
		function operation.on_settled(self, listener) assert(self == operation); listeners[#listeners + 1] = listener; return "subscribed" end
		function owned.start(program, args, options, publish)
			w.asked, w.publish = { program, args, options }, publish
			if early then operation.result = early; publish(early) end
			return operation
		end
		function w.settle(result)
			operation.settled, operation.result = true, result
			w.now = w.now + 5
			for _, listener in ipairs(listeners) do listener() end
		end
		function w.finish(result) w.now = w.now + 5; operation.result = result; w.publish(result); w.settle(result) end
		function w.run(options) return runner.run_async("/usr/bin/df", { "-P" }, options or { timeout_ms = 40 }, function(answer) w.answers[#w.answers + 1] = answer; if w.raise then error("reader gone", 0) end end) end
		body(runner, w)
	end)
end

--- A native result.
local function native(code, reason) return { ok = reason == nil, exit_code = code, stdout = "out", stderr = "err", error = reason } end

--- The answer a caller hears.
local function answer(ok, code, message, late, over) return { ok = ok, code = code, stdout = "out", stderr = "err", error = message, timed_out = late == true, overflow = over == true } end

h.describe("shell runner: a program run without blocking", function()
	h.it("(shell-async) asks for its own child, bounded in time and text", function()
		with_owner({ started = true }, function(_, w)
			w.run({ timeout_ms = "40" })
			local first = w.asked
			h.assert_eq({ first[1], first[2], first[3].timeout_ms, first[3].max_output_bytes }, { "/usr/bin/df", { "-P" }, 40, 65536 })
			h.assert_contains(first[3].owner, "shell_runner:")
			w.run({ timeout_ms = 1, max_output_bytes = 1 })
			h.assert_eq({ w.asked[3].timeout_ms, w.asked[3].max_output_bytes, w.asked[3].owner ~= first[3].owner }, { 1, 1, true })
		end)
	end)

	h.it("(shell-async) words each ending, records it once and tells it once", function()
		for index, case in ipairs({
			{ native(0), answer(true, 0) }, { native(3, Errors.PROCESS_EXITED_UNSUCCESSFULLY), answer(false, 3, "exit code 3") },
			{ native(143, Errors.PROCESS_DEADLINE_EXCEEDED), answer(false, nil, "timeout", true) }, { native(137, Errors.PROCESS_OUTPUT_EXCEEDS_BOUND), answer(false, nil, "output over 65536 bytes", false, true) },
			{ native(9, "native output read failed"), answer(false, 9, "native output read failed") },
		}) do
			with_owner({ started = true }, function(_, w)
				w.run()
				w.finish(case[1])
				h.assert_eq({ w.answers, w.records, w.logs }, { { case[2] }, { "count shell.spawns", "process./usr/bin/df 5", "exit /usr/bin/df " .. case[1].exit_code .. " 5" }, {} }, "case " .. index)
			end)
		end
	end)

	h.it("(shell-async) holds an ending that came inside the start", function()
		with_owner({ started = true }, function(_, w)
			local handle = w.run()
			h.assert_eq({ w.answers, type(handle) }, { { answer(true, 0) }, "table" })
		end, native(0))
	end)

	h.it("(shell-async) gives the child to its caller", function()
		with_owner({ started = true }, function(_, w)
			local handle, refusal = w.run()
			local heard = 0
			h.assert_eq({ refusal, handle.cancel(), handle.on_settled(function() heard = heard + 1 end), w.cancels }, { nil, "cancel answer", "subscribed", 1 })
			w.settle({ exit_code = nil })
			h.assert_eq({ heard, w.answers, w.records[3] }, { 1, {}, "exit /usr/bin/df -1 5" }, "a cancelled child is still recorded")
		end)
	end)

	h.it("(shell-async) survives a caller that raises", function()
		with_owner({ started = true }, function(_, w)
			w.raise = true
			w.run()
			w.finish(native(0))
			h.assert_eq({ #w.answers, w.logs }, { 1, { "error: run_async() callback for /usr/bin/df raised: reader gone." } })
		end)
	end)
end)

h.describe("shell runner: a start that was refused", function()
	h.it("(shell-async) says which step it was, and tells the callback nothing", function()
		for reason, message in pairs({ [Errors.PROCESS_HANDLE_ALLOCATION_FAILED] = "handle allocation failed", [Errors.PROCESS_DEADLINE_REFUSED] = "timeout activation failed",
			[Errors.PROCESS_OUTPUT_WATCH_REFUSED] = "pipe activation failed", [Errors.PROCESS_DISPATCH_FAILED] = "spawn failed: " .. Errors.PROCESS_DISPATCH_FAILED, other = "other" }) do
			for _, started in ipairs({ false, true }) do
				with_owner({ started = started, error = reason, settled = true }, function(_, w)
					h.assert_eq({ w.run() }, { nil, message }, message)
					w.publish(native(0))
					h.assert_eq(w.answers, {}, message)
				end, native(-1, reason))
			end
		end
		with_owner({ started = false, error = Errors.PROCESS_DISPATCH_FAILED, spawn_error_code = "EACCES", settled = true }, function(_, w) h.assert_eq({ w.run() }, { nil, "spawn failed: EACCES" }) end)
		with_owner({ started = false, settled = true }, function(_, w) h.assert_eq({ w.run() }, { nil, "native process admission refused" }) end)
	end)

	h.it("(shell-async) leaves what is not closed yet to its caller", function()
		with_owner({ started = false, error = "other" }, function(_, w)
			local handle, message, cleanup = w.run()
			h.assert_eq({ handle, message, cleanup.cancel(), cleanup.on_settled(function() end), w.cancels }, { nil, "other", "cancel answer", "subscribed", 1 })
		end)
	end)

	h.it("(shell-async) starts nothing for a request it cannot bound", function()
		with_owner({ started = true }, function(runner, w)
			local function callback() end
			local time, text = "a positive timeout_ms within the timer ceiling is required", "max_output_bytes must be a positive integer"
			for index, case in ipairs({ { "", {}, { timeout_ms = 1 }, callback, "executable must be a non-empty string" }, { "/x", { 7 }, { timeout_ms = 1 }, callback, "argument 1 must be a string, got number" }, { "/x", {}, { timeout_ms = 1 }, 7, "a callback is required" },
				{ "/x", {}, nil, callback, time }, { "/x", {}, 7, callback, time }, { "/x", {}, {}, callback, time }, { "/x", {}, { timeout_ms = 0 }, callback, time }, { "/x", {}, { timeout_ms = -1 }, callback, time }, { "/x", {}, { timeout_ms = 1e300 }, callback, time },
				{ "/x", {}, { timeout_ms = 1, max_output_bytes = 0 }, callback, text }, { "/x", {}, { timeout_ms = 1, max_output_bytes = 1.5 }, callback, text }, { "/x", {}, { timeout_ms = 1, max_output_bytes = "9" }, callback, text } }) do
				h.assert_eq({ runner.run_async(case[1], case[2], case[3], case[4]) }, { nil, case[5] }, "case " .. index)
			end
			h.assert_nil(w.asked)
		end)
		World.run({ luv = false }, function(runner) h.assert_eq({ runner.run_async("/x", {}, { timeout_ms = 1 }, function() end) }, { nil, "asynchronous execution needs libuv" }) end)
	end)

	h.it("(shell-async) hands a test the whole request", function()
		with_owner({ started = true }, function(runner, w)
			local heard
			local function callback() end
			runner._set_async_runner(function(...) heard = { ... }; return nil, "simulated" end)
			h.assert_eq({ runner.run_async("p", { "a" }, { timeout_ms = 3 }, callback) }, { nil, "simulated" })
			h.assert_eq({ heard[1], heard[2], heard[3], heard[4] == callback, w.asked }, { "p", { "a" }, { timeout_ms = 3 }, true })
			for _, reset in ipairs({ function() runner._reset_async_runner() end, function() runner._set_async_runner(nil) end, function() runner._set_async_runner(7) end }) do
				runner._set_async_runner(function() return nil end)
				reset()
				w.asked = nil
				h.assert_eq({ type(w.run()), type(w.asked) }, { "table", "table" })
			end
		end)
	end)
end)
