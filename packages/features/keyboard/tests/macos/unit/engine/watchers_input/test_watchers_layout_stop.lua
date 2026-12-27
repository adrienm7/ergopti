--- tests/unit/keyboard/engine/watchers_input/test_watchers_layout_stop.lua

--- ==============================================================================
--- MODULE: Layout Watcher Stop
--- DESCRIPTION:
--- Stopping gives back every native capability at once. One that refuses is
--- named and kept for the next stop, nothing it still delivers is heard, and no
--- new watcher starts beside it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Layout = require("tests.unit.keyboard.engine.watchers_input.layout_world")

local STOPPING = "trace: Stopping input source watcher…"
local STOPPED = "done: Input source watcher stopped."

--- A running watcher with a debounce waiting and a read in flight.
local function busy(w)
	w.running()
	w.tick()
	w.answer("French")
	w.tick()
	w.take()
	return w
end

-- One refusal at a time: what refuses, the line that names it, and how often
-- the exact capability was asked once the second stop settles it.
local REFUSALS = {
	{ "Input-source broker cleanup failed; retained for retry.",
		function(w) w.on_unsubscribe = function() w.on_unsubscribe = nil return false end end,
		function(w) return #w.unsubscribed end },
	{ "Input-source debounce timer stop failed; retained for retry: false.",
		function(w) w.debounces[1].refuses = 1 end, function(w) return w.debounces[1].stops end },
	{ "Layout poll timer stop failed; retained for retry: stop returned false.",
		function(w) w.polls[1].refuses = 1 end, function(w) return w.polls[1].stops end },
	{ "Layout poll watchdog cancellation failed; retained for retry: false.",
		function(w) w.timers[3].refuses = 1 end, function(w) return w.timers[3].cancels end },
	{ "In-flight layout read termination failed; retained for retry: false.",
		function(w) w.on_terminate = function(read) w.on_terminate = nil return read == nil end end,
		function(w) return w.reads[3].terminations end },
}

helpers.describe("layout watcher: a stop during work", function()
	helpers.it("stops the timers, the wait, the read and its watchdog", function()
		Layout.run(function(w)
			busy(w)
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			w.expect({ STOPPING, STOPPED })
			helpers.assert_eq({ w.polls[1].stops, w.debounces[1].stops, w.reads[3].terminations, w.timers[3].cancels,
				#w.unsubscribed }, { 1, 1, 1, 1, 1 })
			w.reads[3].callback(0, Layout.selected("German"), "")
			w.expect({ "debug: Ignoring completion of superseded layout read (gen 3, current 4)." })
			w.debounces[1].callback()
			w.notify()
			helpers.assert_eq({ #w.changes, #w.debounces, #w.reads }, { 0, 1, 3 }, "nothing is heard after a stop")
			helpers.assert_eq(w.start(), true)
			w.tick()
			helpers.assert_eq(#w.reads, 4)
		end)
	end)
end)

helpers.describe("layout watcher: what a stop could not end", function()
	helpers.it("each refusal is named, kept alone, and settled by the next stop", function()
		for _, case in ipairs(REFUSALS) do
			Layout.run(function(w)
				busy(w)
				case[2](w)
				helpers.assert_eq(w.watchers.stop_input_source_watcher(), false, case[1])
				w.expect({ STOPPING, "error: " .. case[1] })
				helpers.assert_eq(case[3](w), 1)
				helpers.assert_eq({ w.polls[1].stops, w.debounces[1].stops, w.reads[3].terminations,
					w.timers[3].cancels, #w.unsubscribed }, { 1, 1, 1, 1, 1 }, "every sibling is asked too")
				helpers.assert_eq(w.watchers.stop_input_source_watcher(), true, case[1])
				w.expect({ STOPPING, STOPPED })
				helpers.assert_eq(w.polls[1].stops + w.debounces[1].stops + w.reads[3].terminations
					+ w.timers[3].cancels + #w.unsubscribed, 6, "only the refused one is asked again")
				helpers.assert_eq(w.start(), true, case[1])
			end)
		end
	end)

	helpers.it("a capability that will not go bars a new start", function()
		for index = 2, 4 do
			Layout.run(function(w)
				busy(w)
				REFUSALS[index][2](w)
				w.watchers.stop_input_source_watcher()
				w.take()
				helpers.assert_eq(w.start(), false, REFUSALS[index][1])
				w.expect({ "trace: Registering input source watcher…",
					"warn: start_input_source_watcher() refused while prior cleanup is unsettled." })
				helpers.assert_eq({ #w.polls, #w.unsubscribed }, { 1, 1 })
			end)
		end
	end)

	helpers.it("a start settles by itself the read or the subscription that stayed", function()
		for _, index in ipairs({ 1, 5 }) do
			Layout.run(function(w)
				busy(w)
				REFUSALS[index][2](w)
				w.watchers.stop_input_source_watcher()
				helpers.assert_eq(w.start(), true, REFUSALS[index][1])
				helpers.assert_eq(REFUSALS[index][3](w), 2)
			end)
		end
	end)
end)

helpers.describe("layout watcher: a read or a watchdog that stays", function()
	helpers.it("a start names the read that still will not end", function()
		Layout.run(function(w)
			busy(w)
			w.on_terminate = function() return true end
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), false)
			w.expect({ STOPPING,
				"error: In-flight layout read termination failed; retained for retry: native exit pending." })
			helpers.assert_eq(w.start(), false)
			w.expect({ "trace: Registering input source watcher…",
				"error: Input-source watcher restart recovery; retained layout read termination retry failed: "
				.. "native exit pending.",
				"warn: start_input_source_watcher() refused while prior cleanup is unsettled." })
			w.reads[3].settle()
			helpers.assert_eq(w.start(), true)
		end)
	end)

	helpers.it("what a refused capability still delivers is not heard", function()
		Layout.run(function(w)
			busy(w)
			w.debounces[1].refuses, w.timers[3].refuses, w.polls[1].refuses = 1, 1, 1
			w.on_terminate = function() return false end
			w.watchers.stop_input_source_watcher()
			w.take()
			w.timers[3].callback()
			w.debounces[1].callback()
			w.polls[1].callback()
			w.expect({})
			helpers.assert_eq({ #w.changes, w.reads[3].terminations, #w.reads }, { 0, 1, 3 })
		end)
	end)

	helpers.it("a watchdog that outlived its read is retried by each stop", function()
		Layout.run(function(w)
			w.running()
			w.tick()
			w.timers[2].refuses = 2
			w.answer("ABC")
			w.take()
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), false)
			w.expect({ STOPPING,
				"error: Layout watchdog backlog cancellation failed; retained for retry: false." })
			helpers.assert_eq(w.start(), false)
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq(w.timers[2].cancels, 3)
		end)
	end)

	helpers.it("a watcher stopped while it starts reads nothing", function()
		Layout.run(function(w)
			w.on_subscribe = function(callback) callback() return true end
			w.on_poll_new = function(poll)
				function poll:start()
					w.watchers.stop_input_source_watcher()
					self.live = true
					return self
				end
				return poll
			end
			w.start()
			helpers.assert_eq(#w.reads, 0)
			local lines = w.take()
			helpers.assert_eq(lines[#lines - 1],
				"warn: Deferred input source notification could not start a layout read.")
		end)
	end)
end)
