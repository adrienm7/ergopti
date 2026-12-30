--- tests/unit/platform/input/uinput_writer/test_channel_lifecycle.lua

--- ==============================================================================
--- MODULE: uinput Writer Channel Lifecycle
--- DESCRIPTION:
--- Closing, resetting and rebinding the channel: a descriptor is closed exactly
--- once, an unacknowledged retirement stays a debt that admits no other device,
--- and no call made from inside a system call can slip past its owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")

local REFUSALS = {
	{ "false", function() return false end },
	{ "a truthy answer that is not true", function() return 1 end },
	{ "nothing", function() end },
	{ "an error", function() error("the kernel refused") end },
}

--- Opens a keyboard, and its pointer through one mouse report.
local function with_pointer()
	local session = Channel.new()
	session.open()
	helpers.assert_eq(session.writer.emit_relative(0, 1), true)
	session.log.take()
	return session, session.devices[1], session.devices[2]
end




-- ============================================
-- ============================================
-- ======= 1/ Closing =========================
-- ============================================
-- ============================================

helpers.describe("uinput_writer: closing an uncaptured channel", function()
	helpers.it("retires the pointer and the keyboard, each once", function()
		local session, keyboard, pointer = with_pointer()
		helpers.assert_eq(session.writer.close(), true)
		helpers.assert_eq({ keyboard.closed, pointer.closed }, { 1, 1 })
		helpers.assert_eq(session.writer.has_pointer(), false)
		helpers.assert_eq(session.writer.is_open(), false)
		helpers.assert_eq(session.log.take(), "start success success")
		helpers.assert_eq(session.writer.close(), true, "a closed channel is already closed")
		helpers.assert_eq(session.log.take(), "")
		session.check()
	end)

	for _, refusal in ipairs(REFUSALS) do
		for _, operation in ipairs({ "ioctl", "close" }) do
			helpers.it("keeps a debt when the keyboard's " .. operation .. " answers " .. refusal[1], function()
				local session = Channel.new()
				local keyboard = session.open()
				session.log.take()
				session.on(operation, refusal[2])
				helpers.assert_eq(session.writer.close(), false)
				helpers.assert_eq(session.writer.has_output_debt(), true)
				helpers.assert_eq(session.log.take(), "start error")
				helpers.assert_eq(session.writer.is_open(), operation == "close",
					"only an acknowledged close gives the descriptor up")
				helpers.assert_eq(session.writer.close(), false)
				helpers.assert_eq(session.writer._reset_backend(), false)
				helpers.assert_eq(session.writer._set_backend(session.backend), false)
				helpers.assert_eq(session.writer._set_path_for_test("/tmp/other"), false)
				helpers.assert_eq(session.writer.use_ffi_backend(), false)
				helpers.assert_eq(session.writer.unavailable_for_output(), false)
				helpers.assert_eq(keyboard.closed, 1, "a descriptor the kernel may reuse is not closed again")
				session.check()
			end)

			helpers.it("keeps a debt when the pointer's " .. operation .. " answers " .. refusal[1], function()
				local session, keyboard, pointer = with_pointer()
				session.on(operation, refusal[2])
				helpers.assert_eq(session.writer.close(), false)
				helpers.assert_eq(session.writer.has_output_debt(), true)
				helpers.assert_eq({ keyboard.closed, pointer.closed }, { 1, 1 }, "both are still retired once")
				helpers.assert_eq(session.log.take(), "start error error")

				session = with_pointer()
				session.on(operation, refusal[2])
				helpers.assert_eq(session.writer.release_pointer(), false)
				helpers.assert_eq(session.writer.has_pointer(), false, "a refused release is never retried")
				helpers.assert_eq(session.writer.has_output_debt(), true)
				helpers.assert_eq(session.log.take(), "error")
				helpers.assert_eq(session.writer.emit(30, 1), false, "a channel in debt sends no key")
				helpers.assert_eq(session.writer.emit_relative(0, 1), false, "nor any movement")
				helpers.assert_eq(session.opened, 2)
				session.check()
			end)
		end
	end
end)





-- ============================================
-- ============================================
-- ======= 2/ Calls made from a syscall =======
-- ============================================
-- ============================================

--- Every public call that must be refused while a system call is running.
local function assert_reserved(session, message)
	local writer = session.writer
	helpers.assert_eq(writer.open(), false, message .. ": open")
	helpers.assert_eq(writer.close(), false, message .. ": close")
	helpers.assert_eq(writer.emit(30, 1), false, message .. ": emit")
	helpers.assert_eq(writer.emit_relative(0, 1), false, message .. ": emit_relative")
	helpers.assert_eq(writer.capture_output(), nil, message .. ": capture_output")
	helpers.assert_eq(writer.use_ffi_backend(), false, message .. ": use_ffi_backend")
	helpers.assert_eq(writer._set_backend(nil), false, message .. ": _set_backend")
	helpers.assert_eq(writer._reset_backend(), false, message .. ": _reset_backend")
	helpers.assert_eq(writer._set_path_for_test("/tmp/other"), false, message .. ": _set_path_for_test")
	helpers.assert_eq(writer.unavailable_for_output(), false, message .. ": unavailable_for_output")
	if writer.has_pointer() then helpers.assert_eq(writer.release_pointer(), false, message .. ": release_pointer") end
end

--- Runs one operation while each call it makes tries everything else.
local function reserved_during(session, message, operations, body, capability)
	local entered, failure = 0, nil
	for _, operation in ipairs(operations) do
		session.always(operation, function(default)
			entered = entered + 1
			-- The Writer protects its calls: a failure in here would be swallowed.
			local held, detail = pcall(function()
				assert_reserved(session, message .. " during " .. operation)
				if not capability then return end
				helpers.assert_eq(session.writer.close_owned(capability), false, message .. ": close_owned")
				helpers.assert_eq(session.writer.emit_owned(capability, 31, 1), false, message .. ": emit_owned")
			end)
			if not held then failure = failure or detail end
			return default
		end)
	end
	helpers.assert_eq(body(), true, message)
	assert(not failure, failure)
	for _, operation in ipairs(operations) do session.always(operation, nil) end
	helpers.assert_true(entered >= #operations, message .. " made no call")
	session.check()
end

helpers.describe("uinput_writer: calls made from inside a system call", function()
	helpers.it("owns the channel for the whole of each operation, and gives it back", function()
		local session = Channel.new()
		local writer = session.writer
		reserved_during(session, "opening", { "open", "ioctl" }, writer.open)
		reserved_during(session, "a key", { "write" }, function() return writer.emit(30, 1) end)
		reserved_during(session, "a first movement", { "open", "ioctl", "write" },
			function() return writer.emit_relative(0, 1) end)
		reserved_during(session, "a button", { "write" }, function() return writer.emit(0x110, 1) end)
		reserved_during(session, "releasing the pointer", { "ioctl", "close" }, writer.release_pointer)
		helpers.assert_eq(writer.emit_relative(0, 1), true)
		reserved_during(session, "closing", { "ioctl", "close" }, writer.close)
		helpers.assert_eq(session.opened, 3, "only the outer calls opened a device")
		helpers.assert_eq(Channel.trace(session.devices[1]), "1:30:1")
		helpers.assert_eq(Channel.trace(session.devices[2]), "2:0:1 1:272:1")
	end)

	helpers.it("owns a captured channel for the whole of each operation", function()
		local session = Channel.new()
		local writer = session.writer
		local capability = session.own()
		reserved_during(session, "an owned movement", { "write" },
			function() return writer.emit_relative(0, 1) end, capability)
		reserved_during(session, "an owned key", { "write" },
			function() return writer.emit_owned(capability, 30, 1) end, capability)
		helpers.assert_eq(writer.emit_owned(capability, 30, 0), true)
		reserved_during(session, "retiring", { "ioctl", "close" },
			function() return writer.close_owned(capability) end, capability)
		helpers.assert_eq(writer.open(), true, "the channel is free again")
		session.check()
	end)

	helpers.it("owns the channel while a reset closes its descriptors", function()
		local session, keyboard, pointer = with_pointer()
		reserved_during(session, "resetting", { "close" }, function() return session.writer._reset_backend() == nil end)
		helpers.assert_eq({ keyboard.closed, pointer.closed }, { 1, 1 })
		session.writer._set_backend(session.backend)
		session.open()
	end)
end)




-- ============================================
-- ============================================
-- ======= 3/ Backend and path seams ==========
-- ============================================
-- ============================================

helpers.describe("uinput_writer: binding and dropping a backend", function()
	helpers.it("drops both descriptors and the backend, whatever their close answers", function()
		local session, keyboard, pointer = with_pointer()
		session.always("close", function() error("close refused") end)
		helpers.assert_eq(session.writer._reset_backend(), nil)
		helpers.assert_eq({ keyboard.closed, pointer.closed }, { 1, 1 })
		helpers.assert_eq(session.log.take(), "debug")
		helpers.assert_eq(session.writer.is_open(), false)
		helpers.assert_eq(session.writer.has_pointer(), false)
		Channel.with_modules({ ffi = false }, function()
			helpers.assert_eq(session.writer.open(), false, "the dropped backend is not used again")
		end)
		helpers.assert_eq(session.opened, 2)
		helpers.assert_eq(session.writer._reset_backend(), nil, "a reset of nothing is accepted")
		session.check()
	end)

	helpers.it("closes nothing when no device was opened", function()
		local session = Channel.new()
		helpers.assert_eq(session.writer._reset_backend(), nil)
		session.check()
	end)

	helpers.it("retires a captured output, and refuses the reset when it cannot", function()
		local session = Channel.new()
		local _, keyboard = session.own()
		helpers.assert_eq(session.writer._reset_backend(), nil)
		helpers.assert_eq(keyboard.requests[#keyboard.requests], { 0x5502, 0 }, "a captured keyboard is destroyed")
		helpers.assert_eq(keyboard.closed, 1)

		session = Channel.new()
		session.own()
		session.log.take()
		session.on("close", function() return false end)
		helpers.assert_eq(session.writer._reset_backend(), false)
		helpers.assert_eq(session.log.take(), "start error", "and the backend is kept")
		session.check()
	end)

	helpers.it("binds a table or nothing, and only while the channel is free", function()
		local session = Channel.new()
		local writer = session.writer
		helpers.assert_eq(writer._set_backend("uinput"), false)
		session.open()
		helpers.assert_eq(writer._set_backend({}), false, "an open device keeps its backend")
		helpers.assert_eq(writer.use_ffi_backend(), false)
		helpers.assert_eq(writer.close(), true)
		session.own()
		helpers.assert_eq(writer._set_backend({}), false, "a captured one too")
		helpers.assert_eq(writer.use_ffi_backend(), false)
		helpers.assert_eq(writer.close(), true)
		session.log.take()
		helpers.assert_eq(writer._set_backend(session.backend), nil)
		helpers.assert_eq(session.log.rows[1].args, { "custom" })
		helpers.assert_eq(writer._set_backend(nil), nil)
		helpers.assert_eq(session.log.rows[2].args, { "none" })
		Channel.with_modules({ ffi = false }, function()
			helpers.assert_eq(writer.open(), false, "without a backend nothing opens")
		end)
		session.check()
	end)
end)

helpers.describe("uinput_writer: the probed node", function()
	helpers.it("is available when it is readable, or present but unreadable", function()
		local session = Channel.new()
		local probed, answer = {}, nil
		local access = { readable = function(path)
			probed[#probed + 1] = path
			if answer then return false, answer end
			return true
		end }
		Channel.with_modules({ ["platform.input.device_access"] = access, ffi = false }, function()
			local writer = session.writer
			helpers.assert_eq(writer.is_available(), true)
			answer = "EACCES"
			helpers.assert_eq(writer.is_available(), true, "a write-only node is judged by open()")
			helpers.assert_eq(session.log.take(), "")
			answer = "ENOENT"
			helpers.assert_eq(writer.is_available(), false)
			helpers.assert_eq(session.log.take(), "debug", "the absence is recorded")
			writer._set_path_for_test("/tmp/node")
			writer.is_available()
			writer._set_path_for_test(nil)
			writer.is_available()
			helpers.assert_eq(probed, { "/dev/uinput", "/dev/uinput", "/dev/uinput", "/tmp/node", "/dev/uinput" })
			writer._set_backend(nil)
			helpers.assert_eq(writer.is_available(), false, "no backend, no channel")
			helpers.assert_eq(#probed, 5, "and nothing to probe")
		end)
		helpers.assert_eq(session.opened, 0)
	end)

	helpers.it("does not move under a captured output", function()
		local session = Channel.new()
		session.own()
		helpers.assert_eq(session.writer._set_path_for_test("/tmp/other"), false)
		helpers.assert_eq(session.writer.close(), true)
		helpers.assert_eq(session.open().path, "/dev/uinput")
	end)
end)
