--- tests/unit/platform/input/uinput_writer/test_output_capture.lua

--- ==============================================================================
--- MODULE: uinput Writer Output Capture
--- DESCRIPTION:
--- Who may own the channel: only a freshly opened device, with a real descriptor,
--- literal acknowledgements and the very functions that opened it. A captured
--- output is current only while each of those is still in place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")

local PORTS = { "open", "ioctl", "write", "close" }

--- A replacement port that would accept everything.
local function impostor() return true end




-- ============================================
-- ============================================
-- ======= 1/ Admission to the capture ========
-- ============================================
-- ============================================

helpers.describe("uinput_writer: what may be captured", function()
	for _, case in ipairs({ { 0, true }, { 2147483647, true }, { 2147483648, false }, { -1, false }, { 1.5, false },
		{ "7", false } }) do
		helpers.it((case[2] and "captures" or "refuses") .. " a channel on descriptor " .. tostring(case[1]), function()
			local session = Channel.new()
			session.next_fd = case[1]
			helpers.assert_eq(session.writer.open(), true)
			helpers.assert_eq(session.writer.capture_output() ~= nil, case[2])
			helpers.assert_eq(session.writer.close(), true)
			session.check()
		end)
	end

	helpers.it("refuses a device of which one request was only truthy", function()
		local session = Channel.new()
		session.on("ioctl", function() return 1 end, 9)
		helpers.assert_eq(session.writer.open(), true, "an ordinary channel still opens")
		helpers.assert_eq(session.writer.capture_output(), nil)
		helpers.assert_eq(session.writer.close(), true)
		session.own()
	end)

	helpers.it("refuses a channel that is closed, or that already sent a movement", function()
		local session = Channel.new()
		helpers.assert_eq(session.writer.capture_output(), nil)
		helpers.assert_eq(session.writer.output_current({}), false, "nothing is captured yet")
		session.open()
		helpers.assert_eq(session.writer.emit_relative(0, 1), true)
		helpers.assert_eq(session.writer.capture_output(), nil)
	end)

	for _, port in ipairs(PORTS) do
		helpers.it("refuses a channel whose " .. port .. " changed since it opened", function()
			local session = Channel.new()
			session.open()
			local original = session.backend[port]
			session.backend[port] = impostor
			helpers.assert_eq(session.writer.capture_output(), nil)
			session.backend[port] = original
			helpers.assert_type(session.writer.capture_output(), "table")
		end)

		helpers.it("gives up a keyboard whose " .. port .. " changes while it opens", function()
			for request, operation in pairs({ [0] = "open", [5] = "ioctl" }) do
				local session = Channel.new()
				session.on(operation, function(default)
					session.backend[port] = impostor
					return default
				end, math.max(request, 1))
				helpers.assert_eq(session.writer.open(), false, "changed during " .. operation)
				helpers.assert_eq(#session.devices[1].requests, request, "nothing is asked after the change")
				helpers.assert_eq(session.devices[1].closed, 1, "the original close retires it")
				helpers.assert_eq(session.writer.has_output_debt(), false)
			end
		end)
	end

	for _, port in ipairs({ "ioctl", "write", "close" }) do
		helpers.it("refuses a " .. port .. " that is not a function", function()
			local session = Channel.new()
			local original = session.backend[port]
			session.backend[port] = setmetatable({}, { __call = function(_, ...) return original(...) end })
			session.open()
			helpers.assert_eq(session.writer.capture_output(), nil)
			helpers.assert_eq(session.writer.close(), true, "an uncaptured channel still works")
		end)
	end
end)

helpers.describe("uinput_writer: what may be captured, part 2", function()
	helpers.it("counts each opened device as a new generation", function()
		local session = Channel.new()
		local function unavailable() return { session.writer.unavailable_for_output() } end
		helpers.assert_eq(unavailable(), { true, 0 })
		local first = session.own()
		helpers.assert_eq(session.writer.output_view(first),
			{ generation = 1, write_epoch = 0, down = {}, roster_known = true })
		helpers.assert_eq(unavailable(), { false, 1 })
		helpers.assert_eq(session.writer.close_owned(first), true)
		helpers.assert_eq(unavailable(), { true, 1 })
		helpers.assert_eq(session.writer.output_view(session.own()).generation, 2)
	end)

	helpers.it("answers the same capability and the original observer factory every time", function()
		local session = Channel.new()
		local original = session.writer.capture_output_observer
		session.open()
		local capability, factory = session.writer.capture_output()
		helpers.assert_true(rawequal(factory, original))
		session.writer.capture_output_observer = impostor
		local again, same = session.writer.capture_output()
		helpers.assert_true(rawequal(again, capability) and rawequal(same, original))
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Losing the captured ports =======
-- ============================================
-- ============================================

helpers.describe("uinput_writer: a captured output whose ports change", function()
	for _, port in ipairs({ "ioctl", "write", "close" }) do
		helpers.it("stops being current while its " .. port .. " is replaced", function()
			local session = Channel.new()
			local capability, keyboard = session.own()
			local writer, original = session.writer, session.backend[port]
			session.log.take()
			session.backend[port] = impostor
			helpers.assert_eq(writer.output_current(capability), false)
			helpers.assert_eq(writer.output_view(capability), nil)
			helpers.assert_eq(writer.has_output_debt(), true)
			helpers.assert_eq(writer.capture_output(), nil)
			helpers.assert_eq(writer.acquire_transaction(capability), nil)
			helpers.assert_eq(writer.emit_owned(capability, 30, 1), false)
			helpers.assert_eq(writer.emit_relative(0, 1), false)
			helpers.assert_eq(writer.close_owned(capability), false)
			helpers.assert_eq(#keyboard.frames, 0, "a refused call writes nothing")
			helpers.assert_eq(session.log.take(), "", "and is no failure of the device")
			session.backend[port] = original
			helpers.assert_eq(writer.output_current(capability), true)
			helpers.assert_eq(writer.has_output_debt(), false)
			helpers.assert_eq(writer.close_owned(capability), true)
			helpers.assert_eq(writer.has_output_debt(), false)
			session.check()
		end)

		helpers.it("keeps a debt when its " .. port .. " is replaced during a write", function()
			for _, kind in ipairs({ "key", "movement" }) do
				local session = Channel.new()
				local capability = session.own()
				session.log.take()
				session.on("write", function(default)
					session.backend[port] = impostor
					return default
				end, 2)
				local sent
				if kind == "key" then sent = session.writer.emit_owned(capability, 30, 1)
				else sent = session.writer.emit_relative(0, 1) end
				helpers.assert_eq(sent, false, kind)
				helpers.assert_eq(session.writer.has_output_debt(), true)
				helpers.assert_eq(session.log.take(), kind == "key" and "error" or "success error")
			end
		end)

		helpers.it("does not give the descriptor up when its " .. port .. " is replaced during the close", function()
			local session = Channel.new()
			local capability = session.own()
			session.log.take()
			session.on("close", function(default)
				session.backend[port] = impostor
				return default
			end)
			helpers.assert_eq(session.writer.close_owned(capability), false)
			helpers.assert_eq(session.writer.is_open(), true)
			helpers.assert_eq(session.writer.has_output_debt(), true)
			helpers.assert_eq(session.log.take(), "start error")
			session.check()
		end)
	end
end)





-- =============================================
-- =============================================
-- ======= 3/ Retiring a captured output =======
-- =============================================
-- =============================================

--- Retires a captured keyboard and its pointer while one call is refused.
local function retire_refused(operation, nth)
	local session = Channel.new()
	local capability, keyboard = session.own()
	local _, retired = session.writer.capture_output_observer(capability)
	helpers.assert_eq(session.writer.emit_relative(0, 1), true)
	session.log.take()
	session.on(operation, function() return false end, nth)
	helpers.assert_eq(session.writer.close_owned(capability), false)
	helpers.assert_eq(session.writer.has_output_debt(), true)
	helpers.assert_eq({ keyboard.closed, session.devices[2].closed }, { 1, 1 })
	helpers.assert_eq(retired(capability), false, "an unacknowledged retirement is not observed as one")
	helpers.assert_eq(session.writer.close_owned(capability), false)
	helpers.assert_eq({ keyboard.closed, session.devices[2].closed }, { 1, 1 }, "nothing is closed again")
	session.check()
	return session
end

helpers.describe("uinput_writer: retiring a captured output", function()
	helpers.it("needs the four acknowledgements of its two devices", function()
		helpers.assert_eq(retire_refused("ioctl", 1).log.take(), "start error error", "pointer destroy")
		helpers.assert_eq(retire_refused("close", 1).log.take(), "start error error", "pointer close")
		local session = retire_refused("ioctl", 2)
		helpers.assert_eq(session.log.take(), "start success error", "keyboard destroy")
		helpers.assert_eq(session.writer.is_open(), false, "its close was acknowledged")
		session = retire_refused("close", 2)
		helpers.assert_eq(session.log.take(), "start success error", "keyboard close")
		helpers.assert_eq(session.writer.is_open(), true, "its close was not")
	end)

	helpers.it("destroys then closes each device, and frees the channel", function()
		local session = Channel.new()
		local capability, keyboard = session.own()
		helpers.assert_eq(session.writer.emit_relative(0, 1), true)
		session.log.take()
		helpers.assert_eq(session.writer.close(), true, "the ordinary close retires a captured output")
		for _, device in ipairs(session.devices) do
			helpers.assert_eq(device.requests[#device.requests], { 0x5502, 0 })
			helpers.assert_eq(device.closed, 1)
		end
		helpers.assert_eq(session.log.take(), "start success success")
		helpers.assert_eq(session.writer.is_open(), false)
		helpers.assert_eq(session.writer.close_owned(capability), false, "an output is retired once")
		helpers.assert_eq(keyboard.closed, 1)
		session.open()
		session.check()
	end)
end)
