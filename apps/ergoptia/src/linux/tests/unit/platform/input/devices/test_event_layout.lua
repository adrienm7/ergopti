--- tests/unit/platform/input/devices/test_event_layout.lua

--- ==============================================================================
--- MODULE: Kernel Event Names, Bytes And Measured Size
--- DESCRIPTION:
--- The numbers are the kernel's (input-event-codes.h), the bytes are its struct
--- on both word sizes, and the size is what the compiler measures: a 32-bit
--- userspace must never be read with the 64-bit layout.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.platform.input_devices_fixture")
local Event = helpers.fresh_module("platform.input.event")

local SIZE_64, SIZE_32 = 24, 16

helpers.describe("input event numbers: the kernel's", function()
	helpers.it("names the types, the axes and the values as the header does", function()
		local header = {
			EV_SYN = 0, EV_KEY = 1, EV_REL = 2, EV_ABS = 3, SYN_REPORT = 0,
			ABS_X = 0, ABS_Y = 1, ABS_MT_TOOL_TYPE = 55, ABS_MT_TRACKING_ID = 57, MT_TOOL_PALM = 2,
			REL_X = 0, REL_Y = 1, REL_HWHEEL = 6, REL_WHEEL = 8, REL_WHEEL_HI_RES = 11, REL_HWHEEL_HI_RES = 12,
			BTN_TOUCH = 330, VALUE_UP = 0, VALUE_DOWN = 1, VALUE_REPEAT = 2, SIZE_64BIT = SIZE_64,
		}
		for name, number in pairs(header) do helpers.assert_eq(Event[name], number, name) end
	end)

	helpers.it("takes the four wheel axes for a scroll and no other", function()
		local wheels = { [6] = "horizontal", [8] = "vertical", [11] = "vertical", [12] = "horizontal" }
		for axis = 0, 15 do
			helpers.assert_eq(Event.REL_WHEEL_AXES[axis] == true, wheels[axis] ~= nil, "axis " .. axis)
			helpers.assert_eq((Event.WHEEL_REPORTS[axis] or {}).axis, wheels[axis], "the direction of axis " .. axis)
		end
		for axis, classic in pairs({ [6] = true, [8] = true, [11] = false, [12] = false }) do
			helpers.assert_eq(Event.WHEEL_REPORTS[axis].classic, classic, "whether axis " .. axis .. " counts notches")
		end
	end)

	helpers.it("gives each wheel direction a layer code no key has", function()
		local seen, KEY_MAX = {}, 0x2ff
		for _, axis in ipairs({ "vertical", "horizontal" }) do
			for _, direction in ipairs({ 1, -1 }) do
				local code = Event.wheel_layer_code(axis, direction)
				helpers.assert_type(code, "number", axis .. " " .. direction)
				helpers.assert_true(code > KEY_MAX, "above every key code")
				helpers.assert_eq(seen[code], nil, "shared with no other direction")
				seen[code] = true
			end
		end
		helpers.assert_eq(Event.wheel_layer_code("vertical", 0), nil, "a wheel at rest has no code")
		helpers.assert_eq(Event.wheel_layer_code("diagonal", 1), nil, "nor has an unknown axis")
	end)

	helpers.it("keeps the layer codes a stored layer table was written with", function()
		helpers.assert_eq(Event.WHEEL_LAYER_CODES,
			{ vertical = { [1] = 4097, [-1] = 4098 }, horizontal = { [1] = 4099, [-1] = 4100 } })
	end)

	helpers.it("takes the mouse's own buttons for clicks, never a finger contact", function()
		local codes = {
			{ 0xff, false, "the last code before the buttons" }, { 0x100, true, "BTN_0" }, { 0x110, true, "BTN_LEFT" },
			{ 0x117, true, "BTN_TASK" }, { 0x11f, true, "the last button" }, { 0x120, false, "BTN_JOYSTICK" },
			{ 0x145, false, "BTN_TOOL_FINGER" }, { 0x14a, false, "BTN_TOUCH" }, { 30, false, "KEY_A" },
		}
		for _, case in ipairs(codes) do helpers.assert_eq(Event.is_pointer_button(case[1]), case[2], case[3]) end
	end)
end)

helpers.describe("input event bytes: the primitives", function()
	helpers.it("writes the low byte first, at any width", function()
		helpers.assert_eq(Event.pack_uint_le(0x04030201, 4), "\1\2\3\4")
		helpers.assert_eq(Event.pack_uint_le(0x04030201, 2), "\1\2", "what does not fit is cut")
		helpers.assert_eq(Event.pack_uint_le(5, 1), "\5")
		helpers.assert_eq(Event.pack_uint_le(5, 8), "\5\0\0\0\0\0\0\0")
	end)

	helpers.it("writes signed values in two's complement", function()
		local values = { [0] = "\0\0\0\0", [1] = "\1\0\0\0", [-1] = "\255\255\255\255", [-2] = "\254\255\255\255",
			[-2147483648] = "\0\0\0\128", [2147483647] = "\255\255\255\127" }
		for value, bytes in pairs(values) do
			helpers.assert_eq(Event.pack_i32_le(value), bytes, "the bytes of " .. value)
			helpers.assert_eq(Event.unpack_i32_le(bytes, 1), value, "the value of " .. value)
		end
	end)

	helpers.it("weighs every byte by its place", function()
		helpers.assert_eq(Event.unpack_i32_le("\9\1\2\3\4", 2), 0x04030201)
		helpers.assert_eq(Event.unpack_u16_le("\9\1\2", 2), 0x0201)
		helpers.assert_eq(Event.unpack_uint_le("\9\1\2\3", 2, 3), 0x030201)
		helpers.assert_eq(Event.unpack_uint_le("\9\7", 2, 1), 7)
		helpers.assert_eq(Event.unpack_uint_le("\0\0\0\0\1\0\0\0", 1, 8), 4294967296, "a 64-bit second count")
	end)

	helpers.it("has no value for a field with a byte missing at either end", function()
		-- Offset 0 is before the first byte; -1 is the last one, so a field that
		-- starts there misses only its second byte.
		for _, offset in ipairs({ -2, -1, 0, 2, 3, 4, 5 }) do
			helpers.assert_eq(Event.unpack_i32_le("\1\2\3\4", offset), nil, "i32 at " .. offset)
		end
		for _, offset in ipairs({ -1, 0, 4, 5 }) do
			helpers.assert_eq(Event.unpack_u16_le("\1\2\3\4", offset), nil, "u16 at " .. offset)
			helpers.assert_eq(Event.unpack_uint_le("\1\2\3\4", offset, 2), nil, "uint at " .. offset)
		end
	end)

	helpers.it("has no value for a field that is no field", function()
		helpers.assert_eq(Event.unpack_uint_le(nil, 1, 2), nil)
		helpers.assert_eq(Event.unpack_uint_le(12, 1, 2), nil)
		helpers.assert_eq(Event.unpack_uint_le("\1\2", 1, nil), nil)
		helpers.assert_eq(Event.unpack_uint_le("\1\2", 1, "1"), nil)
		helpers.assert_eq(Event.unpack_uint_le("\1\2", 1, 0), nil)
	end)
end)

helpers.describe("input event bytes: the struct", function()
	helpers.it("splits a timestamp into the seconds and microseconds of its word size", function()
		helpers.assert_eq(Event.encode(1, 0x0201, -1, SIZE_32, 3000004),
			"\3\0\0\0\4\0\0\0" .. "\1\0" .. "\1\2" .. "\255\255\255\255")
		helpers.assert_eq(Event.encode(2, 8, 1, SIZE_64, 999999),
			"\0\0\0\0\0\0\0\0" .. "\63\66\15\0\0\0\0\0" .. "\2\0" .. "\8\0" .. "\1\0\0\0")
	end)

	helpers.it("writes no time for a timestamp that is none", function()
		for _, timestamp in ipairs({ -1, -5000000, "3000004", true }) do
			helpers.assert_eq(Event.encode(1, 30, 1, SIZE_32, timestamp):sub(1, 8), string.rep("\0", 8),
				"no time for " .. tostring(timestamp))
		end
		helpers.assert_eq(Event.encode(1, 30, 1, SIZE_32, 1):sub(1, 8), "\0\0\0\0\1\0\0\0", "one microsecond is a time")
	end)

	helpers.it("reads one struct from a longer read", function()
		local bytes = Event.encode(1, 30, 1, SIZE_32, 5) .. Event.encode(1, 31, 0, SIZE_32, 6)
		helpers.assert_eq(Event.decode(bytes, SIZE_32),
			{ type = 1, code = 30, value = 1, seconds = 0, microseconds = 5, timestamp_us = 5 })
	end)

	helpers.it("finds the payload behind a time of any width", function()
		helpers.assert_eq(Event.decode("\5\0\0" .. "\6\0\0" .. "\1\0" .. "\30\0" .. "\2\0\0\0", 14),
			{ type = 1, code = 30, value = 2, seconds = 5, microseconds = 6, timestamp_us = 5000006 })
	end)

	helpers.it("reads nothing with a size no struct has", function()
		for _, size in ipairs({ 8, 9, 23, 25 }) do
			helpers.assert_eq(Event.decode(string.rep("\1", 32), size), nil, "size " .. size)
		end
		helpers.assert_eq(Event.decode(24, SIZE_64), nil, "a number is no buffer")
	end)
end)

helpers.describe("input event size: measured by the compiler", function()
	--- What native_size answers twice over a foreign function interface.
	local function measured(options)
		local ffi, sizes = Fixture.ffi(options), {}
		Fixture.with_modules({ ffi = ffi }, function()
			local codec = helpers.fresh_module("platform.input.event")
			sizes[1], sizes[2], sizes[3] = codec.native_size(), codec.native_size(), #codec.encode(1, 30, 1)
			sizes.decodes = codec.decode(string.rep("\0", sizes[1])) ~= nil and codec.decode(string.rep("\0", sizes[1] - 1)) == nil
			codec._reset_measurement()
			sizes.cdefs = ffi.cdefs
			codec.native_size()
			sizes.probed_again = ffi.cdefs == sizes.cdefs + 1
		end)
		return sizes, ffi
	end

	--- Checks the size every question was answered with.
	local function assert_size(options, size, why)
		local sizes, ffi = measured(options)
		helpers.assert_eq({ sizes[1], sizes[2], sizes[3] }, { size, size, size }, why)
		helpers.assert_true(sizes.decodes, "a struct is read with the same size")
		helpers.assert_eq(sizes.cdefs, 1, "the compiler is asked once")
		helpers.assert_true(sizes.probed_again, "and again once the answer is forgotten")
		return ffi
	end

	helpers.it("reads and writes the size it measured, asking once", function()
		for _, size in ipairs({ SIZE_32, SIZE_64, 32 }) do
			local ffi = assert_size({ sizeof = function(name) return name == "struct input_event" and size or nil end }, size, "size " .. size)
			helpers.assert_eq(ffi.measures, 2, "one measure for each of the two probes")
		end
	end)

	helpers.it("measures a struct another module declared first", function()
		for _, refusal in ipairs({ "attempt to redefine 'timeval' at line 1", "redefinition of 'timeval'" }) do
			assert_size({ refusals = { refusal, refusal }, redefined = true, sizeof = function() return SIZE_32 end }, SIZE_32)
		end
	end)

	helpers.it("falls back to the 64-bit size for an answer that is no struct size", function()
		local refusal = "declaration specifier expected"
		local unusable = {
			{ "a refused declaration", { refusals = { refusal, refusal }, sizeof = function() return SIZE_32 end } },
			{ "a refused declaration another module's struct outlives",
				{ refusals = { refusal, refusal }, redefined = true, sizeof = function() return SIZE_32 end } },
			{ "a size too small for a time and a payload", { sizeof = function() return SIZE_32 - 1 end } },
			{ "a size that is no number", { sizeof = function() return "16" end } },
			{ "no size at all", { sizeof = function() return nil end } },
			{ "a measure that raises", { sizeof = function() error("invalid C type", 0) end } },
		}
		for _, case in ipairs(unusable) do assert_size(case[2], SIZE_64, case[1]) end
	end)

	helpers.it("falls back on a runtime with no foreign functions, looking once", function()
		for _, ffi in ipairs({ false, true }) do
			Fixture.with_modules({ ffi = ffi }, function()
				local codec = helpers.fresh_module("platform.input.event")
				helpers.assert_eq(codec.native_size(), SIZE_64)
				package.loaded.ffi = Fixture.ffi({ sizeof = function() return SIZE_32 end })
				helpers.assert_eq(codec.native_size(), SIZE_64, "the size never changes under a running process")
			end)
		end
	end)
end)
