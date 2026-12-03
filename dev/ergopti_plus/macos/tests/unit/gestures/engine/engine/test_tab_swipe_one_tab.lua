--- tests/unit/gestures/engine/engine/test_tab_swipe_one_tab.lua

--- ==============================================================================
--- MODULE: Regression — one horizontal three-finger swipe switches one tab
---         (horizontal-tab-swipe-one-tab)
--- DESCRIPTION:
--- Maintainer report on macOS 1.1.1: the recommended three-finger left / right
--- swipe (tab_next / tab_prev) ignored a small swipe and switched two or three
--- tabs on a longer one.
---
--- ROOT CAUSE ENCODED:
--- The features manifest shipped gestures.modes.swipe_3_left / swipe_3_right as
--- "incremental" with a 3.5 mm step, so a swipe fired one tab per 3.5 mm of
--- travel (a 10 mm swipe fired 2, a 14 mm one 3) and nothing below 3.5 mm. The
--- slots now ship "x1": one action per gesture, latched until the fingers
--- lift, decided from the shared direction minimum (swipe_minimum_mm) with the
--- shared straight-axis sector as the guard against incidental movement. The
--- harness reads the mode and step from the manifest, so a default switched
--- back to "incremental" fails here.
--- ==============================================================================

local helpers = require("tests.helpers")

-- About 125 Hz, the rate the touch device reports frames at.
local FRAME_DT_SEC = 0.008

-- Three fingers side by side across the swipe axis (a horizontal swipe).
local HAND = { { x = 50, y = 40 }, { x = 50, y = 50 }, { x = 50, y = 60 } }

local GESTURES = {
	swipe_2_up = "none", swipe_2_down = "none", swipe_2_left = "none", swipe_2_right = "none",
	swipe_3_up = "none", swipe_3_down = "none",
	swipe_3_left = "tab_next", swipe_3_right = "tab_prev",
	swipe_4_up = "none", swipe_4_down = "none", swipe_4_left = "none", swipe_4_right = "none",
	tap_2 = "none", tap_3 = "none", tap_4 = "none", tap_5 = "none",
}





-- =================================
-- =================================
-- ======= 1/ Engine Harness =======
-- =================================
-- =================================

--- Builds a fresh engine with the shipped mode and step of both tab slots.
--- @return table harness { path, lift, fired, finish }
local function new_harness()
	local hs = _G.hs
	local saved_clock = hs.timer.secondsSinceEpoch
	local saved_absolute = hs.timer.absoluteTime
	local saved_scheduler = package.loaded["core.events.timer_scheduler"]
	local saved_timings = package.loaded["core.timing.engine.timings"]
	local clock = 3000.0
	hs.timer.secondsSinceEpoch = function() return clock end
	hs.timer.absoluteTime = function() return clock * 1e9 end
	package.loaded["core.events.timer_scheduler"] = nil
	package.loaded["core.timing.engine.timings"] = nil
	package.loaded["gestures.engine.engine"] = nil
	hs.eventtap.__reset()

	local Manifest = require("menu.engine.manifest_reader")
	local modes, sensitivities = {}, {}
	for _, slot in ipairs({ "swipe_3_left", "swipe_3_right" }) do
		modes[slot] = Manifest.default_for("gestures.modes." .. slot)
		sensitivities[slot] = Manifest.default_for("gestures.sensitivities." .. slot)
	end
	local Engine = require("gestures.engine.engine")
	local fired = {}
	local initialized = Engine.init({
		enabled = true,
		ga = GESTURES,
		modes = modes,
		sensitivities = sensitivities,
	}, {
		execute_single = function(a) fired[#fired + 1] = a; return true end,
		execute_axis   = function(a) fired[#fired + 1] = a; return true end,
		set_gesture_in_progress = function() end,
	})
	helpers.assert_true(initialized == true, "the engine must initialize on the stub eventtap")

	local harness = { fired = fired }
	local offset = 0

	--- Plays one frame of the three fingers at a horizontal offset.
	--- @param dx number Offset of the hand from where it landed.
	--- @param dy number|nil Vertical offset (0 by default).
	local function frame(dx, dy)
		local touches = {}
		for _, c in ipairs(HAND) do
			touches[#touches + 1] = { absoluteVector = { position = { x = c.x + dx, y = c.y + (dy or 0) } } }
		end
		Engine.process_frame(touches)
		clock = clock + FRAME_DT_SEC
		offset = dx
	end
	harness.frame = frame

	--- Rests on the landing point for the finger-count settle, then moves the
	--- hand through each waypoint at `speed` units per frame.
	--- @param waypoints table Array of horizontal offsets.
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
--- @param speed number|nil
--- @return table fired
local function swipe(waypoints, speed)
	local h = new_harness()
	h.path(waypoints, speed)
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

helpers.describe("a horizontal three-finger swipe switches one tab (horizontal-tab-swipe-one-tab)", function()
	helpers.it("the shipped tab slots fire once per swipe", function()
		local Manifest = require("menu.engine.manifest_reader")
		helpers.assert_eq(Manifest.default_for("gestures.modes.swipe_3_left"), "x1")
		helpers.assert_eq(Manifest.default_for("gestures.modes.swipe_3_right"), "x1")
		helpers.assert_eq(Manifest.recommended_for("gestures.modes.swipe_3_left"), "x1")
		helpers.assert_eq(Manifest.recommended_for("gestures.modes.swipe_3_right"), "x1")
	end)

	helpers.it("a long 30 mm swipe left switches exactly one tab", function()
		assert_fires(swipe({ -30 }), 1, "tab_next", "a long swipe fired one tab per 3.5 mm")
	end)

	helpers.it("a long 30 mm swipe right switches exactly one tab", function()
		assert_fires(swipe({ 30 }), 1, "tab_prev", "a long swipe fired one tab per 3.5 mm")
	end)

	helpers.it("a fast long swipe switches exactly one tab", function()
		assert_fires(swipe({ -40 }, 3), 1, "tab_next", "a brisk swipe")
	end)

	helpers.it("a short deliberate 3 mm swipe still switches one tab", function()
		assert_fires(swipe({ -3 }), 1, "tab_next", "a swipe below the 3.5 mm step was lost")
	end)

	helpers.it("a long swipe drifting back as it lifts switches one tab", function()
		assert_fires(swipe({ -25, -22 }), 1, "tab_next", "lift-off drift")
	end)
end)





-- =======================================
-- =======================================
-- ======= 3/ Jitter Fires Nothing =======
-- =======================================
-- =======================================

helpers.describe("resting fingers that jitter switch no tab (horizontal-tab-swipe-one-tab)", function()
	helpers.it("a tiny horizontal jitter fires nothing", function()
		assert_fires(swipe({ 0.5, -0.5, 0.4, -0.4, 0.5, 0 }), 0, "tab_next", "jitter below the swipe minimum")
	end)

	helpers.it("a vertical drift with a little horizontal travel fires no tab", function()
		local h = new_harness()
		for _ = 1, 10 do h.frame(0, 0) end
		for step = 1, 20 do h.frame(-0.1 * step, 0.5 * step) end
		h.lift()
		assert_fires(h.fired, 0, "tab_next", "a mostly vertical move is not a horizontal swipe")
		h.finish()
	end)
end)
