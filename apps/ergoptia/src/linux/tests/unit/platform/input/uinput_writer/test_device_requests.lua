--- tests/unit/platform/input/uinput_writer/test_device_requests.lua

--- ==============================================================================
--- MODULE: uinput Writer Device Requests
--- DESCRIPTION:
--- What the kernel is asked for when the virtual keyboard and the virtual
--- pointer are created: the exact requests, in literal numbers from
--- linux/uinput.h, and what happens when any one of them is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")

local SET_EVBIT, SET_KEYBIT, SET_RELBIT = 0x40045564, 0x40045565, 0x40045566
local DEV_SETUP, DEV_CREATE, DEV_DESTROY = 0x405C5503, 0x5501, 0x5502
local AXES = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12 }

--- The setup struct of a device, byte by byte.
local function setup(name, product)
	return "\6\0\1\0" .. string.char(product) .. "\0\1\0" .. name .. ("\0"):rep(80 - #name) .. "\0\0\0\0"
end

--- Every request that creates the keyboard, in order.
local function keyboard_requests()
	local rows = { { SET_EVBIT, 1 } }
	for code = 1, 0xff do rows[#rows + 1] = { SET_KEYBIT, code } end
	for code = 0x160, 0x2bf do rows[#rows + 1] = { SET_KEYBIT, code } end
	rows[#rows + 1] = { SET_EVBIT, 0 }
	rows[#rows + 1] = { DEV_SETUP, setup("Ergopti Virtual Keyboard", 1) }
	rows[#rows + 1] = { DEV_CREATE, 0 }
	return rows
end

--- Every request that creates the pointer, in order.
local function pointer_requests()
	local rows = { { SET_EVBIT, 1 } }
	for code = 0x100, 0x117 do rows[#rows + 1] = { SET_KEYBIT, code } end
	rows[#rows + 1] = { SET_EVBIT, 2 }
	for _, axis in ipairs(AXES) do rows[#rows + 1] = { SET_RELBIT, axis } end
	rows[#rows + 1] = { SET_EVBIT, 0 }
	rows[#rows + 1] = { DEV_SETUP, setup("Ergopti Virtual Pointer", 2) }
	rows[#rows + 1] = { DEV_CREATE, 0 }
	return rows
end

--- One comparable line per request.
local function lines(requests)
	local rows = {}
	for index, request in ipairs(requests) do rows[index] = ("%x %q"):format(request[1], tostring(request[2])) end
	return table.concat(rows, "\n")
end




-- ============================================
-- ============================================
-- ======= 1/ Exact creation requests =========
-- ============================================
-- ============================================

helpers.describe("uinput_writer: creation requests", function()
	helpers.it("creates a keyboard of every key and no button, then destroys it", function()
		local session = Channel.new()
		helpers.assert_eq(session.writer.is_open(), false, "nothing is open before open()")
		local device = session.open()
		helpers.assert_eq(session.log.take(), "start success", "a creation is one paired lifecycle")
		helpers.assert_eq(lines(device.requests), lines(keyboard_requests()))
		helpers.assert_eq(session.writer.is_open(), true)
		helpers.assert_eq(session.writer.open(), true, "an open channel stays ready")
		helpers.assert_eq(session.opened, 1, "and is not opened twice")
		device.requests = {}
		helpers.assert_eq(session.writer.close(), true)
		helpers.assert_eq(lines(device.requests), lines({ { DEV_DESTROY, 0 } }))
		helpers.assert_eq(device.closed, 1)
		helpers.assert_eq(session.log.take(), "start success", "a retirement is one paired lifecycle")
		session.check()
	end)

	helpers.it("creates the pointer at the first mouse report, then destroys it on release", function()
		local session = Channel.new()
		session.open()
		session.log.take()
		helpers.assert_eq(session.writer.emit_relative(8, 1), true)
		local pointer = session.devices[2]
		helpers.assert_eq(pointer.path, "/dev/uinput")
		helpers.assert_eq(pointer.flags, 0x80801, "write-only, non-blocking and close-on-exec")
		helpers.assert_eq(lines(pointer.requests), lines(pointer_requests()))
		helpers.assert_eq(Channel.trace(pointer), "2:8:1")
		helpers.assert_eq(session.log.take(), "success")
		helpers.assert_eq(session.writer.emit_relative(0, -3), true)
		helpers.assert_eq(#session.devices, 2, "one pointer serves every later report")
		pointer.requests = {}
		helpers.assert_eq(session.writer.release_pointer(), true)
		helpers.assert_eq(lines(pointer.requests), lines({ { DEV_DESTROY, 0 } }))
		helpers.assert_eq(pointer.closed, 1)
		helpers.assert_eq(session.log.take(), "success")
		helpers.assert_eq(session.writer.release_pointer(), true, "an absent pointer is already released")
		helpers.assert_eq(session.log.take(), "")
		session.check()
	end)

	helpers.it("tags every log line with its module", function()
		local session = Channel.new()
		session.open()
		session.writer.close()
		helpers.assert_eq(#session.log.rows, 4)
		for _, row in ipairs(session.log.rows) do helpers.assert_eq(row.tag, "platform.input.uinput_writer") end
	end)

	for _, length in ipairs({ 78, 79, 80, 120 }) do
		helpers.it("keeps the name field NUL-terminated for a name of " .. length .. " bytes", function()
			local name = ("n"):rep(length)
			local writer = Channel.load({ ["platform.input.device_names"] = {
				VIRTUAL_KEYBOARD = name, VIRTUAL_POINTER = "p" .. name } })
			helpers.assert_eq(writer.encode_setup(), setup(name:sub(1, 79), 1))
			helpers.assert_eq(writer.encode_setup(true), setup(("p" .. name):sub(1, 79), 2))
		end)
	end
end)

helpers.describe("uinput_writer: published constants and struct fields", function()
	helpers.it("publishes the kernel's own numbers", function()
		local writer = Channel.load()
		local expected = { EV_SYN = 0, EV_KEY = 1, EV_REL = 2, SYN_REPORT = 0, KEY_CODE_MAX = 0x2ff,
			UI_SET_EVBIT = SET_EVBIT, UI_SET_KEYBIT = SET_KEYBIT, UI_SET_RELBIT = SET_RELBIT,
			UI_DEV_SETUP = DEV_SETUP, UI_DEV_CREATE = DEV_CREATE, UI_DEV_DESTROY = DEV_DESTROY,
			UINPUT_PATH = "/dev/uinput", RELATIVE_AXES = AXES,
			INPUT_EVENT_SIZE = require("platform.input.event").native_size() }
		for name, value in pairs(expected) do helpers.assert_eq(writer[name], value, name) end
	end)

	helpers.it("masks every field to its width and defaults the half of the time left out", function()
		local writer = Channel.load()
		local width = (writer.INPUT_EVENT_SIZE - 8) / 2
		local zero = ("\0"):rep(width)
		local function time(low) return string.char(low) .. ("\0"):rep(width - 1) end
		local cases = {
			{ "type and code keep their low 16 bits", { 0x12345, 0x23456, 0 }, zero .. zero .. "\69\35\86\52\0\0\0\0" },
			{ "a high type byte survives", { 0xC801, 0xC802, 1 }, zero .. zero .. "\1\200\2\200\1\0\0\0" },
			{ "every byte of the value", { 1, 2, 0x12C8D9E8 }, zero .. zero .. "\1\0\2\0\232\217\200\18" },
			{ "the lowest value of each byte", { 1, 2, 0x1000000 }, zero .. zero .. "\1\0\2\0\0\0\0\1" },
			{ "a negative value is two's complement", { 2, 8, -2 }, zero .. zero .. "\2\0\8\0\254\255\255\255" },
			{ "seconds alone", { 1, 30, 1, 5 }, time(5) .. zero .. "\1\0\30\0\1\0\0\0" },
			{ "microseconds alone", { 1, 30, 1, nil, 7 }, zero .. time(7) .. "\1\0\30\0\1\0\0\0" },
		}
		for _, case in ipairs(cases) do
			local arguments = case[2]
			helpers.assert_eq(writer.encode_event(arguments[1], arguments[2], arguments[3], arguments[4], arguments[5]),
				case[3], case[1])
		end
	end)
end)




-- ============================================
-- ============================================
-- ======= 2/ A refusal at every step =========
-- ============================================
-- ============================================

--- Checks that a creation refused at one request stops there and leaves nothing.
local function refuse_keyboard_at(step)
	local session = Channel.new()
	session.on("ioctl", function() return false end, step)
	helpers.assert_eq(session.writer.open(), false, "request " .. step .. " refused")
	local device = session.devices[1]
	helpers.assert_eq(#device.requests, step, "no request follows refused request " .. step)
	helpers.assert_eq(device.closed, 1, "the descriptor of refused request " .. step .. " is closed once")
	helpers.assert_eq(session.writer.is_open(), false)
	helpers.assert_eq(session.writer.has_output_debt(), false, "an acknowledged close leaves no debt")
	helpers.assert_eq(session.log.take(), "start error")
	helpers.assert_eq(session.writer.open(), true, "a clean refusal can be tried again")
	session.check()
end

--- Checks that a pointer refused at one request writes nothing and leaves nothing.
local function refuse_pointer_at(step)
	local session = Channel.new()
	session.open()
	session.log.take()
	session.on("ioctl", function() return 1 end, step)
	helpers.assert_eq(session.writer.emit_relative(0, 1), false, "only a literal true admits request " .. step)
	local pointer = session.devices[2]
	helpers.assert_eq(#pointer.requests, step, "no request follows refused request " .. step)
	helpers.assert_eq(#pointer.frames, 0)
	helpers.assert_eq(pointer.closed, 1)
	helpers.assert_eq(session.writer.has_pointer(), false)
	helpers.assert_eq(session.writer.has_output_debt(), false)
	helpers.assert_eq(session.log.take(), "error warn")
	session.check()
end

helpers.describe("uinput_writer: refused creations", function()
	helpers.it("closes a refused keyboard at the request that failed", function()
		local last = #keyboard_requests()
		for _, step in ipairs({ 1, 2, 255, 256, 257, 607, last - 2, last - 1, last }) do refuse_keyboard_at(step) end
	end)

	helpers.it("closes a refused pointer at the request that failed", function()
		for step = 1, #pointer_requests() do refuse_pointer_at(step) end
	end)

	for _, refusal in ipairs({ "nil", "false" }) do
		helpers.it("asks nothing of a node whose open answers " .. refusal, function()
			local session = Channel.new()
			local function refused() if refusal == "false" then return false end end
			session.always("open", refused)
			helpers.assert_eq(session.writer.open(), false)
			helpers.assert_eq(session.log.take(), "start error")
			helpers.assert_eq(session.writer.is_open(), false)
			session.always("open", nil)
			session.open()
			session.log.take()
			session.on("open", refused)
			helpers.assert_eq(session.writer.emit_relative(0, 1), false, "no pointer, no report")
			helpers.assert_eq(session.writer.has_pointer(), false)
			helpers.assert_eq(session.log.take(), "error warn")
			helpers.assert_eq(#session.devices, 1)
			session.check()
		end)
	end

	for name, close in pairs({ ["a false"] = function() return false end, ["a truthy"] = function() return 1 end,
		["a thrown"] = function() error("close refused") end }) do
		helpers.it("keeps the debt of a refused device after " .. name .. " close", function()
			local session = Channel.new()
			session.on("ioctl", function() return false end, 3)
			session.on("close", close)
			helpers.assert_eq(session.writer.open(), false)
			helpers.assert_eq(session.writer.has_output_debt(), true, "the keyboard's descriptor may still be open")
			helpers.assert_eq(session.writer.open(), false, "no second device over an unknown first")
			helpers.assert_eq(session.opened, 1)

			session = Channel.new()
			session.open()
			session.on("ioctl", function() return false end, 3)
			session.on("close", close)
			helpers.assert_eq(session.writer.emit_relative(0, 1), false)
			helpers.assert_eq(session.writer.has_output_debt(), true, "the pointer's descriptor may still be open")
			helpers.assert_eq(session.writer.emit(30, 1), false, "a channel in debt sends no key")
			helpers.assert_eq(session.devices[1].frames, {})
			session.check()
		end)
	end

	helpers.it("treats a raising node as a refusal", function()
		local session = Channel.new()
		session.on("ioctl", function() error("ioctl refused") end, 4)
		helpers.assert_eq(session.writer.open(), false)
		helpers.assert_eq(session.devices[1].closed, 1)
		helpers.assert_eq(session.log.take(), "start error")
		session.on("open", function() error("open refused") end)
		helpers.assert_eq(session.writer.open(), false)
		helpers.assert_eq(session.log.take(), "start error")
		session.check()
	end)
end)
