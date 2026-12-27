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

helpers.describe("CapsWord watcher: an activation out of the ordinary", function()
	local TIMEOUT_KEY = "caps_word_idle_timeout_seconds"

	helpers.it("without a delay arms nothing and logs nothing", function()
		CapsWord.run(function(w)
			w.set({ [TIMEOUT_KEY] = 0 })
			w.start()
			w.take()
			w.signal("on")
			helpers.assert_eq(w.watchers.note_capsword_activated(), true)
			w.expect({})
			helpers.assert_eq(#w.timers, 0)
		end)
	end)

	helpers.it("without a delay retires the check a failed change left behind", function()
		CapsWord.run(function(w)
			w.running()
			w.active_error = "no variable"
			w.set({ [TIMEOUT_KEY] = 0 })
			w.active_error = nil
			helpers.assert_eq(w.timers[1].cancels, 0)
			w.signal("on")
			helpers.assert_eq(w.timers[1].cancels, 1)
		end)
	end)

	helpers.it("while the signals of a stopped watcher stay reads no trackpad", function()
		CapsWord.run(function(w)
			w.start()
			w.on_listener = function() error("held", 0) end
			helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), false)
			w.take()
			helpers.assert_eq(w.watchers.note_capsword_activated(), true)
			w.expect({})
			helpers.assert_eq(w.touch, { "stop" })
		end)
	end)
end)

helpers.describe("CapsWord watcher: between two watchers", function()
	helpers.it("a watcher started over another silences the first", function()
		CapsWord.run(function(w)
			w.start()
			w.start()
			w.active, w.cause = true, "delimiter typed"
			w.event("leftMouseDown", nil, 1)
			w.event("keyDown", nil, 1)
			helpers.assert_eq({ w.clears, #w.judged }, { 0, 0 })
			w.event("keyDown")
			helpers.assert_eq({ w.clears, #w.judged }, { 1, 1 })
		end)
	end)

	helpers.it("a tap stopped once is not heard by the watcher after it", function()
		CapsWord.run(function(w)
			w.start()
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.start()
			w.active = true
			w.event("leftMouseDown", nil, 1)
			helpers.assert_eq(w.clears, 0)
			w.event("leftMouseDown")
			helpers.assert_eq(w.clears, 1)
		end)
	end)

	helpers.it("the owner of the signals is taken once", function()
		CapsWord.run(function(w)
			w.start()
			w.watchers.stop_gesture_watcher(w.taps[1])
			package.loaded["hotstrings.engine.expander.control_sentinels"] = { set_listener = function() error("another one") end }
			helpers.assert_eq(w.start(), w.taps[2])
			helpers.assert_eq(#w.listener_calls, 3)
		end)
	end)

	helpers.it("a stop leaves nobody listening to the settings or the driver's output", function()
		CapsWord.run(function(w)
			w.start()
			helpers.assert_eq({ type(w.listening[w.settings]), type(w.listening[w.output]) }, { "function", "function" })
			w.watchers.stop_gesture_watcher(w.taps[1])
			helpers.assert_nil(next(w.listening))
		end)
	end)

	helpers.it("a stop forgets when the pointer was last looked at", function()
		CapsWord.run(function(w)
			w.start()
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.start()
			w.active = true
			w.event("mouseMoved")
			helpers.assert_eq(w.clears, 1)
		end, { clock_ms = 100 })
	end)

	helpers.it("one stop retries the taps of every refused start", function()
		CapsWord.run(function(w)
			w.on_tap = function(tap)
				tap.refuses = 1
				function tap.start() return false end
				return tap
			end
			helpers.assert_nil(w.start())
			helpers.assert_nil(w.start())
			helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
			helpers.assert_eq({ w.taps[1].stops, w.taps[2].stops }, { 2, 2 })
		end)
	end)

	helpers.it("a start refused without a gestures engine has no hook to give back", function()
		CapsWord.run(function(w)
			w.revision_error = "no revision"
			helpers.assert_nil(w.watchers.start_gesture_watcher(nil, CapsWord.TOKEN))
			helpers.assert_eq({ w.taps[1].stops, #w.hooks }, { 1, 0 })
		end)
	end)
end)
