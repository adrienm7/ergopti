--- tests/unit/keyboard/engine/watchers_input/test_watchers_layout_reads.lua

--- ==============================================================================
--- MODULE: Layout Reads and Their Watchdog
--- DESCRIPTION:
--- Each read of HIToolbox is one child process with one watchdog. Whatever goes
--- wrong (no timer, no process, no answer, no exit), one read runs at a time,
--- the next tick can read again, and the log names the failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.unit.keyboard.engine.watchers_input.doubles")
local Layout = require("tests.unit.keyboard.engine.watchers_input.layout_world")

local NOTIFIED = "debug: Input source notification received — debouncing (250ms)…"
local NOT_STARTED = "warn: Input source notification could not start an asynchronous layout read."
local TIMED_OUT = "warn: Layout poll read timed out — terminated the read and released the guard so the next tick can retry."
local EXIT_PENDING = "warn: Layout poll read timed out — termination requested; its exit releases the guard before the next read."
local BLOCKED = "error: Layout poll blocked by prior watchdog cleanup debt."

--- The line of a one-shot timer whose cancellation is refused.
local function not_canceled(label, detail)
	return "error: " .. label .. " cancellation failed; retained for retry: " .. (detail or "false") .. "."
end





-- ==================================
-- ==================================
-- ======= 1/ Starting a Read =======
-- ==================================
-- ==================================

helpers.describe("layout reads: one at a time, each with its watchdog", function()
	helpers.it("reads HIToolbox in a child process and cancels the watchdog with the answer", function()
		Layout.run(function(w)
			w.start()
			w.tick()
			helpers.assert_eq({ w.reads[1].path, w.reads[1].args },
				{ "/usr/bin/defaults", { "read", "com.apple.HIToolbox", "AppleSelectedInputSources" } })
			helpers.assert_eq({ #w.timers, w.timers[1].delay }, { 1, 5 })
			w.tick()
			w.take()
			w.notify()
			w.expect({ NOTIFIED }, "a notification during a read waits for it")
			helpers.assert_eq({ #w.reads, #w.timers }, { 1, 1 })
			w.answer("ABC")
			helpers.assert_eq(w.timers[1].cancels, 1)
			w.reads[1].callback(0, Layout.selected("ABC"), "")
			helpers.assert_eq(w.timers[1].cancels, 1, "an answer delivered twice settles once")
			w.tick()
			helpers.assert_eq(#w.reads, 2)
		end)
	end)

	helpers.it("a watchdog that cannot be armed starts no read, and the next tick can", function()
		for _, failure in ipairs(Doubles.ARMING_FAILURES) do
			Layout.run(function(w)
				w.running()
				w.arm = failure.arm
				w.notify()
				w.expect({ NOTIFIED, "error: Layout poll watchdog could not be armed: " .. failure.detail .. ".",
					NOT_STARTED }, failure.name)
				helpers.assert_eq(#w.reads, 1, failure.name)
				helpers.assert_eq(w.timers[2].cancels, failure.cancels and 1 or 0)
				w.arm = nil
				w.notify()
				w.expect({ NOTIFIED }, failure.name)
				helpers.assert_eq(#w.reads, 2, failure.name)
			end)
		end
	end)

	helpers.it("a watchdog already fired when it is returned is no watchdog", function()
		Layout.run(function(w)
			w.running()
			w.arm = function(handle) handle.fired = true return handle, true end
			w.notify()
			w.expect({ NOTIFIED, "error: Layout poll watchdog could not be armed: timer unavailable.", NOT_STARTED })
			helpers.assert_eq({ #w.reads, w.timers[2].cancels }, { 1, 1 })
		end)
	end)

	helpers.it("a rejected watchdog that will not go blocks every read until it does", function()
		for _, refusal in ipairs({ { "false", "false" }, { "throw", "the scheduler raised" }, { "answer", "maybe" } }) do
			Layout.run(function(w)
				w.running()
				w.arm = function(handle)
					handle.refuses, handle.refuse_by = 2, refusal[1]
					return handle, false
				end
				w.notify()
				w.expect({ NOTIFIED, not_canceled("Rejected layout watchdog", refusal[2]),
					"error: Layout poll watchdog could not be armed: timer unavailable.", NOT_STARTED })
				w.arm = nil
				w.notify()
				w.expect({ NOTIFIED, not_canceled("Layout watchdog backlog", refusal[2]), BLOCKED, NOT_STARTED })
				helpers.assert_eq(#w.reads, 1)
				w.notify()
				w.expect({ NOTIFIED })
				helpers.assert_eq({ #w.reads, w.timers[2].cancels }, { 2, 3 })
				w.answer("ABC")
				w.notify()
				helpers.assert_eq({ #w.reads, w.timers[2].cancels }, { 3, 3 }, "a settled timer is forgotten")
			end)
		end
	end)
end)

helpers.describe("layout reads: a process that does not start", function()
	--- Each way the child process does not start, and what the log says.
	local READ_FAILURES = {
		{ "error: Layout read construction failed: no fork.", spawn = function() error("no fork", 0) end },
		{ "error: Layout read construction failed: nil.", spawn = function() return nil end },
		{ "error: Layout read construction failed: task.", spawn = function() return "task" end },
		{ "error: Layout read failed to start: refused.", start = function() error("refused", 0) end },
		{ "error: Layout read failed to start: false.", start = function() return false end },
		{ "error: Layout read failed to start: yes.", start = function() return "yes" end },
	}

	helpers.it("a process that does not start is named, and leaves nothing behind", function()
		for index, case in ipairs(READ_FAILURES) do
			Layout.run(function(w)
				w.running()
				w.on_spawn, w.on_read_start = case.spawn, case.start
				w.notify()
				w.expect({ NOTIFIED, case[1], NOT_STARTED }, "case " .. index)
				helpers.assert_eq(w.timers[2].cancels, 1, "its watchdog is canceled")
				w.on_spawn, w.on_read_start = nil, nil
				w.reads[2].callback(0, Layout.selected("French"), "")
				w.expect({ "debug: Ignoring completion of superseded layout read (gen 2, current 3)." },
					"an answer of the failed read is nobody's")
				helpers.assert_eq(#w.debounces, 0)
				w.notify()
				w.expect({ NOTIFIED })
				helpers.assert_eq(#w.reads, 3)
				helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
				helpers.assert_eq(w.reads[2].terminations, 0, "a read that never started is not terminated")
			end)
		end
	end)

	helpers.it("a task without a start is no task", function()
		Layout.run(function(w)
			w.running()
			w.on_spawn = function() return setmetatable({}, { __tostring = function() return "half a task" end }) end
			w.notify()
			w.expect({ NOTIFIED, "error: Layout read construction failed: half a task.", NOT_STARTED })
		end)
	end)

	helpers.it("a watchdog that will not go after a failed start is retried first", function()
		Layout.run(function(w)
			w.running()
			w.on_read_start = function() w.timers[2].refuses = 1 return false end
			w.notify()
			w.expect({ NOTIFIED, "error: Layout read failed to start: false.",
				not_canceled("Unstarted layout watchdog"), NOT_STARTED })
			w.on_read_start = nil
			w.notify()
			helpers.assert_eq({ #w.reads, w.timers[2].cancels }, { 3, 2 })
		end)
	end)
end)

helpers.describe("layout reads: an answer and its watchdog", function()
	helpers.it("an answer delivered inside the start is kept, even when the start then fails", function()
		Layout.run(function(w)
			w.running()
			w.on_read_start = function(read) read.answer(0, Layout.selected("French")) return false end
			w.notify()
			w.expect({ NOTIFIED, "info: Layout notification detected change: 'ABC' → 'French'.",
				"error: Layout read failed to start: false.", NOT_STARTED })
			helpers.assert_eq(w.timers[2].cancels, 1, "its watchdog is canceled once")
			w.debounce()
			helpers.assert_eq(w.changes, { "French" })
		end)
	end)

	helpers.it("a completed read whose watchdog will not go blocks the next until it does", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.timers[2].refuses = 2
			w.answer("ABC")
			w.expect({ not_canceled("Completed layout watchdog") })
			w.tick()
			w.expect({ not_canceled("Layout watchdog backlog"), BLOCKED })
			w.tick()
			w.expect({})
			helpers.assert_eq({ #w.reads, w.timers[2].cancels }, { 3, 3 })
			w.timers[2].callback()
			helpers.assert_eq(w.reads[3].terminations, 0, "the watchdog of a finished read ends no other")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ A Read Times Out =======
-- ===================================
-- ===================================

helpers.describe("layout reads: a read that never answers", function()
	helpers.it("is terminated, and the next tick reads again", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.timers[2].callback()
			w.expect({ TIMED_OUT })
			helpers.assert_eq(w.reads[2].terminations, 1)
			w.reads[2].callback(15, "", "")
			w.expect({ "debug: Ignoring completion of superseded layout read (gen 2, current 3)." })
			w.timers[2].callback()
			w.expect({}, "a watchdog fires once")
			w.tick()
			helpers.assert_eq(#w.reads, 3)
			w.reads[2].callback(15, "", "")
			w.take()
			w.tick()
			helpers.assert_eq({ #w.reads, w.timers[3].cancels }, { 3, 0 }, "the old exit is not the new read's")
		end)
	end)

	helpers.it("a read already over when the watchdog fires is not signaled", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.reads[2].settled = true
			w.timers[2].callback()
			w.expect({ TIMED_OUT })
			helpers.assert_eq(w.reads[2].terminations, 0)
			w.tick()
			helpers.assert_eq(#w.reads, 3)
		end)
	end)

	helpers.it("an accepted termination holds the next read until the exit", function()
		Layout.run(function(w)
			w.running()
			w.on_terminate = function() return true end
			w.tick()
			w.timers[2].callback()
			w.expect({ EXIT_PENDING })
			w.notify()
			w.expect({ NOTIFIED, "error: Layout poll retry; retained layout read termination retry failed: "
				.. "native exit pending.", NOT_STARTED })
			helpers.assert_eq({ #w.reads, w.reads[2].terminations, #w.reads[2].observers }, { 2, 2, 1 },
				"the exit is watched once")
			w.reads[2].settle()
			w.notify()
			w.expect({ NOTIFIED })
			helpers.assert_eq(#w.reads, 3)
			w.reads[2].settle()
			w.notify()
			helpers.assert_eq(#w.reads, 3, "a second exit of the old read frees nothing")
		end)
	end)

	helpers.it("a refused termination is retried on the next tick, for the reason given", function()
		for _, case in ipairs({
			{ "false", function() return false end },
			{ "nil", function() return nil end },
			{ "no such process", function() error("no such process", 0) end },
		}) do
			Layout.run(function(w)
				w.running()
				w.on_terminate = case[2]
				w.tick()
				w.timers[2].callback()
				w.expect({ "error: Timed-out layout read termination failed; retaining the exact handle: " .. case[1] .. "." })
				w.notify()
				w.expect({ NOTIFIED, "error: Layout poll retry; retained layout read termination retry failed: "
					.. case[1] .. ".", NOT_STARTED })
				w.on_terminate = nil
				w.notify()
				w.expect({ NOTIFIED })
				helpers.assert_eq({ #w.reads, w.reads[2].terminations }, { 3, 3 })
			end)
		end
	end)
end)

helpers.describe("layout reads: how a termination settles", function()
	helpers.it("a process that ends while its termination raises is over", function()
		Layout.run(function(w)
			w.running()
			w.on_terminate = function(read) read.settled = true error("already gone", 0) end
			w.tick()
			w.timers[2].callback()
			w.expect({ TIMED_OUT })
			w.tick()
			helpers.assert_eq(#w.reads, 3)
		end)
	end)

	helpers.it("without a settlement port, the exit callback frees the next read", function()
		for _, port in ipairs({
			function() return false end,
			function() error("no observer", 0) end,
		}) do
			Layout.run(function(w)
				w.running()
				w.tick()
				local asked = 0
				w.reads[2].onSettled = function() asked = asked + 1 return port() end
				w.reads[2].isSettled = function() error("no state", 0) end
				w.on_terminate = function() return true end
				w.timers[2].callback()
				w.expect({ EXIT_PENDING })
				w.tick()
				helpers.assert_eq(asked, 2, "an observer that was refused is offered again")
				w.take()
				w.reads[2].callback(15, "", "")
				w.expect({ "debug: Ignoring completion of superseded layout read (gen 2, current 3)." })
				w.tick()
				helpers.assert_eq(#w.reads, 3)
				w.expect({})
			end)
		end
	end)

	helpers.it("an unanswered settlement state is not an end", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.reads[2].isSettled = function() return "soon" end
			w.on_terminate = function() return true end
			w.timers[2].callback()
			w.expect({ EXIT_PENDING })
			w.tick()
			helpers.assert_eq({ #w.reads, w.reads[2].terminations }, { 2, 2 })
		end)
	end)

	helpers.it("a state that raises an accepted value is not an end either", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.reads[2].isSettled = function() error(true, 0) end
			w.on_terminate = function() return true end
			w.timers[2].callback()
			w.expect({ EXIT_PENDING })
		end)
	end)
end)
