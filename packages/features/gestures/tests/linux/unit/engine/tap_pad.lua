--- tests/unit/gestures/engine/tap_pad.lua

--- ==============================================================================
--- MODULE: A Touchpad Feeding the Tap Detector
--- DESCRIPTION:
--- The kernel events of a pad of ten units per millimeter, its frames stamped in
--- milliseconds from one start.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local Detector = helpers.load_module("gestures.engine.tap_detector")

local EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
local SYN_REPORT = 0
local SLOT, TRACKING, POS_X, POS_Y = 0x2f, 0x39, 0x35, 0x36
local BTN_TOUCH = 0x14a
local TOOL = { [1] = 0x145, [2] = 0x14d, [3] = 0x14e, [4] = 0x14f, [5] = 0x148 }
local START_US = 5000000

--- A detector at 10 units per millimeter with helpers that stamp each frame.
--- @return table pad
function M.new()
	local detector = Detector.new({ units_x = 10, units_y = 10 })
	local self = { detector = detector }
	function self.key(code, value) return detector.feed({ type = EV_KEY, code = code, value = value }) end
	function self.abs(code, value) return detector.feed({ type = EV_ABS, code = code, value = value }) end
	--- Closes a frame `ms` after the start and returns the tap it completed.
	function self.frame(ms)
		return detector.feed({ type = EV_SYN, code = SYN_REPORT, value = 0,
			timestamp_us = START_US + math.floor(ms * 1000 + 0.5) })
	end
	--- Puts a contact down in a slot.
	function self.land(slot, id, x, y)
		if slot then self.abs(SLOT, slot) end
		self.abs(TRACKING, id)
		if x then self.abs(POS_X, x) end
		if y then self.abs(POS_Y, y) end
	end
	--- Lifts the contacts of the given slots and every finger key.
	function self.lift(slots, fingers)
		for _, slot in ipairs(slots) do
			self.abs(SLOT, slot)
			self.abs(TRACKING, -1)
		end
		self.key(TOOL[fingers], 0)
		self.key(BTN_TOUCH, 0)
	end
	--- One finger down at (x, y) in slot 0.
	function self.one(x, y, ms)
		self.land(0, 7, x or 100, y or 100)
		self.key(BTN_TOUCH, 1)
		self.key(TOOL[1], 1)
		return self.frame(ms or 0)
	end
	--- One finger lands with a silent slot register and lifts from slot zero.
	function self.tap_after_loss()
		self.land(nil, 9, 100, 100)
		self.key(TOOL[1], 1)
		self.frame(20)
		self.abs(SLOT, 0)
		self.abs(TRACKING, -1)
		self.key(TOOL[1], 0)
		return self.frame(40)
	end
	return self
end


return M
