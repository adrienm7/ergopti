--- tests/unit/gestures/engine/engine/test_incremental_tab_step.lua

--- ==============================================================================
--- MODULE: Regression — one three-finger swipe switches one tab
---         (three-finger-tab-step)
--- DESCRIPTION:
--- On the maintainer's Mac (2026-10-28, 12:51 field run) the vertical
--- three-finger swipe (tab_prev / tab_next, incremental) switched two or three
--- tabs per swipe: a 19.84-unit swipe committed 3 steps at sensitivity 5, and a
--- small swipe often fired nothing.
---
--- ROOT CAUSES ENCODED:
--- 1. The step was one action every 5 units, far below a normal swipe's 15 to
---    45, and the first action needed a full step. The slot's default is now
---    its direction family's, 20 per action vertically, the first one at
---    Geometry.INCREMENTAL_FIRST_STEP, the swipe minimum: the actions land at
---    1.5, 21.5, 41.5 and so on (incremental-step-by-direction, 2026-12-03).
--- 2. When the distance shrank below a step boundary (sd 39.78 after 8 steps,
---    4.91 after 1) the engine rebased its origin and step count on the current
---    point, so the next small move forward fired the same step again.
--- ==============================================================================

local helpers = require("tests.helpers")

-- About 125 Hz, the rate the touch device reports frames at.
local FRAME_DT_SEC = 0.008

local HAND = { { x = 40, y = 50 }, { x = 50, y = 50 }, { x = 60, y = 50 } }

local GESTURES = {
	swipe_2_up = "none", swipe_2_down = "none", swipe_2_left = "none", swipe_2_right = "none",
	swipe_3_up = "tab_prev", swipe_3_down = "tab_next",
	swipe_3_left = "none", swipe_3_right = "none",
	swipe_4_up = "none", swipe_4_down = "none", swipe_4_left = "none", swipe_4_right = "none",
	tap_2 = "none", tap_3 = "none", tap_4 = "none", tap_5 = "none",
}





-- =================================
-- =================================
-- ======= 1/ Engine Harness =======
-- =================================
-- =================================

--- Builds a fresh engine with the shipped incremental defaults.
--- @param sensitivity number|nil Step to use instead of the manifest default.
--- @param held function|nil The core state's system_held predicate.
--- @return table harness { path, lift, fired, finish }
local function new_harness(sensitivity, held)
	local hs = _G.hs
	local saved_clock = hs.timer.secondsSinceEpoch
	local saved_absolute = hs.timer.absoluteTime
	local saved_scheduler = package.loaded["core.events.timer_scheduler"]
	local saved_timings = package.loaded["core.timing.engine.timings"]
	local clock = 2000.0
	hs.timer.secondsSinceEpoch = function() return clock end
	hs.timer.absoluteTime = function() return clock * 1e9 end
	package.loaded["core.events.timer_scheduler"] = nil
	package.loaded["core.timing.engine.timings"] = nil
	package.loaded["gestures.engine.engine"] = nil
	hs.eventtap.__reset()

	local Manifest = require("menu.engine.manifest_reader")
	local step_up = sensitivity or Manifest.default_for("gestures.sensitivities.swipe_3_up")
	local step_down = sensitivity or Manifest.default_for("gestures.sensitivities.swipe_3_down")
	local Engine = require("gestures.engine.engine")
	local fired = {}
	local initialized = Engine.init({
		enabled = true,
		ga = GESTURES,
		modes = { swipe_3_up = "incremental", swipe_3_down = "incremental" },
		sensitivities = { swipe_3_up = step_up, swipe_3_down = step_down },
		system_held = held,
	}, {
		execute_single = function(a) fired[#fired + 1] = a; return true end,
		execute_axis   = function(a) fired[#fired + 1] = a; return true end,
		set_gesture_in_progress = function() end,
	})
	helpers.assert_true(initialized == true, "the engine must initialize on the stub eventtap")

	local harness = { fired = fired }
	local offset = 0

	--- Plays one frame of the three fingers at a vertical offset.
	--- @param dy number Offset of the hand from where it landed.
	local function frame(dy)
		local touches = {}
		for _, c in ipairs(HAND) do
			touches[#touches + 1] = { absoluteVector = { position = { x = c.x, y = c.y + dy } } }
		end
		Engine.process_frame(touches)
		clock = clock + FRAME_DT_SEC
		offset = dy
	end

	--- Moves the hand through each waypoint at `speed` units per frame, after
	--- resting on the landing point for the finger-count settle.
	--- @param waypoints table Array of offsets along the swipe.
	--- @param speed number|nil Units per frame (0.6 by default).
	function harness.path(waypoints, speed)
		speed = speed or 0.6
		for _ = 1, 10 do frame(0) end
		for _, target in ipairs(waypoints) do
			while math.abs(target - offset) > speed do
				frame(offset + (target > offset and speed or -speed))
			end
			frame(target)
		end
	end

	--- Lifts every finger.
	function harness.lift()
		Engine.process_frame({})
		clock = clock + FRAME_DT_SEC
	end

	--- Restores the clock and drops the engine instance.
	function harness.finish()
		Engine.stop()
		hs.timer.secondsSinceEpoch = saved_clock
		hs.timer.absoluteTime = saved_absolute
		package.loaded["core.events.timer_scheduler"] = saved_scheduler
		package.loaded["core.timing.engine.timings"] = saved_timings
		package.loaded["gestures.engine.engine"] = nil
	end

	return harness
end

--- Plays one swipe along waypoints, lifts, and returns the fired actions.
--- @param waypoints table
--- @param sensitivity number|nil
--- @return table fired
local function swipe(waypoints, sensitivity, held)
	local h = new_harness(sensitivity, held)
	h.path(waypoints)
	h.lift()
	local fired = h.fired
	h.finish()
	return fired
end

--- Asserts that exactly `count` actions, all `action`, fired.
--- @param fired table
--- @param count number
--- @param action string
--- @param what string
local function assert_fires(fired, count, action, what)
	local same = true
	for _, a in ipairs(fired) do if a ~= action then same = false end end
	helpers.assert_true(#fired == count and same,
		what .. ": expected " .. count .. " x " .. action .. ", fired: " .. table.concat(fired, ", "))
end





-- =====================================
-- =====================================
-- ======= 2/ One Swipe, One Tab =======
-- =====================================
-- =====================================

helpers.describe("a three-finger swipe switches one tab (three-finger-tab-step)", function()
	helpers.it("aborts an implausible finite touch jump without dispatching a burst", function()
		local h = new_harness(1)
		h.path({ 105 }, 105)
		h.lift()
		helpers.assert_eq(#h.fired, 0, "an over-limit frame must not be truncated into real actions")
		for _ = 1, 100 do h.lift() end
		h.path({ 4 }, 4)
		h.lift()
		helpers.assert_eq(#h.fired, 4, "a new physical gesture must work after the rejected frame")
		h.finish()
	end)

	helpers.it("accepts a frame exactly at the bounded action limit", function()
		local h = new_harness(1)
		h.path({ 100 }, 100)
		h.lift()
		helpers.assert_eq(#h.fired, 100)
		h.finish()
	end)

	helpers.it("rejects an extreme internal step even if state bypasses the setter", function()
		local h = new_harness(1e-300)
		h.path({ 4 }, 4)
		h.lift()
		helpers.assert_eq(#h.fired, 0)
		h.finish()
	end)
	helpers.it("the logged 19.84-unit swipe switches exactly one tab", function()
		assert_fires(swipe({ 19.84 }), 1, "tab_next", "sd 19.84 committed 3 steps at sensitivity 5")
	end)

	helpers.it("a short deliberate 4.9-unit swipe still switches one tab", function()
		assert_fires(swipe({ -4.9 }), 1, "tab_prev", "a short swipe must not be lost")
	end)

	helpers.it("a 21-unit swipe switches exactly one tab", function()
		assert_fires(swipe({ 21 }), 1, "tab_next", "a normal swipe below the second action")
	end)

	helpers.it("a 32-unit swipe switches two tabs", function()
		assert_fires(swipe({ 32 }), 2, "tab_next", "a long swipe past 21.5")
	end)

	helpers.it("a very long 60-unit swipe switches three tabs", function()
		assert_fires(swipe({ 60 }), 3, "tab_next", "a very long swipe past 41.5")
	end)
end)

-- Never a double action (maintainer, 2026-11-03): while macOS uses the slot's
-- gesture itself, the engine fires none of the slot's steps.
helpers.describe("a slot macOS uses fires nothing (gesture-held-by-macos)", function()
	helpers.it("a held slot fires no step, the other slots still do", function()
		local asked = {}
		local function held(slot) asked[#asked + 1] = slot; return slot == "swipe_3_down" end
		assert_fires(swipe({ 60 }, nil, held), 0, "tab_next", "macOS runs its own gesture on swipe_3_down")
		helpers.assert_true(#asked > 0, "the engine asks before it fires")
		assert_fires(swipe({ -60 }, nil, held), 3, "tab_prev", "swipe_3_up is not held")
	end)
end)





-- ====================================================
-- ====================================================
-- ======= 3/ Drift Never Adds or Removes a Tab =======
-- ====================================================
-- ====================================================

helpers.describe("drift around a step boundary holds the tabs fired (three-finger-tab-step)", function()
	helpers.it("hovering just below the first step does not fire it twice", function()
		-- 4.91 after one step in the field log: the hand dips under the first
		-- step (1.5), comes back and goes on, then drifts back as it lifts.
		assert_fires(swipe({ 1.8, 1.2, 1.9, 1.2, 8.5, 7.3 }), 1, "tab_next", "a dip below the step")
	end)

	helpers.it("hovering just below a later step does not fire it twice", function()
		-- sd 39.78 after 8 steps at sensitivity 5 in the field log; the step
		-- boundaries are now at 1.5, 6.5, 11.5 ... 41.5, 46.5: the hand hovers
		-- around the ninth.
		local fired = swipe({ 41.8, 41.2, 41.9, 41.2, 45.0 }, 5)
		assert_fires(fired, 9, "tab_next", "a dip below a later boundary")
	end)

	helpers.it("lift-off drift back does not reverse a short swipe", function()
		assert_fires(swipe({ 5.0, 3.2 }), 1, "tab_next", "a short swipe drifting back as it lifts")
	end)

	helpers.it("a real reversal still switches back", function()
		-- Back half a step (10) from the last fire at 1.5 rebases at -8.5, and
		-- the first step (1.5) later the opposite tab runs.
		local fired = swipe({ 20, -12 })
		helpers.assert_true(#fired == 2 and fired[1] == "tab_next" and fired[2] == "tab_prev",
			"a swipe brought back past its start is a reversal; fired: " .. table.concat(fired, ", "))
	end)
end)
