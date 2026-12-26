--- tests/unit/keyboard/engine/watchers_input/test_watchers_capsword_leftovers.lua

--- ==============================================================================
--- MODULE: What the CapsWord Watcher Leaves Behind
--- DESCRIPTION:
--- The moments between two steps of the CapsWord watcher: a correction of the
--- light replaced by none, one kept past the stop, a CapsWord older than the
--- watcher. Nothing finished is canceled again and nothing kept is heard.
--- ==============================================================================

local helpers = require("tests.helpers")
local CapsWord = require("tests.unit.keyboard.engine.watchers_input.capsword_world")

helpers.describe("CapsWord watcher: between two steps", function()
	helpers.it("a correction replaced by one that cannot be armed is forgotten", function()
		CapsWord.run(function(w)
			w.running()
			w.event("leftMouseDown")
			w.settle(true, "written")
			local first = w.timers[#w.timers]
			w.signal("on")
			w.event("leftMouseDown")
			w.arm = function() return nil, false end
			w.settle(true, "written")
			helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), true)
			helpers.assert_eq(first.cancels, 1)
		end)
	end)

	helpers.it("a correction kept past the stop leaves Caps Lock alone", function()
		CapsWord.run(function(w)
			w.running()
			w.event("leftMouseDown")
			w.settle(true, "written")
			local kept = w.timers[#w.timers]
			kept.refuses = 1
			helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), false)
			kept.callback()
			helpers.assert_eq(CapsWord.unlocks(w), 1, "only the settled clear switched it off")
		end)
	end)

	helpers.it("a CapsWord older than its watcher counts from the start of the clock", function()
		CapsWord.run(function(w)
			w.start()
			w.active = true
			w.set({})
			helpers.assert_eq(w.timers[1].delay, 9.9)
			w.signal("on")
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.start()
			w.active = true
			w.set({})
			helpers.assert_eq(w.timers[#w.timers].delay, 9.9, "the last session's keys are forgotten")
		end, { clock_ms = 100 })
	end)
end)
