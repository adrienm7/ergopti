--- tests/unit/gestures/engine/decoder_pad.lua

--- ==============================================================================
--- MODULE: A Touchpad Feeding the Multitouch Decoder
--- DESCRIPTION:
--- The kernel events of a pad of ten units per millimeter, frame by frame and
--- with their stamps, and a decoder whose log lines are kept.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LOG_MODULE = "core.logger.engine.shim"
local TIMINGS_MODULE = "core.timing.engine.timings"
local EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
local SLOT, MAJOR, POS_X, POS_Y, TRACKING = 0x2f, 0x30, 0x35, 0x36, 0x39
local BTN_TOUCH = 0x14a
local TOOL = { [1] = 0x145, [2] = 0x14d, [3] = 0x14e, [4] = 0x14f, [5] = 0x148 }

M.TOOL, M.BTN_TOUCH = TOOL, BTN_TOUCH
M.EV_SYN, M.EV_KEY, M.EV_ABS = EV_SYN, EV_KEY, EV_ABS

--- Loads the decoder with its log recorded and, when given, other timings.
--- @param timings table|nil A double of the shared timings registry.
--- @return table decoder module, table lines
function M.load(timings)
	local lines = {}
	local function record(level)
		return function(tag, format, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	local previous_timings = package.loaded[TIMINGS_MODULE]
	if timings then package.loaded[TIMINGS_MODULE] = timings end
	local loaded, module = pcall(helpers.load_module_with_dependency, "gestures.engine.mt_decoder", LOG_MODULE,
		{ info = record("info"), error = record("error"), warn = record("warn"), debug = record("debug") })
	package.loaded[TIMINGS_MODULE] = previous_timings
	if not loaded then error(module, 0) end
	return module, lines
end

--- The log texts of one level.
--- @param lines table
--- @param level string
--- @return table
function M.texts(lines, level)
	local out = {}
	for _, line in ipairs(lines) do
		if line.level == level then out[#out + 1] = line.text end
	end
	return out
end

--- A pad in front of a fresh decoder.
--- @param opts table|nil Decoder options; units_per_mm is 10 unless given.
--- @return table pad
function M.new(opts)
	local module, lines = M.load()
	local options = { units_per_mm = { x = 10, y = 10 } }
	for key, value in pairs(opts or {}) do options[key] = value end
	if options.units_per_mm == false then options.units_per_mm = nil end
	local decoder = module.new(options)
	local pad = { decoder = decoder, lines = lines, module = module }

	function pad.feed(etype, code, value, stamp)
		return decoder:feed({ type = etype, code = code, value = value, timestamp_us = stamp })
	end
	function pad.key(code, value) return pad.feed(EV_KEY, code, value) end
	function pad.abs(code, value) return pad.feed(EV_ABS, code, value) end
	--- Closes a frame stamped `at` seconds and returns the gesture it completed.
	function pad.frame(at) return pad.feed(EV_SYN, 0, 0, math.floor(at * 1e6 + 0.5)) end
	--- Selects a slot (when given) and reports the given axes of it.
	function pad.contact(slot, x, y, id, major)
		if slot then pad.abs(SLOT, slot) end
		if id then pad.abs(TRACKING, id) end
		if x then pad.abs(POS_X, x) end
		if y then pad.abs(POS_Y, y) end
		if major then pad.abs(MAJOR, major) end
	end
	--- The finger count the kernel reports from now on.
	function pad.count(fingers)
		for other, code in pairs(TOOL) do
			if other ~= fingers then pad.key(code, 0) end
		end
		if fingers > 0 then pad.key(TOOL[fingers], 1) end
	end
	--- Every finger up, in one frame.
	function pad.lift(at)
		pad.count(0)
		pad.key(BTN_TOUCH, 0)
		return pad.frame(at)
	end
	--- Lands `fingers` contacts side by side, 20 mm apart, held two frames.
	function pad.land(fingers, at, x, y)
		for index = 0, fingers - 1 do
			pad.contact(index, (x or 1000) + index * 200, y or 1000, 10 + index)
		end
		pad.key(BTN_TOUCH, 1)
		pad.count(fingers)
		pad.frame(at)
		pad.frame(at)
	end
	--- Moves the first `fingers` contacts from their landing by (dx, dy) units.
	function pad.move(fingers, at, dx, dy, x, y)
		for index = 0, fingers - 1 do
			pad.contact(index, (x or 1000) + index * 200 + dx, (y or 1000) + dy)
		end
		pad.frame(at)
	end
	return pad
end

return M
