--- tests/unit/gestures/engine/engine/test_incremental_direction_matrix.lua

--- ==============================================================================
--- MODULE: Regression — an incremental swipe steps by its direction's distance
---         (incremental-step-by-direction, Linux)
--- DESCRIPTION:
--- The macOS suite's matrix replayed through the Linux decoder, tracker and
--- dispatcher from synthetic evdev frames: every finger count from two to five
--- in all eight directions runs one action on a short or normal swipe, three
--- on a long sweep, and none from jitter or drift back after the sweep.
---
--- ROOT CAUSES ENCODED:
--- 1. Every slot stepped 3.5 mm; the steps are now each direction family's
---    (25 mm horizontal and diagonal, 20 vertical, the manifest defaults this
---    harness relies on: it sets no step).
--- 2. The first action waited for 3.5 mm; it fires at the swipe minimum.
--- 3. A reversal needed half the first step; it needs half the slot's step.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fakes = helpers.load_module("tests.fakes")
local Decoder = helpers.load_module("gestures.engine.mt_decoder")

local BTN_TOUCH = 0x14a
local TOOL = { [1] = 0x145, [2] = 0x14d, [3] = 0x14e, [4] = 0x14f, [5] = 0x148 }
local EMITTER = "gestures.engine.combo_emitter"
local MANAGER = "gestures.engine.manager"
local READER = "platform.input.evdev_reader"

-- Device units per millimetre of the fake pad.
local UNITS = 10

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





-- ================================
-- ================================
-- ======= 1/ Evdev Harness =======
-- ================================
-- ================================

--- The evdev events of a touch of `fingers` contacts 10 mm apart that travels
--- the legs in order, 0.5 mm a frame, then lifts.
--- @param fingers integer Finger count, 2 to 5.
--- @param moves table Array of { direction, mm }.
--- @return table events
local function touch_events(fingers, moves)
	local events = {}
	local function push(t, c, v) events[#events + 1] = { type = t, code = c, value = v } end
	local base_x, base_y = 1000, 900
	for index = 0, fingers - 1 do
		push(Decoder.EV_ABS, Decoder.ABS_MT_SLOT, index)
		push(Decoder.EV_ABS, Decoder.ABS_MT_TRACKING_ID, 700 + index)
		push(Decoder.EV_ABS, Decoder.ABS_MT_POSITION_X, base_x + index * 10 * UNITS)
		push(Decoder.EV_ABS, Decoder.ABS_MT_POSITION_Y, base_y)
		if index > 0 then push(Decoder.EV_KEY, TOOL[index], 0) end
		push(Decoder.EV_KEY, TOOL[index + 1], 1)
		if index == 0 then push(Decoder.EV_KEY, BTN_TOUCH, 1) end
		push(Decoder.EV_SYN, Decoder.SYN_REPORT, 0)
	end
	-- The count must hold for the decoder's stable frames before it is the peak.
	for _ = 1, 4 do push(Decoder.EV_SYN, Decoder.SYN_REPORT, 0) end
	local x, y = 0, 0
	for _, move in ipairs(moves) do
		local vector, remaining = DIRECTIONS[move[1]], move[2]
		while remaining > 0 do
			local leg = math.min(0.5, remaining)
			x, y = x + vector[1] * leg, y + vector[2] * leg
			remaining = remaining - leg
			for index = 0, fingers - 1 do
				push(Decoder.EV_ABS, Decoder.ABS_MT_SLOT, index)
				push(Decoder.EV_ABS, Decoder.ABS_MT_POSITION_X, base_x + index * 10 * UNITS + math.floor(x * UNITS + 0.5))
				push(Decoder.EV_ABS, Decoder.ABS_MT_POSITION_Y, base_y + math.floor(y * UNITS + 0.5))
			end
			push(Decoder.EV_SYN, Decoder.SYN_REPORT, 0)
		end
	end
	for index = fingers - 1, 0, -1 do
		push(Decoder.EV_ABS, Decoder.ABS_MT_SLOT, index)
		push(Decoder.EV_ABS, Decoder.ABS_MT_TRACKING_ID, -1)
		push(Decoder.EV_KEY, TOOL[index + 1], 0)
		if index > 0 then push(Decoder.EV_KEY, TOOL[index], 1) end
		push(Decoder.EV_SYN, Decoder.SYN_REPORT, 0)
	end
	push(Decoder.EV_KEY, BTN_TOUCH, 0)
	push(Decoder.EV_SYN, Decoder.SYN_REPORT, 0)
	return events
end

--- Pumps one touch through a fresh manager whose bound slots are incremental
--- at their manifest step, and counts the combos of each action.
--- @param bindings table slot -> action.
--- @param events table evdev events.
--- @return function count action -> presses
local function pump(bindings, events)
	local saved = { [EMITTER] = package.loaded[EMITTER], [MANAGER] = package.loaded[MANAGER], [READER] = package.loaded[READER] }
	local pressed, manager = {}, nil
	local ok, failure = xpcall(function()
		package.loaded[EMITTER] = {
			press = function(combo) pressed[#pressed + 1] = combo; return true end,
			can_fallback = function() return false end,
		}
		local reader = Fakes.evdev_reader({ events = events })
		package.loaded[READER] = reader
		manager = helpers.load_module(MANAGER)
		manager.init({ enabled = false, persist = false })
		for slot, action in pairs(bindings) do
			helpers.assert_true(manager.set_action(slot, action))
			helpers.assert_true(manager.set_mode(slot, "incremental"))
		end
		reader.open("/dev/input/event-fake", reader.TOUCHPAD)
		manager._test_begin_reading(Decoder.new(), UNITS, UNITS)
		helpers.assert_true(manager.enable())
		manager.pump()
	end, debug.traceback)
	for _, name in ipairs({ EMITTER, MANAGER, READER }) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
	return function(action)
		local combo, total = manager.emit_combo_for(action), 0
		for _, value in ipairs(pressed) do if value == combo then total = total + 1 end end
		return total
	end, #pressed
end





-- =======================================
-- =======================================
-- ======= 2/ The Direction Matrix =======
-- =======================================
-- =======================================

-- Two distinct actions with their own combos stand for the slot and its
-- opposite.
local STEP, BACK = "tab_next", "tab_prev"
-- A pair waits for its own direction minimum (3 mm straight, 5 mm Manhattan
-- diagonally), so its short swipe is 4 mm; three fingers or more fire at 1.5.
local function short_mm(fingers) return fingers == 2 and 4 or 2.5 end
-- 60 mm at a 25 mm step fires at 1.5, 26.5 and 51.5; 50 mm at 20 at 1.5,
-- 21.5 and 41.5.
local function long_mm(direction) return (direction == "up" or direction == "down") and 50 or 60 end

-- Field report 2026-12-19: the desktop scrolls with the same ungrabbed pair,
-- so a bound two-finger swipe is held in every direction, never fired.
helpers.describe("a bound two-finger swipe never fires while the desktop scrolls (two-finger-held)", function()
	for _, direction in ipairs(DIRECTION_ORDER) do
		helpers.it("linux 2 fingers " .. direction .. ": the bound slot and its opposite stay held", function()
			local slot = "swipe_2_" .. direction
			local bindings = { [slot] = STEP, ["swipe_2_" .. OPPOSITE[direction]] = BACK }
			local count, total = pump(bindings, touch_events(2, { { direction, long_mm(direction) } }))
			helpers.assert_eq({ count(STEP), count(BACK), total }, { 0, 0, 0 }, slot)
		end)
	end
end)

helpers.describe("every incremental swipe steps by its direction's distance (incremental-step-by-direction)", function()
	for fingers = 3, 5 do
		for _, direction in ipairs(DIRECTION_ORDER) do
			local slot = string.format("swipe_%d_%s", fingers, direction)
			local opposite = string.format("swipe_%d_%s", fingers, OPPOSITE[direction])
			local bindings = { [slot] = STEP, [opposite] = BACK }
			local label = string.format("linux %d fingers %s", fingers, direction)

			local function expect(moves, steps, what)
				local count, total = pump(bindings, touch_events(fingers, moves))
				helpers.assert_eq({ count(STEP), count(BACK), total }, { steps, 0, steps }, label .. " " .. what)
			end

			helpers.it(label .. ": a short swipe runs one action", function()
				expect({ { direction, short_mm(fingers) } }, 1, "short")
			end)
			helpers.it(label .. ": a normal 15 mm swipe runs one action", function()
				expect({ { direction, 15 } }, 1, "normal")
			end)
			helpers.it(label .. ": a long sweep runs three actions", function()
				expect({ { direction, long_mm(direction) } }, 3, "long")
			end)
			helpers.it(label .. ": jitter runs nothing", function()
				expect({ { direction, 0.5 }, { OPPOSITE[direction], 1.0 }, { direction, 0.5 } }, 0, "jitter")
			end)
			helpers.it(label .. ": drift back after a long sweep adds nothing", function()
				expect({ { direction, long_mm(direction) }, { OPPOSITE[direction], 8 } }, 3, "drift")
			end)
			if PERPENDICULAR[direction] then
				helpers.it(label .. ": a perpendicular swipe runs nothing of the slot", function()
					local count = pump({ [slot] = STEP }, touch_events(fingers, { { PERPENDICULAR[direction], 30 } }))
					helpers.assert_eq(count(STEP), 0, label .. " perpendicular")
				end)
			end
		end
	end
end)
