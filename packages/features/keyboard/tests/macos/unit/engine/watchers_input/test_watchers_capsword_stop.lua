--- tests/unit/keyboard/engine/watchers_input/test_watchers_capsword_stop.lua

--- ==============================================================================
--- MODULE: CapsWord Watcher Stop and Pause
--- DESCRIPTION:
--- The stop gives back the tap, the touch hook, the signals and every timer; one
--- that refuses is named and retried by the next stop, and nothing of the old
--- watcher is heard. A pause ends a running CapsWord, with or without a watcher.
--- ==============================================================================

local helpers = require("tests.helpers")
local CapsWord = require("tests.unit.keyboard.engine.watchers_input.capsword_world")

local STOPPED = "debug: Trackpad CapsWord resources stopped with the Ergopti lease."
local LIGHT_DELAY = 0.15





-- ===========================
-- ===========================
-- ======= 1/ The Stop =======
-- ===========================
-- ===========================

--- A watcher with a CapsWord on, and the light of the previous one to correct.
--- Timer 2 corrects the light, timer 3 measures the inactivity.
local function busy(w)
	w.running()
	w.event("leftMouseDown")
	w.settle(true, "written")
	w.signal("on")
	helpers.assert_eq({ w.timers[2].delay, w.timers[3].delay }, { LIGHT_DELAY, 10 })
	w.take()
	return w
end

--- What the stop asked of each capability.
local function asked(w)
	return { w.taps[1].stops, w.timers[2].cancels, w.timers[3].cancels, #w.hooks - 1, #w.listener_calls - 1 }
end

-- What refuses, and the line that names it.
local REFUSALS = {
	{ "Trackpad CapsWord eventtap stop failed; retained for retry: false.",
		function(w) w.taps[1].refuses = 1 end },
	{ "CapsWord LED timer cancellation failed; retained for retry: false.",
		function(w) w.timers[2].refuses = 1 end },
	{ "CapsWord inactivity timer cancellation failed; retained for retry: false.",
		function(w) w.timers[3].refuses = 1 end },
	{ "Bare-touch CapsWord hook removal failed; retained for retry: stuck.",
		function(w) w.on_hook = function() w.on_hook = nil error("stuck", 0) end end },
	{ "CapsWord control listener removal failed: held.",
		function(w) w.on_listener = function() w.on_listener = nil error("held", 0) end end },
}

helpers.describe("CapsWord watcher: the stop", function()
	helpers.it("gives everything back once, and hears nothing more", function()
		CapsWord.run(function(w)
			busy(w)
			local touches = #w.touch
			helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), true)
			w.expect({ STOPPED })
			helpers.assert_eq(asked(w), { 1, 1, 1, 1, 1 })
			helpers.assert_eq({ #w.touch, w.touch[#w.touch] }, { touches + 1, "stop" })
			helpers.assert_eq({ w.hooks[2], w.listener_calls[2] }, { "none", { "karabiner.capsword", false } })

			local clears, unlocks = w.clears, CapsWord.unlocks(w)
			w.event("leftMouseDown")
			w.timers[2].callback()
			w.timers[3].callback()
			helpers.assert_eq({ w.clears, CapsWord.unlocks(w) }, { clears, unlocks })
			helpers.assert_eq(w.watchers.note_capsword_activated(), false)
			helpers.assert_eq(w.watchers.deactivate_capsword_by_action(), false)

			helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
			helpers.assert_eq(asked(w), { 1, 1, 1, 1, 1 }, "a second stop has nothing to give back")
			helpers.assert_eq(w.start(), w.taps[2], "and the watcher starts again")
			w.signal("on")
			w.event("leftMouseDown", nil, 1)
			w.policy_observers[1]()
			w.output_observers[1]("word ")
			w.signal("off", 1)
			helpers.assert_eq({ w.active, w.clears }, { true, clears }, "the old watcher ends nothing of the new one")
		end)
	end)

	helpers.it("names each refusal, and the next stop retries that one alone", function()
		for index, case in ipairs(REFUSALS) do
			CapsWord.run(function(w)
				busy(w)
				case[2](w)
				helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), false, case[1])
				w.expect({ "error: " .. case[1] })
				helpers.assert_eq(asked(w), { 1, 1, 1, 1, 1 }, "every sibling is given back too")
				local clears, unlocks = w.clears, CapsWord.unlocks(w)
				w.event("leftMouseDown")
				w.timers[2].callback()
				helpers.assert_eq({ w.clears, CapsWord.unlocks(w) }, { clears, unlocks }, "a kept one is not heard")

				helpers.assert_eq(w.watchers.stop_gesture_watcher(index == 1 and w.taps[1] or nil), true, case[1])
				w.expect({ STOPPED })
				local expected = { 1, 1, 1, 1, 1 }
				-- The correction that fired meanwhile is over: nothing is left to cancel.
				if index ~= 2 then expected[index] = 2 end
				helpers.assert_eq(asked(w), expected, case[1])
			end)
		end
	end)
end)

helpers.describe("CapsWord watcher: what a stop retries", function()
	helpers.it("a timer that will not go is retried until it does", function()
		for index = 2, 3 do
			CapsWord.run(function(w)
				busy(w)
				w.timers[index].refuses = 2
				helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), false)
				helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), false)
				helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
				helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
				helpers.assert_eq(w.timers[index].cancels, 3)
			end)
		end
	end)

	helpers.it("a check it could not cancel ends nothing of the next watcher", function()
		CapsWord.run(function(w)
			busy(w)
			w.timers[3].refuses = 1
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.active = true
			w.clock_ms = w.clock_ms + 60000
			local clears = w.clears
			w.timers[3].callback()
			helpers.assert_eq(w.clears, clears)
		end)
	end)

	helpers.it("retries the timers replaced earlier, each until it goes", function()
		CapsWord.run(function(w)
			w.running()
			w.timers[1].refuses = 3
			w.signal("on")
			w.timers[2].refuses = 1
			w.signal("on")
			w.take()
			helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), false)
			w.expect({ "error: CapsWord timer backlog cancellation failed; retained for retry: false." })
			helpers.assert_eq({ w.timers[1].cancels, w.timers[2].cancels }, { 2, 2 })
			helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), false)
			helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
			helpers.assert_eq({ w.timers[1].cancels, w.timers[2].cancels }, { 4, 2 })
		end)
	end)

	helpers.it("an engine that lost its touch hook is forgotten", function()
		CapsWord.run(function(w)
			w.running()
			local hook = w.gestures.set_any_touch_hook
			w.gestures.set_any_touch_hook = nil
			helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), true)
			w.gestures.set_any_touch_hook = hook
			helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
			helpers.assert_eq(#w.hooks, 1)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ The Pause =======
-- ============================
-- ============================

helpers.describe("CapsWord watcher: the pause", function()
	local ENDED = "info: CapsWord ended: script paused."

	helpers.it("without a CapsWord leaves Caps Lock as the user set it", function()
		CapsWord.run(function(w)
			w.running()
			w.active = false
			helpers.assert_eq(w.watchers.end_capsword_for_pause(), true)
			helpers.assert_eq({ w.clears, #w.capslock, w.timers[1].cancels }, { 0, 0, 0 })
			w.expect({})
		end)
	end)

	helpers.it("ends the CapsWord of a running watcher, and its delay", function()
		CapsWord.run(function(w)
			w.running()
			helpers.assert_eq(w.watchers.end_capsword_for_pause(), true)
			w.expect({ "info: CapsWord deactivated: script paused.", ENDED })
			helpers.assert_eq({ w.clears, CapsWord.unlocks(w), w.timers[1].cancels }, { 1, 2, 1 })
			helpers.assert_eq(w.touch[#w.touch], "stop")
		end)
	end)

	helpers.it("a clear the writer refuses still stops the delay and the touches", function()
		CapsWord.run(function(w)
			w.running()
			w.on_supersede = function() return false end
			helpers.assert_eq(w.watchers.end_capsword_for_pause(), true)
			w.expect({ ENDED })
			helpers.assert_eq({ w.timers[1].cancels, w.touch, CapsWord.unlocks(w) }, { 1, { "begin", "stop" }, 1 })
		end)
	end)

	helpers.it("without a watcher clears the variable itself, and says when it cannot", function()
		local refused = "error: CapsWord could not be cleared in Karabiner at pause."
		for _, case in ipairs({
			{ answer = function() return true end, lines = { ENDED } },
			{ answer = function() return false end, lines = { refused, ENDED } },
			{ answer = function() error("no writer", 0) end, lines = { "error: Exception: no writer", refused, ENDED } },
			{ answer = function() error(true, 0) end, lines = { "error: Exception: true", refused, ENDED } },
		}) do
			CapsWord.run(function(w)
				w.active, w.on_supersede = true, case.answer
				helpers.assert_eq(w.watchers.end_capsword_for_pause(), true)
				w.expect(case.lines)
				helpers.assert_eq({ w.clears, CapsWord.unlocks(w) }, { 1, 1 })
			end)
		end
	end)

	helpers.it("a Caps Lock that stays on is an error, never a reason not to pause", function()
		local stays = "error: CapsLock could not be switched off as CapsWord ended at pause."
		CapsWord.run(function(w)
			w.active, w.capslock_answer = true, false
			w.on_supersede = function() return true end
			helpers.assert_eq(w.watchers.end_capsword_for_pause(), true)
			w.expect({ stays })
			for _, raised in ipairs({ "no driver", true }) do
				w.capslock_error = raised
				helpers.assert_eq(w.watchers.end_capsword_for_pause(), true)
				w.expect({ "error: Exception: " .. tostring(raised), stays })
			end
		end)
	end)
end)
