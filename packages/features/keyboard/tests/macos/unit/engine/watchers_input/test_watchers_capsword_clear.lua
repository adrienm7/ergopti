--- tests/unit/keyboard/engine/watchers_input/test_watchers_capsword_clear.lua

--- ==============================================================================
--- MODULE: How a CapsWord Ends
--- DESCRIPTION:
--- A key, a click, a movement or the driver's own output ends CapsWord: the
--- Karabiner variable is cleared once, Caps Lock goes off, and the log says what
--- ended it. A clear that is refused or overtaken leaves the next event free.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.unit.keyboard.engine.watchers_input.doubles")
local CapsWord = require("tests.unit.keyboard.engine.watchers_input.capsword_world")

local unlocks = CapsWord.unlocks
-- The Caps Lock light is corrected once more, after macOS settled.
local LIGHT_DELAY = 0.15

--- The newest timer that corrects the Caps Lock light.
local function light(w)
	for index = #w.timers, 1, -1 do
		if w.timers[index].delay == LIGHT_DELAY then return w.timers[index] end
	end
	return nil
end





-- ===============================
-- ===============================
-- ======= 1/ What Ends It =======
-- ===============================
-- ===============================

helpers.describe("CapsWord ends: the pointer", function()
	helpers.it("each kind ends it while checked, under its own name, and never otherwise", function()
		for _, case in ipairs({
			{ "mouseMoved", nil, "pointer_motion" }, { "scrollWheel", nil, "pointer_motion" },
			{ "gesture", nil, "gesture" }, { "leftMouseDown", nil, "left_click" },
			{ "rightMouseDown", nil, "right_click" }, { "otherMouseDown", 2, "middle_click" },
			{ "otherMouseDown", 3, "other_buttons" },
		}) do
			CapsWord.run(function(w)
				w.running()
				helpers.assert_eq(w.set_pointer(case[3], false), true)
				helpers.assert_eq(w.event(case[1], case[2]), false, "the event is never taken")
				helpers.assert_eq(w.clears, 0, case[3])
				w.set_pointer(case[3], true)
				helpers.assert_eq(w.event(case[1], case[2]), false)
				w.expect({ "info: CapsWord deactivated: pointer " .. case[3] .. "." })
				helpers.assert_eq({ w.clears, unlocks(w) }, { 1, 0 }, "the light waits for the variable")
				helpers.assert_eq({ w.timers[1].cancels, w.touch[#w.touch] }, { 1, "stop" }, "the session is over")
			end)
		end
	end)

	helpers.it("movements are looked at every tenth of a second, clicks always", function()
		CapsWord.run(function(w)
			w.running()
			w.active = false
			w.event("mouseMoved")
			for _, kind in ipairs({ "mouseMoved", "scrollWheel", "gesture" }) do w.event(kind) end
			helpers.assert_eq(w.clears, 1)
			w.clock_ms = w.clock_ms + 99
			w.event("mouseMoved")
			helpers.assert_eq(w.clears, 1)
			w.clock_ms = w.clock_ms + 1
			w.event("mouseMoved")
			helpers.assert_eq(w.clears, 2)
			for index, click in ipairs({ { "leftMouseDown" }, { "rightMouseDown" }, { "otherMouseDown", 2 },
				{ "otherMouseDown", 4 } }) do
				w.event(click[1], click[2])
				helpers.assert_eq(w.clears, 2 + index, click[1])
			end
			w.expect({}, "a CapsWord nobody knows of is no news")
		end)
	end)

	helpers.it("the first movement after an activation or a new start counts", function()
		CapsWord.run(function(w)
			w.running()
			w.active = false
			w.event("mouseMoved")
			w.signal("on")
			w.event("mouseMoved")
			helpers.assert_eq(w.clears, 2, "the movement before the activation does not mask this one")
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.start()
			w.active = true
			w.event("mouseMoved")
			helpers.assert_eq(w.clears, 3)
		end)
		CapsWord.run(function(w)
			w.start()
			w.active = true
			w.event("mouseMoved")
			helpers.assert_eq(w.clears, 1, "a tenth of a second after the clock's origin")
		end, { clock_ms = 100 })
	end)

	helpers.it("an event the watcher did not ask for is an error, and is let through", function()
		CapsWord.run(function(w)
			w.running()
			helpers.assert_eq(w.event(99), false)
			w.expect({ "error: Exception: CapsWord watcher received an unwatched event type 99" })
		end)
	end)
end)

helpers.describe("CapsWord ends: the keys and the driver's output", function()
	helpers.it("a key ends it for the cause its reader gives", function()
		CapsWord.run(function(w)
			w.running()
			helpers.assert_eq(w.event("keyDown"), false)
			helpers.assert_eq({ #w.judged, w.clears }, { 1, 0 }, "a letter continues the word")
			w.cause = "delimiter typed"
			w.for_sequences = true
			w.event("keyDown")
			helpers.assert_eq({ #w.judged, w.clears }, { 1, 0 }, "a key the sequences decide is theirs")
			w.for_sequences = false
			w.event("keyDown")
			w.expect({ "info: CapsWord deactivated: delimiter typed." })
			helpers.assert_eq({ w.clears, unlocks(w) }, { 1, 1 }, "Caps Lock is off before the next letter")
			w.event("keyDown")
			helpers.assert_eq({ #w.judged, w.clears }, { 2, 1 }, "without a CapsWord a key is not judged")
		end)
	end)

	helpers.it("the watcher stopped while a key is judged ends nothing", function()
		CapsWord.run(function(w)
			w.running()
			w.cause = "delimiter typed"
			w.on_judge = function() w.watchers.stop_gesture_watcher(w.taps[1]) end
			w.event("keyDown")
			helpers.assert_eq(w.clears, 0)
		end)
	end)

	helpers.it("a delimiter the driver types ends it, only while the watcher runs", function()
		CapsWord.run(function(w)
			w.start()
			w.output.report("word ")
			helpers.assert_eq(w.clears, 0, "no CapsWord is on")
			w.signal("on")
			w.take()
			w.output.report("word")
			helpers.assert_eq(w.clears, 0)
			w.output.report("word ")
			w.expect({ "info: CapsWord deactivated: delimiter in driver output." })
			helpers.assert_eq({ w.clears, unlocks(w) }, { 1, 1 })
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.active = true
			w.output.report("word ")
			w.output_observers[1]("word ")
			helpers.assert_eq(w.clears, 1)
		end)
	end)

	helpers.it("its own action ends it, under the cause given", function()
		CapsWord.run(function(w)
			helpers.assert_eq(w.watchers.deactivate_capsword_by_action(), false, "no watcher runs")
			w.running()
			helpers.assert_eq(w.watchers.deactivate_capsword_by_action(), true)
			w.expect({ "info: CapsWord deactivated: switched off by its action." })
			helpers.assert_eq({ w.clears, unlocks(w) }, { 1, 1 })
			w.signal("on")
			w.watchers.deactivate_capsword_by_action("action undo")
			w.expect({ "info: CapsWord deactivated: action undo." })
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ The Writer Answers =======
-- =====================================
-- =====================================

helpers.describe("CapsWord ends: the clear of the Karabiner variable", function()
	helpers.it("one clear at a time, and the light goes off when it settles", function()
		CapsWord.run(function(w)
			w.running()
			w.event("leftMouseDown")
			w.active = true
			w.event("leftMouseDown")
			helpers.assert_eq(w.clears, 1, "the clear in flight holds the next one")
			w.take()
			w.settle(true, "written")
			w.expect({ "debug: CapsWord clear settled (pointer left_click)." })
			helpers.assert_eq(unlocks(w), 1)
			light(w).callback()
			helpers.assert_eq(unlocks(w), 2, "and once more after macOS settled")
			light(w).callback()
			helpers.assert_eq(unlocks(w), 2, "the correction runs once")
			w.event("leftMouseDown")
			helpers.assert_eq(w.clears, 2, "a settled clear frees the next event")
			helpers.assert_eq(light(w).cancels, 0)
		end)
	end)

	helpers.it("a clear Karabiner refuses is a warning, keeps the light, and frees the next event", function()
		for _, answer in ipairs({ { false, "denied" }, { "yes", "odd" } }) do
			CapsWord.run(function(w)
				w.running()
				w.event("leftMouseDown")
				w.take()
				w.settle(answer[1], answer[2])
				w.expect({ "warn: CapsWord clear did not settle successfully: " .. answer[2] .. "." })
				helpers.assert_eq({ unlocks(w), light(w) }, { 0, nil })
				w.event("leftMouseDown")
				helpers.assert_eq(w.clears, 2)
			end)
		end
	end)

	helpers.it("a clear overtaken by a newer CapsWord leaves its light alone", function()
		for _, overtake in ipairs({
			function(w) w.signal("on") end,
			function(w) w.revision_error = "no revision" end,
		}) do
			CapsWord.run(function(w)
				w.running()
				w.event("leftMouseDown")
				overtake(w)
				w.take()
				w.settle(true, "written")
				w.expect({ "debug: CapsWord LED clear superseded by newer local intent." })
				helpers.assert_eq(unlocks(w), 0)
			end)
			CapsWord.run(function(w)
				w.running()
				w.event("leftMouseDown")
				w.settle(true, "written")
				overtake(w)
				light(w).callback()
				helpers.assert_eq(unlocks(w), 1, "nor does the later correction touch it")
			end)
		end
	end)
end)

helpers.describe("CapsWord ends: a clear that settles out of order", function()
	helpers.it("a late settlement frees neither the newer clear nor a stopped watcher", function()
		CapsWord.run(function(w)
			w.running()
			w.event("leftMouseDown")
			w.signal("on")
			w.event("leftMouseDown")
			w.settle(true, "written", 1)
			w.event("leftMouseDown")
			helpers.assert_eq(w.clears, 2, "the second clear is still in flight")
			w.watchers.stop_gesture_watcher(w.taps[1])
			w.take()
			w.settle(true, "written", 2)
			w.settle(false, "denied", 2)
			w.expect({})
			helpers.assert_eq(unlocks(w), 0)
		end)
	end)

	helpers.it("a clear settled before the writer returns is over when it returns", function()
		CapsWord.run(function(w)
			w.running()
			w.on_supersede = function(callback)
				w.accept_clear(callback)
				w.settle(true, "written")
				return true, w.revision
			end
			w.event("leftMouseDown")
			w.expect({ "debug: CapsWord clear settled (pointer left_click).",
				"info: CapsWord deactivated: pointer left_click." })
			w.event("leftMouseDown")
			helpers.assert_eq(w.clears, 2)
		end)
		CapsWord.run(function(w)
			w.running()
			w.on_supersede = function(callback) callback(false, "denied", 7) return "odd", w.revision end
			w.event("leftMouseDown")
			w.expect({ "warn: CapsWord clear did not settle successfully: denied." },
				"a settled clear has said everything")
		end)
	end)

	helpers.it("an accepted clear overtaken before the writer returns ends no session", function()
		for index, overtake in ipairs({
			function(w) w.signal("on") end,
			function(w) w.revision_error = "no revision" end,
			function(w) w.watchers.stop_gesture_watcher(w.taps[1]) end,
		}) do
			CapsWord.run(function(w)
				w.running()
				w.on_supersede = function(callback)
					local accepted, revision = w.accept_clear(callback)
					overtake(w)
					w.take()
					return accepted, revision
				end
				w.watchers.deactivate_capsword_by_action("test")
				w.expect({}, "case " .. index)
				helpers.assert_eq(unlocks(w), 0)
			end)
		end
	end)
end)

helpers.describe("CapsWord ends: a writer that fails", function()
	-- The answers that are no clear, and what the log says of each.
	local ANSWERS = {
		{ function() error("writer gone", 0) end, "error: CapsWord activation supersession raised: writer gone" },
		{ function() return "maybe" end, "error: CapsWord activation supersession returned an invalid result: maybe." },
		{ function() return nil end, "error: CapsWord activation supersession returned an invalid result: nil." },
		{ function() return false end, nil },
	}

	helpers.it("is named, and the next event tries again", function()
		for _, answer in ipairs(ANSWERS) do
			CapsWord.run(function(w)
				w.running()
				w.on_supersede = answer[1]
				w.event("leftMouseDown")
				w.expect({ answer[2] })
				helpers.assert_eq({ w.timers[1].cancels, unlocks(w) }, { 0, 0 }, "the session goes on")
				w.on_supersede = nil
				w.event("leftMouseDown")
				helpers.assert_eq(w.clears, 2)
				w.expect({ "info: CapsWord deactivated: pointer left_click." })
			end)
		end
	end)

	helpers.it("does not free the clear of a newer CapsWord", function()
		for _, answer in ipairs(ANSWERS) do
			CapsWord.run(function(w)
				w.running()
				w.on_supersede = function()
					w.on_supersede = nil
					w.signal("on")
					w.event("leftMouseDown")
					return answer[1]()
				end
				w.event("leftMouseDown")
				helpers.assert_eq(w.clears, 2)
				w.event("leftMouseDown")
				helpers.assert_eq(w.clears, 2, "the newer clear is still in flight")
			end)
		end
	end)
end)





-- ============================
-- ============================
-- ======= 3/ The Light =======
-- ============================
-- ============================

--- Ends one CapsWord and settles its clear.
local function end_one(w)
	w.signal("on")
	w.event("leftMouseDown")
	w.take()
	w.settle(true, "written")
end

helpers.describe("CapsWord ends: the later correction of the light", function()
	helpers.it("a second end replaces the first correction", function()
		CapsWord.run(function(w)
			w.running()
			end_one(w)
			local first = light(w)
			end_one(w)
			helpers.assert_eq({ first.cancels, light(w).cancels }, { 1, 0 })
			first.callback()
			helpers.assert_eq(unlocks(w), 2, "the replaced correction does nothing")
			light(w).callback()
			helpers.assert_eq(unlocks(w), 3)
		end)
	end)

	helpers.it("a replaced correction that will not go blocks the next clear until it does", function()
		CapsWord.run(function(w)
			w.running()
			end_one(w)
			local first = light(w)
			first.refuses = 3
			end_one(w)
			w.expect({ "error: Superseded CapsWord LED timer cancellation failed; retained for retry: false.",
				"debug: CapsWord clear settled (pointer left_click)." })
			w.signal("on")
			local clears = w.clears
			w.event("leftMouseDown")
			w.expect({ "error: CapsWord timer backlog cancellation failed; retained for retry: false.",
				"error: CapsWord clear blocked by prior timer cleanup debt." })
			helpers.assert_eq(w.clears, clears)
			helpers.assert_eq(first.cancels, 2)
			first.refuses = 0
			w.event("leftMouseDown")
			helpers.assert_eq({ w.clears, first.cancels }, { clears + 1, 3 })
		end)
	end)

	helpers.it("a debt that appears while the clear settles leaves the light to the next one", function()
		CapsWord.run(function(w)
			w.running()
			w.event("leftMouseDown")
			w.settle(true, "written")
			local first = light(w)
			w.signal("on")
			w.event("leftMouseDown")
			-- The inactivity timer of a new session will not go: it is owed.
			w.signal("on")
			w.timers[#w.timers].refuses = 2
			w.signal("off")
			w.take()
			local revision = w.revision
			w.revision = w.writes[#w.writes].revision
			local before = unlocks(w)
			w.settle(true, "written")
			w.revision = revision
			w.expect({ "error: CapsWord timer backlog cancellation failed; retained for retry: false.",
				"error: CapsWord LED correction blocked by prior timer cleanup debt." })
			helpers.assert_eq({ unlocks(w), first.cancels }, { before, 0 })
		end)
	end)
end)

helpers.describe("CapsWord ends: a correction that cannot be armed", function()
	helpers.it("a correction that cannot be armed is named, and Caps Lock is off all the same", function()
		local failures = { { name = "it had fired", detail = "timer unavailable", cancels = true,
			arm = function(handle) handle.fired = true return handle, true end } }
		for _, failure in ipairs(Doubles.ARMING_FAILURES) do failures[#failures + 1] = failure end
		for _, failure in ipairs(failures) do
			CapsWord.run(function(w)
				w.running()
				w.event("leftMouseDown")
				w.arm = failure.arm
				w.take()
				w.settle(true, "written")
				w.expect({ "error: CapsWord LED correction timer could not be armed: " .. failure.detail .. "." },
					failure.name)
				helpers.assert_eq({ unlocks(w), light(w).cancels }, { 1, failure.cancels and 1 or 0 }, failure.name)
				helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), true)
				helpers.assert_eq(light(w).cancels, failure.cancels and 1 or 0, "nothing is left to cancel")
			end)
		end
	end)

	helpers.it("a rejected correction that will not go is kept for the stop", function()
		CapsWord.run(function(w)
			w.running()
			w.event("leftMouseDown")
			w.arm = function(handle) handle.refuses = 1 return handle, false end
			w.take()
			w.settle(true, "written")
			w.expect({ "error: Rejected CapsWord LED timer cancellation failed; retained for retry: false.",
				"error: CapsWord LED correction timer could not be armed: timer unavailable." })
			helpers.assert_eq(w.watchers.stop_gesture_watcher(w.taps[1]), true)
			helpers.assert_eq(light(w).cancels, 2)
		end)
	end)
end)
