--- tests/unit/core/process/test_owned_process_start.lua

--- ==============================================================================
--- MODULE: Starting an Owned Process
--- DESCRIPTION:
--- What a start refuses before it touches the system, what it asks of the system
--- when it goes on, and what it owes when one of its steps is refused.
--- ==============================================================================

local h = require("tests.helpers")
local World = require("tests.support.core.process_world")
local Errors = require("diagnostics._generated.adapter_errors")

local with_world = World.run

--- What a child that never ran is worth.
local function nothing(reason) return { ok = false, exit_code = -1, stdout = "", stderr = "", error = reason } end

--- Asserts one refusal that left nothing behind.
local function refused(w, reason, name)
	h.assert_eq({ w.operation.started, w.operation.error, w.done, w.settled }, { false, reason, { nothing(reason) }, 1 }, name)
	h.assert_eq({ w.operation:is_settled(), w.operation:is_running(), w.operation:pid(), w.operation.cleanup_error }, { true, false, nil, nil }, name)
end

h.describe("owned process: requests it refuses", function()
	h.it("(process-start) says which part of the request is wrong, and touches nothing", function()
		local cases = {
			{ { owner = "" }, "a process owner is required" }, { { owner = 7 }, "a process owner is required" },
			{ {}, "argument vector refused: executable must be a non-empty string", "" }, { {}, "argument vector refused: argument 1 must be a string, got number", "/x", { 7 } },
			{ { env = { 7 } }, "invalid process environment" }, { { env = { "A=1", "=1" } }, "invalid process environment binding" }, { { env = { "A" } }, "invalid process environment binding" },
			{ { on_output = 7 }, "invalid output callback" },
			{ { capture_tail = 1 }, "invalid output capture policy" }, { { capture_output = 1 }, "invalid output retention policy" },
			{ { capture_output = false, capture_tail = true }, "private output cannot retain tails" },
		}
		for _, value in ipairs({ 0, -1, 1.5, "5" }) do
			cases[#cases + 1] = { { timeout_ms = value }, "invalid process deadline" }
			cases[#cases + 1] = { { max_output_bytes = value }, "invalid output bound" }
		end
		for _, value in ipairs({ 7, "", "tmp", "./x", "/a\0b" }) do cases[#cases + 1] = { { cwd = value }, "invalid process working directory" } end
		for index, case in ipairs(cases) do
			with_world(function(w)
				w.start(case[1], case[3], case[4])
				refused(w, case[2], "case " .. index)
				h.assert_eq(w.calls, {}, "case " .. index)
			end)
		end
	end)

	h.it("(process-start) tells nobody of a request whose right to run is not a question", function()
		with_world(function(w)
			w.start({ authorized = true })
			h.assert_eq({ w.operation.error, w.operation.started, w.operation.result, w.done, w.settled, w.calls }, { "invalid source admission", false, nothing("invalid source admission"), {}, 1, {} })
		end)
	end)

	h.it("(process-start) needs a completion and an owner", function()
		with_world(function(w)
			for _, callback in ipairs({ false, 7 }) do
				local operation = w.module.start("/x", {}, { owner = "case" }, callback)
				h.assert_eq({ operation.error, operation.started, operation:is_settled(), operation.result }, { "a completion callback is required", false, true, nothing("a completion callback is required") })
			end
			for _, options in ipairs({ false, "case" }) do
				h.assert_eq(w.module.start("/x", {}, options, function() end).error, "a process owner is required")
			end
			h.assert_eq(w.calls, {})
		end)
	end)

	h.it("(process-start) needs every native call it will make", function()
		with_world(function(w) w.start(); refused(w, "native asynchronous process support is unavailable") end, true)
		for _, name in ipairs({ "new_pipe", "new_timer", "spawn", "read_start", "read_stop", "timer_start", "timer_stop", "is_closing", "close", "kill", "update_time" }) do
			with_world(function(w)
				w.native[name] = nil
				w.start()
				refused(w, "native process capability is unavailable", name)
				h.assert_eq(w.calls, {}, name)
			end)
		end
	end)

	h.it("(process-start) takes the smallest of each bound", function()
		with_world(function(w)
			h.assert_true(w.start({ timeout_ms = 1, max_output_bytes = 1, cwd = "/", env = { "A=", "B=c=d" }, authorized = function() return true end, on_output = function() end, capture_output = true, capture_tail = false }).started)
		end)
	end)
end)

h.describe("owned process: what it asks of the system", function()
	h.it("(process-start) starts a detached child over its own two pipes", function()
		with_world(function(w)
			local operation = w.start({ timeout_ms = 40, cwd = "/tmp", env = { "A=1" } }, "/opt/tool", { "-a", "b c" })
			h.assert_eq(w.calls, { "new_pipe stdout", "new_pipe stderr", "new_timer cleanup", "new_timer timeout", "timer_start timeout", "spawn /opt/tool", "read_start stdout", "read_start stderr" })
			h.assert_eq({ w.asked, w.spawn.args, w.spawn.detached, w.spawn.env, w.spawn.cwd }, { nil, { "-a", "b c" }, true, { "A=1" }, "/tmp" })
			h.assert_eq({ w.spawn.stdio[1], w.spawn.stdio[2] == w.handles.stdout, w.spawn.stdio[3] == w.handles.stderr }, { nil, true, true })
			h.assert_eq({ w.timers.timeout[1], w.timers.timeout[2], w.refreshed }, { 40, 0, 1 })
			h.assert_eq({ operation.started, operation:is_running(), operation:pid(), operation:is_settled(), operation.error }, { true, true, World.PID, false, nil })
		end)
	end)

	h.it("(process-start) has no deadline without a time", function()
		with_world(function(w)
			w.start()
			h.assert_eq({ w.handles.timeout, w.timers.timeout, w.spawn.env, w.spawn.cwd }, {})
		end)
	end)

	h.it("(process-start) finds a bare name in the trusted places only", function()
		with_world(function(w)
			h.assert_true(w.start(nil, "xclip").started)
			h.assert_eq({ w.asked, w.program }, { "xclip", "/usr/bin/xclip" })
		end)
		with_world(function(w)
			w.start(nil, "./near")
			h.assert_eq({ w.asked, w.program }, { nil, "./near" })
		end)
		for _, resolve in ipairs({ function() return nil end, function() error("unreadable") end }) do
			with_world(function(w)
				w.resolve = resolve
				w.start(nil, "xclip")
				w.acknowledge()
				refused(w, Errors.PROCESS_DISPATCH_FAILED)
				h.assert_eq({ w.operation.not_found, w.operation.spawn_error_code, w.program }, { true, "ENOENT", nil })
			end)
		end
	end)
end)

h.describe("owned process: steps the system refuses", function()
	h.it("(process-start) gives back what it had when a handle is refused", function()
		for index, kind in ipairs({ "stdout", "stderr", "cleanup", "timeout" }) do
			local made = { "stdout", "stderr", "cleanup" }
			for _, answer in ipairs({ function() return nil end, function() return "handle" end, function() error("no descriptor left") end }) do
				with_world(function(w)
					w.answers[(index < 3 and "new_pipe " or "new_timer ") .. kind] = answer
					w.start({ timeout_ms = 5 })
					h.assert_eq(#w.receipts, index - 1, kind)
					h.assert_eq(w.operation:is_settled(), index == 1, kind)
					for at = 1, index - 1 do h.assert_true(w.handles[made[at]].closing, made[at]) end
					w.acknowledge()
					refused(w, Errors.PROCESS_HANDLE_ALLOCATION_FAILED, kind)
				end)
			end
		end
	end)

	h.it("(process-start) starts nothing without its deadline", function()
		for _, answer in ipairs({ function() return nil, "EINVAL" end, function() return 0, "EINVAL" end, function() return 1 end, function() error("x") end }) do
			with_world(function(w)
				w.answers["timer_start timeout"] = answer
				w.start({ timeout_ms = 5 })
				w.acknowledge()
				refused(w, Errors.PROCESS_DEADLINE_REFUSED)
				h.assert_nil(w.program)
			end)
		end
		with_world(function(w)
			w.answers["timer_start timeout"] = function() w.timers.timeout[3](); return true end
			w.start({ timeout_ms = 5 })
			w.acknowledge()
			h.assert_eq({ w.operation.error, w.done, w.program }, { Errors.PROCESS_DEADLINE_EXCEEDED, { nothing(Errors.PROCESS_DEADLINE_EXCEEDED) } }, "a deadline that is over before the child")
		end)
	end)
end)

h.describe("owned process: a child the system did not give", function()
	h.it("(process-start) says why the program did not start", function()
		for index, case in ipairs({ { function() return nil, "x", "ENOENT" end, true, "ENOENT" }, { function() return nil, "x", "EACCES" end, false, "EACCES" }, { function() return nil, "x", "E2BIG" end, false, "E2BIG" },
			{ function() return nil, "x", "no such file" end, false }, { function() return nil, "x", "xENOENT" end, false }, { function() return nil, "x", 2 end, false }, { function() return nil end, false }, { function() return false end, false },
			{ function() error("ENOENT") end, false } }) do
			with_world(function(w)
				w.answers.spawn = case[1]
				w.start()
				w.acknowledge()
				refused(w, Errors.PROCESS_DISPATCH_FAILED, "case " .. index)
				h.assert_eq({ w.operation.not_found, w.operation.spawn_error_code }, { case[2], case[3] }, "case " .. index)
			end)
		end
	end)

	h.it("(process-start) owns no child it cannot hold", function()
		with_world(function(w)
			w.answers.spawn = function() return "process", World.PID end
			w.start()
			w.acknowledge()
			h.assert_eq({ w.operation.started, w.operation.error, w.done, w.operation:is_settled() }, { false, "native process handle malformed", {}, false })
			h.assert_eq({ w.calls[6], w.calls[7] }, { "kill sigterm", "kill sigkill" }, "a child it cannot hold is stopped by its group")
			w.absent = true
			w.exit(0, 9)
			w.acknowledge()
			h.assert_eq({ w.operation:is_settled(), w.done[1].error, w.settled }, { true, "native process handle malformed", 1 })
		end)
		for _, pid in ipairs({ 0, -4, 1.5, "8001", false }) do
			with_world(function(w)
				w.answers.spawn = function(default) return default(), pid end
				w.start()
				w.acknowledge()
				h.assert_eq({ w.operation.started, w.operation.error, w.operation:is_settled(), w.operation:is_running(), w.done }, { true, "native process identity malformed", false, false, {} }, tostring(pid))
				h.assert_eq(w.handles.process.closing, false, "a child that still runs is not forgotten")
			end)
		end
	end)

	h.it("(process-start) takes the smallest number a child can have", function()
		World.run(function(w)
			w.answers.spawn = function(default) return default(), 1 end
			w.start()
			h.assert_eq({ w.operation.error, w.operation:pid() }, { nil, 1 })
		end)
	end)

	h.it("(process-start) closes nothing while it still starts", function()
		with_world(function(w)
			w.answers["read_start stdout"] = function(default) w.readers.stdout("EIO"); return default() end
			w.start()
			local at = {}
			for index, call in ipairs(w.calls) do at[call] = index end
			h.assert_true(at["read_start stderr"] < at["close stdout"])
			h.assert_eq({ w.operation.started, w.operation:is_running(), w.operation.result.error }, { true, false, "native output read failed" })
		end)
	end)

	h.it("(process-start) stops the child whose output it cannot read", function()
		for _, kind in ipairs({ "stdout", "stderr" }) do
			for _, answer in ipairs({ function() return nil, "EBADF" end, function() return false end, function() error("x") end }) do
				with_world(function(w)
					w.answers["read_start " .. kind] = answer
					w.start()
					h.assert_eq({ w.operation.started, w.operation.error, w.operation:is_running() }, { true, Errors.PROCESS_OUTPUT_WATCH_REFUSED, false })
					w.absent = true
					w.exit(0, 15)
					w.acknowledge()
					local result = nothing(Errors.PROCESS_OUTPUT_WATCH_REFUSED)
					result.exit_code = 143
					h.assert_eq({ w.done, w.settled }, { { result }, 1 })
				end)
			end
		end
	end)
end)

h.describe("owned process: whose turn it is", function()
	h.it("(process-start) gives an owner one child at a time", function()
		with_world(function(w)
			local first = w.start()
			local calls = #w.calls
			w.start()
			h.assert_eq({ w.operation.error, w.operation.started, w.operation:is_settled(), #w.calls }, { "previous process cleanup pending", false, true, calls })
			h.assert_true(first:is_running(), "the first is left alone")
		end)
	end)

	h.it("(process-start) is free again once the child settled, not before", function()
		with_world(function(w)
			w.start()
			w.absent = true
			w.exit(0, 0); w.output("stdout"); w.output("stderr")
			local waiting = w.module.start("/x", {}, { owner = "case" }, function() end)
			h.assert_eq(waiting.error, "previous process cleanup pending")
			w.acknowledge()
			h.assert_eq(w.done, { { ok = true, exit_code = 0, stdout = "", stderr = "" } })
		end)
		with_world(function(w)
			w.start({ timeout_ms = 0 })
			h.assert_true(w.start().started, "a refused request holds nothing")
		end)
	end)

	h.it("(process-start) asks whether it may at each step, and each no ends it", function()
		local asked, whole = 0, nil
		with_world(function(w) w.start({ timeout_ms = 5, authorized = function() asked = asked + 1; return true end }); whole = asked end)
		h.assert_eq(whole, 4)
		for lost_at = 1, whole do
			for _, answer in ipairs({ function() return false end, function() return 1 end, function() error("closed") end }) do
				with_world(function(w)
					asked = 0
					w.start({ timeout_ms = 5, authorized = function() asked = asked + 1; if asked >= lost_at then return answer() end; return true end })
					h.assert_eq({ w.operation.error, w.operation.started, w.program ~= nil }, { Errors.PROCESS_SOURCE_ADMISSION_REFUSED, lost_at == 4, lost_at == 4 }, "lost at " .. lost_at)
					h.assert_eq(#w.calls > 0, lost_at > 1)
					if lost_at == 4 then w.absent = true; w.exit(0, 15) end
					w.acknowledge()
					h.assert_eq({ w.done, w.operation:is_settled(), w.settled }, { {}, true, 1 }, "a caller that left hears no result")
				end)
			end
		end
	end)

	h.it("(process-start) tells nothing to a caller that left just after the start, even if it is back", function()
		with_world(function(w)
			local asked = 0
			w.start({ authorized = function() asked = asked + 1; return asked ~= 4 end })
			h.assert_eq({ w.operation.started, w.operation.error }, { true, Errors.PROCESS_SOURCE_ADMISSION_REFUSED })
			w.absent = true
			w.exit(0, 15)
			w.acknowledge()
			h.assert_eq({ w.done, w.settled }, { {}, 1 })
		end)
	end)

	h.it("(process-start) lets the child go that a check inside its own start began", function()
		with_world(function(w)
			local inner
			local outer = w.module.start("/x", {}, { owner = "case", authorized = function()
				if not inner then inner = w.start() end
				return true
			end }, function() end)
			h.assert_eq({ outer.error, inner:is_running() }, { "previous process cleanup pending", true })
		end)
	end)
end)
