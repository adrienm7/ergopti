--- tests/unit/gestures/engine/engine/test_incremental_direction_matrix.lua

--- ==============================================================================
--- MODULE: Regression — an incremental swipe steps by its direction's distance
---         (incremental-step-by-direction)
--- DESCRIPTION:
--- Maintainer reports on macOS 1.1.1 (2026-12-03): the three-finger tab swipe,
--- incremental, ignored a short swipe and switched two or three tabs on a
--- normal one; every incremental swipe, of two to five fingers and in every
--- direction, must run one action on a short or normal swipe and more only on
--- a long sweep, with no extra action from jitter or drift back.
---
--- ROOT CAUSES ENCODED:
--- 1. Every slot stepped 3.5 mm (the manifest's default), a seventh of a
---    normal swipe; the steps are now each direction family's manifest
---    default: 25 mm horizontal and diagonal, 20 vertical.
--- 2. The first action waited for min(4, step) = 3.5 mm; it now fires at the
---    swipe minimum, 1.5 mm, as soon as the swipe is recognised.
--- 3. A reversal needed half the first step, which a smaller first step would
---    have made 0.75 mm of drift; it needs half the slot's step.
--- 4. The engine fell back to a local 3.5 for a slot whose state carried no
---    step; this harness passes none, so the manifest default is what counts.
--- ==============================================================================

local helpers = require("tests.helpers")

-- About 125 Hz, the rate the touch device reports frames at.
local FRAME_DT_SEC = 0.008

local INV_SQRT2 = 1 / math.sqrt(2)
local DIRECTIONS = {
	left = { -1, 0 }, right = { 1, 0 }, up = { 0, -1 }, down = { 0, 1 },
	left_up = { -INV_SQRT2, -INV_SQRT2 }, right_up = { INV_SQRT2, -INV_SQRT2 },
	left_down = { -INV_SQRT2, INV_SQRT2 }, right_down = { INV_SQRT2, INV_SQRT2 },
}
local DIRECTION_ORDER = { "left", "right", "up", "down", "left_up", "right_up", "left_down", "right_down" }
local OPPOSITE = {
	left = "right", right = "left", up = "down", down = "up",
	left_up = "right_down", right_down = "left_up", right_up = "left_down", left_down = "right_up",
}
local PERPENDICULAR = { left = "up", right = "down", up = "left", down = "right" }





-- =================================
-- =================================
-- ======= 1/ Engine Harness =======
-- =================================
-- =================================

--- Plays one gesture on a fresh engine and returns the actions it ran.
--- @param fingers integer Finger count.
--- @param bindings table slot -> action; every other slot is unbound.
--- @param moves table Array of { direction, mm } legs, travelled in order.
--- @return table fired
local function play(fingers, bindings, moves)
	local hs = _G.hs
	local saved_clock = hs.timer.secondsSinceEpoch
	local saved_absolute = hs.timer.absoluteTime
	local saved_scheduler = package.loaded["core.events.timer_scheduler"]
	local saved_timings = package.loaded["core.timing.engine.timings"]
	local clock = 4000.0
	hs.timer.secondsSinceEpoch = function() return clock end
	hs.timer.absoluteTime = function() return clock * 1e9 end
	package.loaded["core.events.timer_scheduler"] = nil
	package.loaded["core.timing.engine.timings"] = nil
	package.loaded["gestures.engine.engine"] = nil
	hs.eventtap.__reset()

	local ga, modes = {}, {}
	for slot, action in pairs(bindings) do
		ga[slot] = action
		modes[slot] = "incremental"
	end
	for count = 2, 5 do ga["tap_" .. count] = "none" end
	local Engine = require("gestures.engine.engine")
	local fired = {}
	local initialized = Engine.init({ enabled = true, ga = ga, modes = modes, sensitivities = {} }, {
		execute_single = function(action) fired[#fired + 1] = action; return true end,
		execute_axis   = function(action) fired[#fired + 1] = action; return true end,
		set_gesture_in_progress = function() end,
	})
	helpers.assert_true(initialized == true, "the engine must initialize on the stub eventtap")

	-- Fingers 10 mm apart in a row, the hand's centre at (60, 50).
	local x, y = 0, 0
	local function frame()
		local touches = {}
		for index = 1, fingers do
			local cx = 60 + (index - (fingers + 1) / 2) * 10
			touches[#touches + 1] = { absoluteVector = { position = { x = cx + x, y = 50 + y } } }
		end
		Engine.process_frame(touches)
		clock = clock + FRAME_DT_SEC
	end
	-- Rest for the finger-count settle, then travel each leg at 0.6 mm a frame.
	for _ = 1, 10 do frame() end
	for _, move in ipairs(moves) do
		local vector, remaining = DIRECTIONS[move[1]], move[2]
		while remaining > 0 do
			local leg = math.min(0.6, remaining)
			x, y = x + vector[1] * leg, y + vector[2] * leg
			remaining = remaining - leg
			frame()
		end
	end
	Engine.process_frame({})
	clock = clock + FRAME_DT_SEC

	Engine.stop()
	hs.timer.secondsSinceEpoch = saved_clock
	hs.timer.absoluteTime = saved_absolute
	package.loaded["core.events.timer_scheduler"] = saved_scheduler
	package.loaded["core.timing.engine.timings"] = saved_timings
	package.loaded["gestures.engine.engine"] = nil
	return fired
end

--- Counts how many times an action ran.
--- @param fired table
--- @param action string
--- @return integer count
local function count(fired, action)
	local total = 0
	for _, name in ipairs(fired) do if name == action then total = total + 1 end end
	return total
end





-- =======================================
-- =======================================
-- ======= 2/ The Direction Matrix =======
-- =======================================
-- =======================================

-- A pair waits for its own direction minimum (3 mm straight, 5 mm Manhattan
-- diagonally), so its short swipe is 4 mm; three fingers or more fire at 1.5.
local function short_mm(fingers) return fingers == 2 and 4 or 2.5 end
-- The long sweep and its expected actions: 60 mm at a 25 mm step fires at
-- 1.5, 26.5 and 51.5; 50 mm at a 20 mm step at 1.5, 21.5 and 41.5.
local function long_sweep(direction)
	if direction == "up" or direction == "down" then return 50, 3 end
	return 60, 3
end

helpers.describe("every incremental swipe steps by its direction's distance (incremental-step-by-direction)", function()
	for fingers = 2, 5 do
		for _, direction in ipairs(DIRECTION_ORDER) do
			local slot = string.format("swipe_%d_%s", fingers, direction)
			local opposite = string.format("swipe_%d_%s", fingers, OPPOSITE[direction])
			local bindings = { [slot] = "step", [opposite] = "back" }
			local label = string.format("%d fingers %s", fingers, direction)

			helpers.it(label .. ": a short swipe runs one action", function()
				local fired = play(fingers, bindings, { { direction, short_mm(fingers) } })
				helpers.assert_eq({ count(fired, "step"), count(fired, "back") }, { 1, 0 }, label .. " short")
			end)

			helpers.it(label .. ": a normal 15 mm swipe runs one action", function()
				local fired = play(fingers, bindings, { { direction, 15 } })
				helpers.assert_eq({ count(fired, "step"), count(fired, "back") }, { 1, 0 }, label .. " normal")
			end)

			helpers.it(label .. ": a long sweep runs three actions", function()
				local mm, expected = long_sweep(direction)
				local fired = play(fingers, bindings, { { direction, mm } })
				helpers.assert_eq({ count(fired, "step"), count(fired, "back") }, { expected, 0 }, label .. " long")
			end)

			helpers.it(label .. ": jitter runs nothing", function()
				local fired = play(fingers, bindings, {
					{ direction, 0.5 }, { OPPOSITE[direction], 1.0 }, { direction, 0.8 }, { OPPOSITE[direction], 0.6 },
				})
				helpers.assert_eq(#fired, 0, label .. " jitter")
			end)

			helpers.it(label .. ": drift back after a long sweep adds nothing", function()
				local mm, expected = long_sweep(direction)
				local fired = play(fingers, bindings, { { direction, mm }, { OPPOSITE[direction], 8 } })
				helpers.assert_eq({ count(fired, "step"), count(fired, "back") }, { expected, 0 }, label .. " drift")
			end)

			if PERPENDICULAR[direction] then
				helpers.it(label .. ": a perpendicular swipe runs nothing", function()
					local fired = play(fingers, { [slot] = "step" }, { { PERPENDICULAR[direction], 30 } })
					helpers.assert_eq(#fired, 0, label .. " perpendicular")
				end)
			end
		end
	end
end)
