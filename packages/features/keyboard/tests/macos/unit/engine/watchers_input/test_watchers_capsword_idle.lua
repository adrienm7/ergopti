--- tests/unit/keyboard/engine/watchers_input/test_watchers_capsword_idle.lua

--- ==============================================================================
--- MODULE: CapsWord Left Alone
--- DESCRIPTION:
--- After the delay the user chose without a keystroke, CapsWord ends. The delay
--- counts from the activation or the last key, follows a change of the setting
--- at once, and a timer macOS refuses is named instead of ending it early.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.unit.keyboard.engine.watchers_input.doubles")
local CapsWord = require("tests.unit.keyboard.engine.watchers_input.capsword_world")

local TIMEOUT_KEY = "caps_word_idle_timeout_seconds"

--- Lets `seconds` pass, then the newest check run.
local function elapse(w, seconds)
	w.clock_ms = w.clock_ms + seconds * 1000
	w.timers[#w.timers].callback()
end





-- ===================================
-- ===================================
-- ======= 1/ The Delay ==============
-- ===================================
-- ===================================

helpers.describe("CapsWord left alone: the delay", function()
	helpers.it("ends it at the delay, says how long, and switches Caps Lock off", function()
		for seconds, said in pairs({ [10] = "10", [2.5] = "2.5" }) do
			CapsWord.run(function(w)
				helpers.assert_eq(w.set({ [TIMEOUT_KEY] = seconds }), true)
				w.running()
				helpers.assert_eq({ #w.timers, w.timers[1].delay }, { 1, seconds })
				elapse(w, seconds)
				w.expect({ "info: CapsWord deactivated: no keystroke for " .. said .. " s." })
				helpers.assert_eq({ w.clears, CapsWord.unlocks(w), w.touch[#w.touch] }, { 1, 1, "stop" })
				helpers.assert_eq(w.timers[1].cancels, 0, "the timer that fired is over")
				w.timers[1].callback()
				helpers.assert_eq(w.clears, 1)
			end)
		end
	end)

	helpers.it("counts from the last key, of the hand or of the driver", function()
		for name, type_key in pairs({
			hand = function(w) w.event("keyDown") end,
			driver = function(w) w.output.report("word") end,
		}) do
			CapsWord.run(function(w)
				w.running()
				w.clock_ms = w.clock_ms + 4000
				type_key(w)
				elapse(w, 6)
				helpers.assert_eq({ w.clears, #w.timers, w.timers[2].delay }, { 0, 2, 4 }, name)
				elapse(w, 4)
				helpers.assert_eq(w.clears, 1, name)
			end)
		end
	end)

	helpers.it("a delay of 0 never ends it", function()
		CapsWord.run(function(w)
			w.set({ [TIMEOUT_KEY] = 0 })
			w.running()
			helpers.assert_eq(#w.timers, 0)
		end)
	end)

	helpers.it("a CapsWord already over is not ended again", function()
		CapsWord.run(function(w)
			w.running()
			w.active = false
			elapse(w, 10)
			helpers.assert_eq({ w.clears, #w.timers }, { 0, 1 })
			w.expect({})
		end)
	end)

	helpers.it("a second activation starts the delay again and replaces the timer", function()
		CapsWord.run(function(w)
			w.running()
			w.clock_ms = w.clock_ms + 9000
			w.signal("on")
			helpers.assert_eq({ w.timers[1].cancels, #w.timers, w.timers[2].delay }, { 1, 2, 10 })
			w.clock_ms = w.clock_ms + 1000
			w.timers[1].callback()
			helpers.assert_eq({ w.clears, #w.timers }, { 0, 2 }, "the replaced timer checks nothing")
			elapse(w, 9)
			helpers.assert_eq(w.clears, 1)
		end)
	end)

	helpers.it("a check that fails is logged", function()
		CapsWord.run(function(w)
			w.running()
			w.active_error = "no variable"
			elapse(w, 10)
			w.expect({ "error: Exception: no variable" })
		end)
	end)
end)





-- ===========================================
-- ===========================================
-- ======= 2/ The Setting Moves ==============
-- ===========================================
-- ===========================================

helpers.describe("CapsWord left alone: the delay changes while it is on", function()
	helpers.it("a new delay counts from the last key", function()
		CapsWord.run(function(w)
			w.running()
			w.clock_ms = w.clock_ms + 4000
			w.set({ [TIMEOUT_KEY] = 30 })
			helpers.assert_eq({ w.timers[1].cancels, w.timers[2].delay }, { 1, 26 })
			w.set({ [TIMEOUT_KEY] = 3 })
			helpers.assert_eq(w.timers[3].delay, 0, "a delay already over is due now")
			elapse(w, 0)
			helpers.assert_eq(w.clears, 1)
		end)
	end)

	helpers.it("a delay set to 0 retires the check, and one set again counts from the activation", function()
		CapsWord.run(function(w)
			w.running()
			w.set({ [TIMEOUT_KEY] = 0 })
			helpers.assert_eq({ w.timers[1].cancels, #w.timers }, { 1, 1 })
			w.clock_ms = w.clock_ms + 1000
			w.set({ [TIMEOUT_KEY] = 5 })
			helpers.assert_eq(w.timers[2].delay, 4)
		end)
	end)

	helpers.it("without a CapsWord, or after the stop, nothing is armed", function()
		CapsWord.run(function(w)
			w.start()
			w.set({ [TIMEOUT_KEY] = 5 })
			helpers.assert_eq(#w.timers, 0)
			w.signal("on")
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.set({ [TIMEOUT_KEY] = 6 })
			w.policy_observers[1]()
			helpers.assert_eq(#w.timers, 1, "the stopped watcher hears no setting")
		end)
	end)

	helpers.it("a check left behind by a failed change finds no delay and ends nothing", function()
		CapsWord.run(function(w)
			w.running()
			w.active_error = "no variable"
			w.set({ [TIMEOUT_KEY] = 0 })
			w.active_error = nil
			helpers.assert_eq(w.timers[1].cancels, 0)
			elapse(w, 10)
			helpers.assert_eq({ w.clears, #w.timers }, { 0, 1 })
			w.expect({})
		end)
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ The Timer Fails ==============
-- =========================================
-- =========================================

helpers.describe("CapsWord left alone: a timer macOS refuses", function()
	helpers.it("one that cannot be armed is named and given back", function()
		for _, failure in ipairs(Doubles.ARMING_FAILURES) do
			CapsWord.run(function(w)
				w.start()
				w.take()
				w.arm = failure.arm
				w.signal("on")
				w.expect({ "error: CapsWord inactivity timer could not be armed: " .. failure.detail .. "." }, failure.name)
				helpers.assert_eq(w.timers[1].cancels, failure.cancels and 1 or 0, failure.name)
				helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), true)
				helpers.assert_eq(w.timers[1].cancels, failure.cancels and 1 or 0, "nothing is left to cancel")
			end)
		end
	end)

	helpers.it("a rejected timer that will not go is kept for the stop", function()
		CapsWord.run(function(w)
			w.start()
			w.take()
			w.arm = function(handle) handle.refuses = 1 return handle, false end
			w.signal("on")
			w.expect({ "error: Rejected CapsWord inactivity timer cancellation failed; retained for retry: false.",
				"error: CapsWord inactivity timer could not be armed: timer unavailable." })
			helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), true)
			helpers.assert_eq(w.timers[1].cancels, 2)
		end)
	end)

	helpers.it("each replaced timer that will not go is kept once, and all block the next end", function()
		CapsWord.run(function(w)
			w.running()
			w.timers[1].refuses = 2
			w.signal("on")
			w.expect({ "error: CapsWord inactivity timer cancellation failed; retained for retry: false." })
			w.timers[2].refuses = 1
			w.signal("on")
			w.take()
			w.event("leftMouseDown")
			w.expect({ "error: CapsWord timer backlog cancellation failed; retained for retry: false.",
				"error: CapsWord clear blocked by prior timer cleanup debt." })
			helpers.assert_eq({ w.timers[1].cancels, w.timers[2].cancels, w.clears }, { 2, 2, 0 },
				"every owed timer is tried, even after one refuses")
			w.event("leftMouseDown")
			helpers.assert_eq({ w.timers[1].cancels, w.timers[2].cancels, w.clears }, { 3, 2, 1 })
		end)
	end)

	helpers.it("a timer handed out twice and refused twice is owed once", function()
		CapsWord.run(function(w)
			w.running()
			local first = w.timers[1]
			w.arm = function() return first, true end
			first.refuses = 2
			w.signal("on")
			w.signal("on")
			helpers.assert_eq(first.cancels, 2)
			w.arm = nil
			w.event("leftMouseDown")
			helpers.assert_eq(first.cancels, 4, "once for the debt, once for the running session")
		end)
	end)
end)
