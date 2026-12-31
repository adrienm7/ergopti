--- tests/unit/core/process/test_owned_process_life.lua

--- ==============================================================================
--- MODULE: Life and End of an Owned Process
--- DESCRIPTION:
--- What a running child's output is worth, what ends it, and every native
--- resource that must be given back before anyone hears that it is over.
--- ==============================================================================

local h = require("tests.helpers")
local World = require("tests.support.core.process_world")
local Errors = require("diagnostics._generated.adapter_errors")

--- Runs a case over a child already started.
local function with_child(options, body)
	World.run(function(w)
		w.start(options)
		h.assert_true(w.operation.started)
		w.since()
		body(w, w.operation)
	end)
end

--- A result, successful unless a reason says otherwise.
local function result(code, stdout, stderr, reason)
	return { ok = reason == nil, exit_code = code, stdout = stdout or "", stderr = stderr or "", error = reason }
end

--- Asserts that the child ended for a reason, and lets it go.
local function ended(w, reason, stdout, stderr, name)
	h.assert_eq({ w.operation:is_running(), w.operation:is_settled(), w.operation.result }, { false, false, result(-1, stdout, stderr, reason) }, name)
	w.finish(0, 9)
	h.assert_eq({ w.done, w.settled, w.operation:is_settled() }, { { result(137, stdout, stderr, reason) }, 1, true }, name)
end

h.describe("owned process: an ordinary end", function()
	h.it("(process-life) is told once everything it held is closed", function()
		with_child({ timeout_ms = 50 }, function(w, child)
			w.output("stdout", "one "); w.output("stderr", "note"); w.output("stdout", "two")
			w.absent = true
			w.exit(0, 0)
			h.assert_eq({ w.since(), child:is_running(), child:pid(), child.result }, { { "close process", "kill 0" }, false })
			w.output("stdout")
			h.assert_eq({ w.since(), child.result }, { { "read_stop stdout", "close stdout" } })
			w.output("stderr")
			h.assert_eq(w.since(), { "read_stop stderr", "close stderr", "timer_stop timeout", "close timeout", "close cleanup" })
			while #w.receipts > 1 do table.remove(w.receipts, 1)() end
			h.assert_eq({ child:is_settled(), w.done, w.settled }, { false, {}, 0 })
			w.acknowledge()
			h.assert_eq({ child:is_settled(), w.done, w.settled, child.cleanup_error, w.logs }, { true, { result(0, "one two", "note") }, 1, nil, {} })
		end)
	end)

	h.it("(process-life) may close its streams before it exits", function()
		with_child(nil, function(w, child)
			w.output("stdout"); w.output("stderr")
			w.acknowledge()
			h.assert_eq({ child:is_running(), child.result }, { true })
			w.absent = true
			w.exit(3, 0)
			w.acknowledge()
			h.assert_eq(w.done, { result(3, "", "", Errors.PROCESS_EXITED_UNSUCCESSFULLY) })
		end)
	end)

	h.it("(process-life) is a failure when a signal ended it", function()
		with_child(nil, function(w) w.finish(0, 9); h.assert_eq(w.done, { result(137, "", "", Errors.PROCESS_EXITED_UNSUCCESSFULLY) }) end)
	end)

	h.it("(process-life) may come before the start is over", function()
		World.run(function(w)
			w.answers["read_start stderr"] = function(default) w.absent = true; w.exit(0, 0); w.output("stdout"); w.output("stderr"); return default() end
			w.start()
			h.assert_eq({ w.operation:is_running(), w.done }, { false, {} })
			w.acknowledge()
			h.assert_eq({ w.operation.started, w.done, w.settled }, { true, { result(0) }, 1 })
		end)
	end)

	h.it("(process-life) may leave children behind before the start is over", function()
		World.run(function(w)
			w.answers["read_start stderr"] = function(default) w.exit(0, 0); return default() end
			w.start()
			h.assert_eq({ w.operation:is_running(), w.operation.result }, { false, result(0, "", "", Errors.PROCESS_GROUP_OUTLIVED_LEADER) })
		end)
	end)

	h.it("(process-life) ends the children it leaves behind", function()
		with_child(nil, function(w, child)
			w.exit(0, 0)
			h.assert_eq(w.since(), { "close process", "kill 0", "kill 0", "kill sigterm", "kill sigkill", "timer_start cleanup", "read_stop stdout", "close stdout", "read_stop stderr", "close stderr" })
			w.acknowledge()
			h.assert_eq({ child:is_settled(), w.done, w.timers.cleanup[1], w.timers.cleanup[2] }, { false, {}, 25, 25 })
			w.absent = true
			w.timers.cleanup[3]()
			h.assert_eq(w.since(), { "kill 0", "timer_stop cleanup", "close cleanup" })
			w.acknowledge()
			h.assert_eq(w.done, { result(0, "", "", Errors.PROCESS_GROUP_OUTLIVED_LEADER) })
		end)
	end)
end)

h.describe("owned process: its output", function()
	h.it("(process-life) is kept to its bound, each stream by itself", function()
		with_child({ max_output_bytes = 4 }, function(w)
			w.output("stdout", "ab"); w.output("stderr", "wxyz"); w.output("stdout", "cd")
			h.assert_true(w.operation:is_running())
			w.output("stdout", "e")
			ended(w, Errors.PROCESS_OUTPUT_EXCEEDS_BOUND, "abcd", "wxyz")
		end)
		with_child(nil, function(w)
			w.output("stdout", ("x"):rep(65536))
			h.assert_true(w.operation:is_running(), "the ordinary bound")
			w.output("stdout", "x")
			h.assert_eq(w.operation:is_running(), false)
		end)
	end)

	h.it("(process-life) keeps only its end when that is what was asked", function()
		with_child({ max_output_bytes = 4, capture_tail = true }, function(w)
			w.output("stdout", "abc"); w.output("stdout", "def"); w.output("stderr", "123456")
			h.assert_true(w.operation:is_running())
			w.finish()
			h.assert_eq(w.done, { result(0, "cdef", "3456") })
		end)
	end)

	h.it("(process-life) is counted, not kept, when it is private", function()
		local heard = {}
		with_child({ max_output_bytes = 4, capture_output = false, on_output = function(chunk, kind) heard[#heard + 1] = kind .. " " .. chunk end }, function(w)
			w.output("stdout", "abc"); w.output("stderr", "wxyz"); w.output("stdout", "d")
			h.assert_eq({ heard, w.operation:is_running() }, { { "stdout abc", "stderr wxyz", "stdout d" }, true })
			w.output("stdout", "e")
			h.assert_eq(#heard, 3, "what exceeds is not told")
			ended(w, Errors.PROCESS_OUTPUT_EXCEEDS_BOUND)
		end)
	end)

	h.it("(process-life) ends the child when it cannot be read or used", function()
		for reason, act in pairs({
			["native output read failed"] = function(w) w.readers.stdout("EIO", nil) end,
			["native output receipt malformed"] = function(w) w.output("stderr", 7) end,
			["process output callback failed"] = function(w) w.output("stdout", "raise") end,
		}) do
			with_child({ on_output = function() error("reader gone") end }, function(w)
				act(w)
				ended(w, reason, reason:find("callback") and "raise" or "", "", reason)
			end)
		end
	end)

	h.it("(process-life) is nothing once the child is over", function()
		local heard = 0
		with_child({ on_output = function() heard = heard + 1 end }, function(w)
			local late = w.readers.stdout
			w.operation:cancel()
			late(nil, "late"); late("EIO"); late(nil, nil)
			h.assert_eq({ heard, w.operation.result }, { 0, result(-1, "", "", "cancelled") })
		end)
	end)
end)

h.describe("owned process: a caller that left", function()
	h.it("(process-life) is refused by a caller that left, who hears nothing more", function()
		local allowed, heard = true, 0
		with_child({ authorized = function() return allowed end, on_output = function() heard = heard + 1 end }, function(w)
			w.output("stdout", "a")
			allowed = false
			h.assert_eq({ w.operation:is_running(), w.operation:pid() }, { false, World.PID })
			w.output("stdout", "b")
			h.assert_eq({ w.operation.result, heard, w.operation:pid() }, { result(-1, "a", "", Errors.PROCESS_SOURCE_ADMISSION_REFUSED), 1 })
			allowed = true
			w.finish(0, 9)
			h.assert_eq({ w.done, w.settled }, { {}, 1 })
		end)
		with_child({ authorized = function() return allowed end }, function(w)
			w.absent = true
			w.exit(0, 0); w.output("stdout"); w.output("stderr")
			allowed = false
			w.acknowledge()
			h.assert_eq({ w.done, w.settled }, { {}, 1 }, "a caller that left as the child closed")
		end)
	end)
end)

h.describe("owned process: what ends it", function()
	h.it("(process-life) is stopped, then forced, once, and watched until it is gone", function()
		with_child({ timeout_ms = 50 }, function(w, child)
			h.assert_eq(child:cancel(), false)
			h.assert_eq(w.since(), { "kill 0", "kill sigterm", "kill sigkill", "timer_start cleanup", "timer_stop timeout", "close timeout", "read_stop stdout", "close stdout", "read_stop stderr", "close stderr" })
			w.acknowledge()
			w.timers.cleanup[3]()
			h.assert_eq({ w.since(), child:cancel(), w.since() }, { { "kill 0" }, false, { "kill 0" } })
			w.absent = true
			w.timers.cleanup[3]()
			h.assert_eq({ w.since(), child:is_settled() }, { { "kill 0" }, false }, "a group that is gone still owes its leader's exit")
			w.exit(0, 9)
			h.assert_eq(w.since(), { "close process", "timer_stop cleanup", "close cleanup" })
			w.acknowledge()
			h.assert_eq({ child:cancel(), child:is_settled(), w.done, w.settled, child.result, w.since(), child.cleanup_error }, { true, true, {}, 1, result(137, "", "", "cancelled"), {} })
		end)
	end)

	h.it("(process-life) is its deadline", function()
		with_child({ timeout_ms = 50 }, function(w)
			w.output("stdout", "half")
			w.timers.timeout[3]()
			ended(w, Errors.PROCESS_DEADLINE_EXCEEDED, "half")
		end)
	end)

	h.it("(process-life) keeps its first reason", function()
		with_child({ timeout_ms = 50 }, function(w)
			w.timers.timeout[3]()
			w.operation:cancel()
			h.assert_eq(w.operation.result.error, Errors.PROCESS_DEADLINE_EXCEEDED)
			w.finish(0, 9)
			h.assert_eq({ w.done, w.settled }, { {}, 1 }, "a canceled caller hears nothing")
		end)
	end)

	h.it("(process-life) says what it could not do, and tries again", function()
		local refusals = { function() return nil, "x", "EPERM" end, function() return false end, function() error("x") end }
		for _, refuse in ipairs(refusals) do
			with_child(nil, function(w, child)
				w.answers.kill = refuse
				child:cancel()
				h.assert_eq({ child.cleanup_error, child:is_settled() }, { "native process group termination refused", false })
				w.since()
				w.timers.cleanup[3]()
				h.assert_eq(w.since(), { "kill 0", "kill sigterm" }, "termination is asked again until it is accepted")
				w.answers.kill = nil
				w.timers.cleanup[3]()
				w.timers.cleanup[3]()
				h.assert_eq(w.since(), { "kill 0", "kill sigterm", "kill sigkill", "kill 0" })
				w.answers["kill 0"] = refuse
				w.timers.cleanup[3]()
				h.assert_eq(child.cleanup_error, "native process group probe refused")
			end)
		end
		with_child(nil, function(w, child)
			w.answers["kill sigkill"] = refusals[1]
			child:cancel()
			w.since()
			w.timers.cleanup[3]()
			h.assert_eq(w.since(), { "kill 0", "kill sigterm", "kill sigkill" }, "a child that was only asked is not stopped yet")
		end)
		for _, refuse in ipairs({ function() return nil, "EINVAL" end, function() error("x") end }) do
			with_child(nil, function(w, child)
				w.answers["timer_start cleanup"] = refuse
				child:cancel()
				h.assert_eq(child.cleanup_error, "native cleanup monitor refused")
				w.answers["timer_start cleanup"] = nil
				w.since()
				child:cancel()
				h.assert_eq(w.since(), { "kill 0", "timer_start cleanup" })
			end)
		end
	end)
end)

h.describe("owned process: closing what it held", function()
	h.it("(process-life) stays owed until each handle stopped and closed", function()
		local attempts = {
			{ "timer_stop timeout", function() return nil, "x" end, "native handle stop refused" }, { "read_stop stdout", function() error("x") end, "native handle stop refused" }, { "read_stop stderr", function() return false end, "native handle stop refused" },
			{ "timer_stop cleanup", function() return 1 end, "native handle stop refused" }, { "close stdout", function() return false end, "native handle close refused" }, { "close process", function() error("x") end, "native handle close refused" },
			{ "close timeout", function() return nil, "x" end, "native handle close refused" }, { "close cleanup", function() return nil end, "native handle close refused" }, { "close stderr", function() return 1 end, "native handle close refused" },
		}
		for _, attempt in ipairs(attempts) do
			with_child({ timeout_ms = 50 }, function(w, child)
				w.answers[attempt[1]] = attempt[2]
				child:cancel()
				w.finish(0, 9)
				h.assert_eq({ child:is_settled(), child.cleanup_error, w.settled }, { false, attempt[3], 0 }, attempt[1])
				w.answers[attempt[1]] = nil
				w.since()
				child:cancel()
				w.acknowledge()
				h.assert_eq({ w.since()[1], child:is_settled(), w.settled }, { attempt[1], true, 1 }, attempt[1])
			end)
		end
	end)

	h.it("(process-life) closes no handle that someone else closes, or that cannot say", function()
		for _, answer in ipairs({ function() return true end, function() return nil end, function() return 0 end, function() error("x") end }) do
			with_child(nil, function(w, child)
				w.closing_answers.stdout = answer
				w.output("stdout")
				h.assert_eq({ w.since(), child.cleanup_error }, { { "read_stop stdout" }, "native handle close ownership refused" })
				w.closing_answers.stdout = nil
				w.finish()
				h.assert_eq(w.done, { result(0) }, "and closes it when it can")
			end)
		end
	end)

	h.it("(process-life) believes no close that was answered with a refusal, whatever the handle says", function()
		for _, answer in ipairs({ function() return nil, "x" end, function() return 0, "x" end, function() return false end, function() return 1 end, function() error("x") end }) do
			with_child(nil, function(w, child)
				w.answers["close stdout"] = function(default) default(); return answer() end
				w.output("stdout")
				h.assert_eq(child.cleanup_error, "native handle close refused")
				w.finish()
				w.answers["close stdout"] = nil
				child:cancel()
				w.acknowledge()
				h.assert_eq({ child:is_settled(), child.cleanup_error, w.done }, { false, "native handle close ownership refused", {} })
			end)
		end
		with_child(nil, function(w, child)
			w.answers["close stdout"] = function(default) default(); w.closing_answers.stdout = function() error("x") end; return nil end
			w.output("stdout")
			h.assert_eq(child.cleanup_error, "native handle close refused")
		end)
	end)

	h.it("(process-life) takes an answered close as libuv's own", function()
		for _, answer in ipairs({ 0, true }) do
			with_child(nil, function(w)
				w.answers.close = function(default) default(); return answer end
				w.finish()
				h.assert_eq({ w.done, w.operation.cleanup_error }, { { result(0) } })
			end)
		end
	end)
end)

h.describe("owned process: who is told", function()
	h.it("(process-life) tells its completion, then each listener, whatever one of them does", function()
		World.run(function(w)
			local order = {}
			local operation
			operation = w.module.start("/x", {}, { owner = "case" }, function()
				order[#order + 1] = "done"
				h.assert_true(operation:is_settled())
				h.assert_true(operation:on_settled(function() order[#order + 1] = "late" end))
				error("reader gone")
			end)
			h.assert_eq({ operation:on_settled(nil), operation:on_settled("x") }, { false, false })
			h.assert_true(operation:on_settled(function() order[#order + 1] = "first"; error("listener gone") end))
			h.assert_true(operation:on_settled(function() order[#order + 1] = "second" end))
			w.finish()
			h.assert_eq(order, { "done", "late", "first", "second" })
			h.assert_eq(w.logs, { "Owned process completion callback failed.", "Owned process settlement callback failed." })
			h.assert_eq({ operation:on_settled(function() error("x") end), w.logs[3], operation:on_settled(7) }, { true, "Owned process settlement callback failed.", false })
		end)
	end)

	h.it("(process-life) lets a completion start the next child", function()
		World.run(function(w)
			local again
			w.module.start("/x", {}, { owner = "case" }, function() again = w.module.start("/x", {}, { owner = "case" }, function() end) end)
			w.finish()
			h.assert_eq({ again.started, again:is_running() }, { true, true })
		end)
	end)

	h.it("(process-life) is not running while a check cancels it", function()
		local on_check
		with_child({ authorized = function() if on_check then on_check() end; return true end }, function(w, child)
			on_check = function() on_check = nil; child:cancel() end
			h.assert_eq({ child:is_running(), w.operation.result.error }, { false, "cancelled" })
		end)
	end)
end)
