--- tests/unit/platform/input/uinput_writer/test_event_routing.lua

--- ==============================================================================
--- MODULE: uinput Writer Event Routing
--- DESCRIPTION:
--- Which device receives an event, which events are refused before the kernel
--- sees them, and what a lost acknowledgement does to the rest of the channel,
--- for an ordinary channel and for a captured one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")

-- evdev codes at each boundary between the keyboard and the pointer device.
local KEYBOARD_CODES = { 1, 30, 0xff, 0x160, 0x2bf }
local POINTER_CODES = { 0x100, 0x110, 0x117, 0x15f, 0x2c0, 0x2ff }

local INVALID_KEYS = { { 0, 1 }, { -1, 1 }, { 30.5, 1 }, { 0x300, 1 }, { "30", 1 }, { nil, 1 }, { 30, 3 }, { 30, -1 },
	{ 30, "1" }, { 30, nil } }
local INVALID_MOVEMENTS = { { 10, 1 }, { 13, 1 }, { -1, 1 }, { "0", 1 }, { 0, 1.5 }, { 0, "1" }, { 0, nil },
	{ 0, 2147483648 }, { 0, -2147483649 } }

--- Opens a channel, captured or not, with a quiet log.
local function channel(captured)
	local session = Channel.new()
	if captured then session.own() else session.open() end
	session.log.take()
	return session
end

--- The events a device received, "" when it does not exist.
local function trace(device) return device and Channel.trace(device) or "" end




-- ============================================
-- ============================================
-- ======= 1/ Routing and refusal =============
-- ============================================
-- ============================================

for _, captured in ipairs({ false, true }) do
	local kind = captured and "captured" or "ordinary"
	helpers.describe("uinput_writer: events of a " .. kind .. " channel", function()
		helpers.it("sends keys to the keyboard and buttons to the pointer", function()
			local session = channel(captured)
			local keys, buttons = {}, {}
			for _, code in ipairs(KEYBOARD_CODES) do
				for _, value in ipairs({ 1, 2, 0 }) do
					helpers.assert_eq(session.writer.emit(code, value), true, "key " .. code)
					keys[#keys + 1] = "1:" .. code .. ":" .. value
				end
			end
			helpers.assert_eq(session.writer.has_pointer(), false, "keys need no pointer device")
			for _, code in ipairs(POINTER_CODES) do
				helpers.assert_eq(session.writer.emit(code, 1), true, "button " .. code)
				buttons[#buttons + 1] = "1:" .. code .. ":1"
			end
			helpers.assert_eq(trace(session.devices[1]), table.concat(keys, " "))
			helpers.assert_eq(trace(session.devices[2]), table.concat(buttons, " "))
			session.check()
		end)

		helpers.it("sends every relative axis to the pointer, over the whole 32-bit range", function()
			local session = channel(captured)
			local expected = {}
			for _, axis in ipairs({ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12 }) do
				for _, value in ipairs({ 2147483647, -2147483648, 0 }) do
					helpers.assert_eq(session.writer.emit_relative(axis, value), true, "axis " .. axis)
					expected[#expected + 1] = "2:" .. axis .. ":" .. value
				end
			end
			helpers.assert_eq(trace(session.devices[2]), table.concat(expected, " "))
			helpers.assert_eq(trace(session.devices[1]), "")
		end)

		helpers.it("refuses what no device can carry, before writing", function()
			local session = channel(captured)
			for index, case in ipairs(INVALID_KEYS) do
				helpers.assert_eq(session.writer.emit(case[1], case[2]), false, "key case " .. index)
				helpers.assert_eq(session.log.take(), captured and "" or "error", "key case " .. index)
			end
			for index, case in ipairs(INVALID_MOVEMENTS) do
				helpers.assert_eq(session.writer.emit_relative(case[1], case[2]), false, "movement case " .. index)
				helpers.assert_eq(session.log.take(), captured and "" or "error", "movement case " .. index)
			end
			helpers.assert_eq(#session.devices, 1)
			helpers.assert_eq(trace(session.devices[1]), "")
			helpers.assert_eq(session.writer.has_output_debt(), false)
			helpers.assert_eq(session.writer.emit(30, 1), true, "the channel is still usable")
		end)
	end)
end

helpers.describe("uinput_writer: events of a closed channel", function()
	helpers.it("are refused and reported", function()
		local session = Channel.new()
		helpers.assert_eq(session.writer.emit(30, 1), false)
		helpers.assert_eq(session.log.take(), "error")
		helpers.assert_eq(session.writer.emit_relative(0, 1), false)
		helpers.assert_eq(session.log.take(), "error")
		helpers.assert_eq(session.writer.emit_owned({}, 30, 1), false)
		helpers.assert_eq(session.writer.close_owned({}), false)
		helpers.assert_eq(session.opened, 0)
		session.check()
	end)
end)




-- ============================================
-- ============================================
-- ======= 2/ Lost acknowledgements ===========
-- ============================================
-- ============================================

local LOSSES = {
	{ "refused", function() return false end },
	{ "answered by a truthy value", function() return 1 end },
	{ "raised", function() error("write refused") end },
}

--- Loses the acknowledgement of one of the two writes of a key.
local function lose(captured, loss, nth)
	local session = channel(captured)
	session.on("write", loss[2], nth)
	helpers.assert_eq(session.writer.emit(30, 1), false, "write " .. nth .. " " .. loss[1])
	helpers.assert_eq(#session.devices[1].frames, nth, "nothing follows a lost write")
	helpers.assert_eq(session.log.take(), captured and "error" or "warn")
	helpers.assert_eq(session.writer.emit(31, 1), false, "a later event could publish the lost one")
	helpers.assert_eq(session.writer.emit_relative(0, 1), false)
	helpers.assert_eq(#session.devices[1].frames, nth)
	helpers.assert_eq(session.log.take(), "", "the loss is reported once")
	return session
end

helpers.describe("uinput_writer: a lost acknowledgement", function()
	for _, loss in ipairs(LOSSES) do
		helpers.it("stops an ordinary channel until it is recreated when " .. loss[1], function()
			for nth = 1, 2 do
				local session = lose(false, loss, nth)
				helpers.assert_eq(session.writer.has_output_debt(), false)
				helpers.assert_eq(session.writer.open(), false, "an unusable channel is not ready")
				helpers.assert_eq(session.writer.close(), true)
				helpers.assert_eq(session.writer.open(), true)
				helpers.assert_eq(session.writer.emit(30, 1), true)
				helpers.assert_eq(Channel.trace(session.devices[2]), "1:30:1")
			end
		end)

		helpers.it("puts a captured channel in debt until it is retired when " .. loss[1], function()
			for nth = 1, 2 do
				local session = lose(true, loss, nth)
				helpers.assert_eq(session.writer.has_output_debt(), true)
				helpers.assert_eq(session.writer.capture_output(), nil)
				helpers.assert_eq(session.writer.close(), false, "the ordinary close does not hide a debt")
			end
		end)

		helpers.it("puts a captured channel in debt when a movement is " .. loss[1], function()
			local session = channel(true)
			session.on("write", loss[2], 2)
			helpers.assert_eq(session.writer.emit_relative(0, 1), false)
			helpers.assert_eq(session.log.take(), "success error")
			helpers.assert_eq(session.writer.has_output_debt(), true)
			helpers.assert_eq(session.writer.emit(30, 1), false)
			helpers.assert_eq(trace(session.devices[1]), "")
		end)
	end

	helpers.it("does not count a button as held when its press was lost", function()
		local session = channel(true)
		session.on("write", function() return false end, 2)
		helpers.assert_eq(session.writer.emit(0x110, 1), false)
		helpers.assert_eq(session.writer.release_pointer(), true, "nothing acknowledged holds the pointer")
	end)
end)
