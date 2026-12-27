--- tests/unit/keyboard/engine/watchers_input/test_watchers_capsword_start.lua

--- ==============================================================================
--- MODULE: CapsWord Watcher Start
--- DESCRIPTION:
--- The CapsWord watcher needs an event tap, the gestures engine's touch hook and
--- the Karabiner control signals. Each way one fails refuses the start, gives
--- back the others, leaves its callbacks inert and names the failure; then which
--- signal, touch and event does what.
--- ==============================================================================

local helpers = require("tests.helpers")
local CapsWord = require("tests.unit.keyboard.engine.watchers_input.capsword_world")

local TAP_STARTED = "success: Trackpad CapsWord watcher started."
local HOOKED = "success: Bare-touch CapsWord hook registered on gestures engine."
local NO_GESTURES = "debug: No gestures engine: the trackpads are read at each CapsWord."
local STOPPED = "debug: Trackpad CapsWord resources stopped with the Ergopti lease."
local SENTINELS = "hotstrings.engine.expander.control_sentinels"
local LISTENER = "karabiner.capsword"





-- ==========================
-- ==========================
-- ======= 1/ A Start =======
-- ==========================
-- ==========================

helpers.describe("CapsWord watcher: a start", function()
	helpers.it("watches every pointer kind and the keys, the touches and the signals", function()
		CapsWord.run(function(w)
			helpers.assert_eq(w.start(), w.taps[1], "the caller owns the tap")
			w.expect({ TAP_STARTED, HOOKED })
			local types = {}
			for _, value in ipairs(w.taps[1].types) do types[value] = true end
			for name, value in pairs(CapsWord.TYPES) do helpers.assert_eq(types[value], true, name) end
			helpers.assert_eq(#w.taps[1].types, 7)
			helpers.assert_eq(w.taps[1].live, true)
			helpers.assert_eq(w.listener_calls, { { LISTENER, true } })
			w.hooks[1]({ "finger" })
			helpers.assert_eq(w.frames, { { "gestures", { "finger" } } })
		end)
	end)

	helpers.it("without a gestures engine, or one that shares no touch, reads the trackpads itself", function()
		CapsWord.run(function(w)
			helpers.assert_eq(w.watchers.start_gesture_watcher(nil, CapsWord.TOKEN), w.taps[1])
			w.expect({ TAP_STARTED, NO_GESTURES })
			w.signal("on")
			helpers.assert_nil(w.fed, "nobody else reads the trackpads")
			helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), true)

			w.gestures.set_any_touch_hook = "later"
			helpers.assert_eq(w.start(), w.taps[2])
			w.expect({ STOPPED, TAP_STARTED, NO_GESTURES })
			w.signal("on")
			helpers.assert_eq(w.fed, "fed", "the engine says whether it receives the touches")
		end)
	end)

	helpers.it("a lease that has no valid token starts nothing", function()
		for _, token in ipairs({ "", "ABC", 12 }) do
			CapsWord.run(function(w)
				local _, reason = require("keyboard.adapters.karabiner.lease_contract").runtime_variable_name("capsword", token)
				helpers.assert_nil(w.watchers.start_gesture_watcher(w.gestures, token))
				w.expect({ "error: CapsWord watcher refused — " .. reason .. "." })
				helpers.assert_eq({ #w.taps, #w.hooks, #w.listener_calls }, { 0, 0, 0 })
			end)
		end
	end)

	helpers.it("a missing control-signal owner is named, and asked for again", function()
		CapsWord.run(function(w)
			local previous, loads = package.preload[SENTINELS], 0
			package.preload[SENTINELS] = function() loads = loads + 1 error("no sentinels", 0) end
			local ok, failure = pcall(function()
				helpers.assert_nil(w.start())
				helpers.assert_eq(#w.taps, 0)
				local lines = w.take()
				helpers.assert_eq(#lines, 1)
				helpers.assert_contains(lines[1], "error: CapsWord control signal owner could not be loaded: ")
				helpers.assert_contains(lines[1], "no sentinels")
				helpers.assert_nil(w.start())
			end)
			package.preload[SENTINELS] = previous
			if not ok then error(failure, 0) end
			helpers.assert_eq(loads, 2)
		end, { sentinels_missing = true })
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ A Refused Start =======
-- ==================================
-- ==================================

--- Each failure of a start: its lines, how often the tap was stopped, and the
--- hooks the gestures engine was given.
local FAILURES = {
	{ name = "the tap raises", arrange = function(w) w.on_tap = function() error("no tap", 0) end end,
		lines = { "error: Trackpad CapsWord watcher creation failed: no tap" }, stops = 0, hooks = 0 },
	{ name = "there is no tap", arrange = function(w) w.on_tap = function() return nil end end,
		lines = { "error: Trackpad CapsWord watcher creation failed: nil" }, stops = 0, hooks = 0 },
	{ name = "the tap's start raises", arrange = function(w)
		w.on_tap = function(tap) function tap:start() self.live = true error("no grant", 0) end return tap end
	end, lines = { "error: Trackpad CapsWord watcher failed to start: no grant" }, stops = 1, hooks = 0 },
	{ name = "the tap does not start", arrange = function(w)
		w.on_tap = function(tap) function tap.start() return false end return tap end
	end, lines = { "error: Trackpad CapsWord watcher failed to start: false" }, stops = 1, hooks = 0,
		label = "Partial-start CapsWord eventtap" },
	{ name = "the touch hook raises", arrange = function(w)
		w.on_hook = function(callback) if callback then error("no hook", 0) end end
	end, lines = { TAP_STARTED, "error: Bare-touch CapsWord hook registration failed: no hook" }, stops = 1, hooks = 2,
		label = "Touch-hook CapsWord eventtap rollback" },
	{ name = "the variable cannot be read", arrange = function(w) w.revision_error = "no revision" end,
		lines = { TAP_STARTED, HOOKED, "error: CapsWord control listener could not be acquired: no revision." },
		stops = 1, hooks = 2 },
	{ name = "the variable has no revision", arrange = function(w) w.revision = "seven" end,
		lines = { TAP_STARTED, HOOKED, "error: CapsWord control listener could not be acquired: seven." },
		stops = 1, hooks = 2 },
	{ name = "the signals are refused", arrange = function(w)
		w.on_listener = function(callback) if callback then w.signals[1] = callback error("taken", 0) end end
	end, lines = { TAP_STARTED, HOOKED, "error: CapsWord control listener could not be acquired: taken." },
		stops = 1, hooks = 2, label = "CapsWord listener acquisition rollback" },
}

--- Puts the world back in order, so that the next start succeeds.
local function repair(w)
	w.on_tap, w.on_hook, w.on_listener, w.revision_error, w.revision = nil, nil, nil, nil, 7
end

helpers.describe("CapsWord watcher: a start macOS refuses", function()
	helpers.it("names the failure and gives everything back", function()
		for _, case in ipairs(FAILURES) do
			CapsWord.run(function(w)
				case.arrange(w)
				helpers.assert_nil(w.start(), case.name)
				w.expect(case.lines, case.name)
				helpers.assert_eq({ w.taps[1].stops, #w.hooks }, { case.stops, case.hooks }, case.name)
				if case.hooks == 2 then helpers.assert_eq(w.hooks[2], "none", case.name) end
				helpers.assert_eq(w.watchers.note_capsword_activated(), false, "no watcher runs")

				repair(w)
				helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true, case.name)
				helpers.assert_eq({ w.taps[1].stops, #w.hooks }, { case.stops, case.hooks }, "nothing is left to stop")
			end)
		end
	end)

	helpers.it("the callbacks of a refused start end nothing", function()
		for _, case in ipairs(FAILURES) do
			CapsWord.run(function(w)
				case.arrange(w)
				w.start()
				w.active = true
				w.take()
				helpers.assert_eq(w.event("leftMouseDown", nil, 1), false, case.name)
				if w.signals[1] then w.signal("on", 1) end
				helpers.assert_eq({ w.clears, #w.observed }, { 0, 0 }, case.name)
				w.expect({}, case.name)
			end)
		end
	end)

	helpers.it("nor do they once a later start succeeds", function()
		for _, case in ipairs(FAILURES) do
			CapsWord.run(function(w)
				case.arrange(w)
				w.start()
				repair(w)
				helpers.assert_eq(w.start(), w.taps[2], case.name)
				w.active = true
				w.event("leftMouseDown", nil, 1)
				helpers.assert_eq(w.clears, 0, case.name)
				w.event("leftMouseDown")
				helpers.assert_eq(w.clears, 1, "the running tap ends it")
			end)
		end
	end)
end)

helpers.describe("CapsWord watcher: what a refused start could not give back", function()
	helpers.it("a tap that will not stop is named, and the next stop retries it", function()
		for _, case in ipairs(FAILURES) do
			if case.label then
				CapsWord.run(function(w)
					case.arrange(w)
					local shape = w.on_tap or function(tap) return tap end
					w.on_tap = function(tap) tap.refuses = 2 return shape(tap) end
					helpers.assert_nil(w.start())
					local lines = w.take()
					helpers.assert_eq(lines[#lines - 1],
						"error: " .. case.label .. " stop failed; retained for retry: false.")
					repair(w)
					helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), false)
					w.expect({ "error: Partial-start CapsWord backlog stop failed; retained for retry: false." })
					helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
					helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
					helpers.assert_eq(w.taps[1].stops, 3, case.name)
				end)
			end
		end
	end)

	helpers.it("a touch hook that will not go is removed by the next stop", function()
		for _, index in ipairs({ 5, 8 }) do
			CapsWord.run(function(w)
				FAILURES[index].arrange(w)
				local fail = w.on_hook or function() end
				w.on_hook = function(callback) fail(callback) if not callback then error("stuck", 0) end end
				helpers.assert_nil(w.start())
				helpers.assert_eq(#w.hooks, 2)
				w.take()
				helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), false)
				w.expect({ "error: Bare-touch CapsWord hook removal failed; retained for retry: stuck." })
				repair(w)
				helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
				helpers.assert_eq(w.watchers.stop_gesture_watcher(nil), true)
				helpers.assert_eq({ #w.hooks, w.hooks[4] }, { 4, "none" })
			end)
		end
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ The Signals =======
-- ==============================
-- ==============================

helpers.describe("CapsWord watcher: Karabiner's signals and the touches", function()
	helpers.it("an activation opens a session, an exit closes it, a command tap is noted", function()
		CapsWord.run(function(w)
			w.start()
			w.signal("on")
			helpers.assert_eq(w.observed, { { 1, CapsWord.TOKEN } })
			helpers.assert_eq({ w.touch, w.key_resets, #w.timers, w.timers[1].delay }, { { "begin" }, 1, 1, 10 })
			w.signal("command")
			helpers.assert_eq({ w.command_taps, #w.observed }, { 1, 1 })
			w.signal("something else")
			helpers.assert_eq(#w.observed, 1)
			w.signal("off")
			helpers.assert_eq(w.observed[2], { 0, CapsWord.TOKEN })
			helpers.assert_eq({ w.touch, w.timers[1].cancels, #w.timers }, { { "begin", "stop" }, 1, 1 })
		end)
	end)

	helpers.it("a signal of another lease, or of a stopped watcher, opens nothing", function()
		CapsWord.run(function(w)
			w.start()
			w.foreign_lease = true
			w.signal("on")
			helpers.assert_eq({ #w.observed, #w.touch, #w.timers }, { 1, 0, 0 })
			w.foreign_lease = false
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.signal("on")
			w.signal("command")
			helpers.assert_eq({ #w.observed, w.command_taps, #w.timers }, { 1, 0, 0 })
		end)
	end)

	helpers.it("a finger that lands ends CapsWord at once while gestures are checked", function()
		CapsWord.run(function(w)
			w.running()
			w.land()
			w.expect({ "info: CapsWord deactivated: pointer gesture." })
			helpers.assert_eq({ w.clears, CapsWord.unlocks(w) }, { 1, 1 })
		end)
		CapsWord.run(function(w)
			w.running()
			helpers.assert_eq(w.set_pointer("gesture", false), true)
			w.land()
			helpers.assert_eq(w.clears, 0)
			w.set_pointer("gesture", true)
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.active = true
			w.land()
			helpers.assert_eq(w.clears, 0, "a finger seen after the stop ends nothing")
		end)
	end)

	helpers.it("a trackpad reader that fails is logged, and the delay still runs", function()
		CapsWord.run(function(w)
			w.touch_error = "no touch"
			w.running()
			w.signal("on")
			w.expect({ "error: Exception: no touch" })
			helpers.assert_eq(w.timers[#w.timers].delay, 10)
		end)
	end)

	helpers.it("a CapsWord the driver switched on opens the same session", function()
		CapsWord.run(function(w)
			helpers.assert_eq(w.watchers.note_capsword_activated(), false)
			helpers.assert_eq(#w.timers, 0)
			w.start()
			helpers.assert_eq(w.watchers.note_capsword_activated(), true)
			helpers.assert_eq({ w.touch, w.key_resets, #w.timers }, { { "begin" }, 1, 1 })
		end)
	end)
end)
