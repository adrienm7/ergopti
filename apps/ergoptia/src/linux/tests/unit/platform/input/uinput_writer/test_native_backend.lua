--- tests/unit/platform/input/uinput_writer/test_native_backend.lua

--- ==============================================================================
--- MODULE: uinput Writer Native Backend
--- DESCRIPTION:
--- The backend bound to the real system calls: what it asks libc for, how it
--- reads each answer, and that a runtime without them leaves the channel closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")
local Kernel = require("tests.support.platform.uinput_writer_kernel")

--- Runs a body while the Writer finds the modelled library.
local function over(kernel, body) return Channel.with_modules({ ffi = kernel.ffi }, body) end

--- Makes one libc symbol answer a value.
local function answer(kernel, symbol, value) kernel.ffi.C[symbol] = function() return value end end

helpers.describe("uinput_writer: the native backend", function()
	helpers.it("binds once asked, without touching the node", function()
		local kernel = Kernel.new()
		local writer, log = Channel.load()
		helpers.assert_eq(over(kernel, writer.use_ffi_backend), true)
		helpers.assert_eq(log.take(), "debug")
		helpers.assert_eq(#kernel.calls, 0)
		helpers.assert_eq(writer.open(), true, "the bound library is kept")
		helpers.assert_eq(writer.emit(30, 1), true)
		helpers.assert_eq(writer.close(), true)
		local device = kernel.devices[1]
		helpers.assert_eq(device.flags, 0x80801)
		helpers.assert_eq(#device.requests, 612, "every request reached the kernel in the type it reads")
		helpers.assert_eq(device.frames, { writer.encode_event(1, 30, 1), writer.encode_event(0, 0, 0) })
		helpers.assert_eq(device.closed, 1)
		kernel.check()
	end)

	helpers.it("binds by itself at the first open or probe", function()
		local kernel = Kernel.new()
		local writer = Channel.load()
		helpers.assert_eq(over(kernel, writer.open), true)
		helpers.assert_eq(#kernel.devices, 1)

		writer = Channel.load()
		local access = { readable = function() return true end }
		helpers.assert_eq(Channel.with_modules({ ffi = Kernel.new().ffi, ["platform.input.device_access"] = access },
			writer.is_available), true)
		helpers.assert_eq(writer.is_open(), false)
	end)

	for name, library in pairs({ ["no library"] = false, ["a library that is not a table"] = "ffi" }) do
		helpers.it("stays closed with " .. name, function()
			Channel.with_modules({ ffi = library }, function()
				local writer, log = Channel.load()
				helpers.assert_eq(writer.use_ffi_backend(), false)
				helpers.assert_eq(log.take(), "")
				helpers.assert_eq(writer.open(), false)
				helpers.assert_eq(log.take(), "start error")
				helpers.assert_eq(writer.is_open(), false)
				helpers.assert_eq(writer.has_output_debt(), false)
				helpers.assert_eq(writer._set_backend({}), nil, "and free for another backend")
			end)
		end)
	end

	helpers.it("accepts symbols declared before it, and no other declaration failure", function()
		local kernel = Kernel.new()
		local writer = Channel.load()
		helpers.assert_eq(over(kernel, writer.use_ffi_backend), true)
		kernel.refuse_declarations = "attempt to redefine 'open' at line 1"
		helpers.assert_eq(over(kernel, Channel.load().use_ffi_backend), true)
		kernel.refuse_declarations = "declaration specifier expected"
		helpers.assert_eq(over(kernel, Channel.load().use_ffi_backend), false)
	end)
end)

helpers.describe("uinput_writer: what libc answers", function()
	helpers.it("refuses a negative descriptor and accepts descriptor 0", function()
		for descriptor, opened in pairs({ [-1] = false, [0] = true }) do
			local kernel = Kernel.new()
			local writer = Channel.load()
			over(kernel, writer.use_ffi_backend)
			writer._reset_backend()
			answer(kernel, "open", descriptor)
			answer(kernel, "ioctl", 0)
			answer(kernel, "close", 0)
			helpers.assert_eq(over(kernel, writer.open), opened, "descriptor " .. descriptor)
			helpers.assert_eq(writer.is_open(), opened)
		end
	end)

	for _, case in ipairs({ { "ioctl", -1, false }, { "ioctl", 0, true }, { "ioctl", 3, true } }) do
		helpers.it("reads " .. case[2] .. " from ioctl as " .. (case[3] and "success" or "refusal"), function()
			local kernel = Kernel.new()
			kernel.at(2, function() return case[2] end)
			local writer = Channel.load()
			helpers.assert_eq(over(kernel, writer.open), case[3])
			helpers.assert_eq(kernel.devices[1].closed, case[3] and 0 or 1)
		end)
	end

	helpers.it("reads anything but the whole frame as a lost write", function()
		for _, written in ipairs({ -1, 0, 23, 25 }) do
			local session = Kernel.session()
			session.kernel.at(1, function() return written end)
			helpers.assert_eq(session.writer.emit(30, 1), false, written .. " bytes")
			helpers.assert_eq(session.writer.has_output_debt(), true)
		end
	end)

	helpers.it("reads anything but 0 from close as a lost acknowledgement", function()
		for _, answer in ipairs({ -1, 1 }) do
			local session = Kernel.session()
			session.kernel.at(2, function() return answer end)
			helpers.assert_eq(session.writer.close(), false)
			helpers.assert_eq(session.writer.has_output_debt(), true)
		end
	end)
end)
