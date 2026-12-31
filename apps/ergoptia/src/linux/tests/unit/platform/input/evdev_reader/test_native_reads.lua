--- tests/unit/platform/input/evdev_reader/test_native_reads.lua

--- ==============================================================================
--- MODULE: evdev Reader, native reads
--- DESCRIPTION:
--- What the reader makes of each answer of open(2), read(2), ioctl(2) and
--- close(2), over a modelled kernel: which one is an event, which one is "not
--- yet", and which one retires the descriptor.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local PATH = "/dev/input/event3"

--- Runs a case over one keyboard.
--- @param queue string[]|nil Events waiting on it.
--- @param body function Called with (reader, kernel, device).
local function with_keyboard(queue, body)
	local device = { queue = queue or {}, number = 3331 }
	Kernel.with_reader({ [PATH] = device }, function(reader, kernel) body(reader, kernel, device) end)
end

--- How many calls of one symbol the kernel saw.
local function calls_of(kernel, name)
	local count = 0
	for _, call in ipairs(kernel.calls) do if call.name == name then count = count + 1 end end
	return count
end




-- ===================================
-- ===================================
-- ======= 1/ Binding ================
-- ===================================
-- ===================================

helpers.describe("evdev_reader native binding", function()
	helpers.it("accepts symbols another module declared first, and no other declaration error", function()
		for _, case in ipairs({
			{ error = "attempt to redefine 'open' at line 2", bound = true },
			{ error = "redefinition of 'open'", bound = true },
			{ error = "declaration specifier expected near 'int'", bound = false },
		}) do
			with_keyboard(nil, function(reader, kernel)
				require("platform.input.event").native_size()
				assert(require("ffi")).cdef("int open(); int close(); int ioctl(); long read(); long write(); int poll(); struct pollfd {")
				kernel.cdef_error = case.error
				helpers.assert_eq(reader.use_ffi_backend(), case.bound, case.error)
				helpers.assert_eq(reader.open(PATH), case.bound, "a bound reader opens: " .. case.error)
			end)
		end
	end)

	helpers.it("names why no device can be read without a foreign function interface", function()
		with_keyboard(nil, function(reader, kernel)
			Kernel.without_ffi(kernel, function()
				helpers.assert_eq({ reader.is_available("/dev/null") }, { false, "no LuaJIT FFI on this runtime" })
				helpers.assert_eq(reader.use_ffi_backend(), false)
				helpers.assert_eq(kernel.log[#kernel.log].level, "debug", "the missing binding is written to the log")
				Kernel.take_levels(kernel)
				helpers.assert_eq(reader.open(PATH), false)
				helpers.assert_eq(Kernel.take_levels(kernel), { "debug", "error" }, "an open nothing can serve is an error")
			end)
			helpers.assert_eq(reader.open(PATH), true, "a failed binding is not final")
		end)
	end)

	helpers.it("binds nothing when building the binding raises, even a table", function()
		with_keyboard(nil, function(reader, kernel)
			kernel.new_error = { reason = "not enough memory" }
			helpers.assert_eq(reader.use_ffi_backend(), false)
			kernel.new_error = nil
			helpers.assert_nil(reader._set_backend({ open = function() return 4 end }), "the reservation is released")
			helpers.assert_eq(reader.open("/custom"), true)
		end)
	end)

	helpers.it("binds itself on the first open and signs its log lines", function()
		with_keyboard(nil, function(reader, kernel)
			helpers.assert_eq(reader.open(PATH), true)
			helpers.assert_eq(Kernel.take_levels(kernel), { "debug", "success" }, "the binding, then the device")
			reader.grab(); reader.ungrab(); reader.close()
			for _, line in ipairs(kernel.log) do helpers.assert_eq(line.tag, "platform.input.evdev_reader") end
			helpers.assert_eq(Kernel.take_levels(kernel), { "success", "done", "info" }, "grab, release and close")
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 2/ Open And Grab ==========
-- ===================================
-- ===================================

helpers.describe("evdev_reader native open and grab", function()
	helpers.it("holds descriptor zero like any other", function()
		with_keyboard(nil, function(reader, kernel, device)
			Kernel.hold(reader, PATH)
			helpers.assert_eq(kernel.files[0].flags, 0x80800, "read-only, non-blocking, close-on-exec")
			helpers.assert_eq(device.holder, 0, "the kernel gave this descriptor the grab")
			helpers.assert_eq(reader.ungrab(), true)
			helpers.assert_nil(device.holder, "and took it back")
			helpers.assert_eq(reader.close(), true)
			helpers.assert_nil(kernel.files[0], "the descriptor is closed")
		end)
	end)

	helpers.it("passes on the reason of a refused open", function()
		with_keyboard(nil, function(reader, kernel)
			helpers.assert_eq({ reader.open("/dev/input/event9") }, { false, "open failed" })
			local line = kernel.log[#kernel.log]
			helpers.assert_eq(line.level, "error")
			helpers.assert_contains(line.text, "open failed", "the log names the reason")
			helpers.assert_contains(line.text, "/dev/input/event9", "and the device")
			helpers.assert_eq(reader.open(PATH), true, "the refusal releases the reader")
		end)
	end)

	helpers.it("does not hold a device another program has grabbed", function()
		with_keyboard(nil, function(reader, kernel, device)
			device.holder = "another program"
			helpers.assert_eq(reader.open(PATH), true)
			Kernel.take_levels(kernel)
			helpers.assert_eq(reader.grab(), false)
			helpers.assert_eq(reader.is_grabbed(), false)
			helpers.assert_eq(Kernel.take_levels(kernel), { "error" })
			device.holder = nil
			helpers.assert_eq(reader.grab(), true, "a later try is still possible")
		end)
	end)

	helpers.it("keeps believing in a grab the kernel did not release", function()
		with_keyboard(nil, function(reader, kernel, device)
			Kernel.hold(reader, PATH)
			Kernel.take_levels(kernel)
			kernel.faults.ioctl = function() return -1, Kernel.ERRNO.EINVAL end
			helpers.assert_eq(reader.ungrab(), false)
			helpers.assert_eq(Kernel.take_levels(kernel), { "warn" })
			helpers.assert_eq(reader.is_grabbed(), true)
			kernel.faults.ioctl = nil
			helpers.assert_eq(reader.ungrab(), true, "the release can be tried again")
			helpers.assert_nil(device.holder)
			helpers.assert_eq(reader.is_grabbed(), false)
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Read Answers ===========
-- ===================================
-- ===================================

--- Reads once and checks the status, the reason and whether the device survives.
local function check_answer(reader, case)
	local event, status, reason = reader.read_event()
	helpers.assert_eq({ event, status, reason }, { nil, case.status, case.reason }, case.name)
	helpers.assert_eq(reader.is_open(), case.status == "would_block", case.name .. ": the descriptor")
end

helpers.describe("evdev_reader native read answers", function()
	helpers.it("separates an empty queue from a lost device", function()
		for _, case in ipairs({
			{ name = "empty queue", answer = -1, errno = 11, status = "would_block", reason = "EAGAIN" },
			{ name = "interrupted", answer = -1, errno = 4, status = "would_block", reason = "EINTR" },
			{ name = "unplugged", answer = -1, errno = 19, status = "fatal", reason = "read failed (errno=19)" },
			{ name = "not permitted", answer = -1, errno = 1, status = "fatal", reason = "read failed (errno=1)" },
			{ name = "end of file", answer = 0, status = "fatal", reason = "device returned EOF" },
			{ name = "one byte", answer = 1, status = "fatal", reason = "short input_event read (1/24 bytes)" },
			{ name = "torn event", answer = 23, status = "fatal", reason = "short input_event read (23/24 bytes)" },
			{ name = "no number", answer = "nothing", status = "fatal", reason = "read returned no result" },
		}) do
			with_keyboard(nil, function(reader, kernel)
				Kernel.hold(reader, PATH)
				kernel.faults.read = function() return case.answer, case.errno end
				check_answer(reader, case)
			end)
		end
	end)

	helpers.it("closes the descriptor of an unplugged keyboard, so nothing polls it again", function()
		with_keyboard({ Kernel.event(1, 30, 1) }, function(reader, kernel, device)
			Kernel.hold(reader, PATH)
			helpers.assert_eq(reader.read_event().code, 30)
			device.unplugged = true
			check_answer(reader, { name = "unplugged", status = "fatal", reason = "read failed (errno=19)" })
			helpers.assert_eq(calls_of(kernel, "close"), 1)
			helpers.assert_eq({ reader.read_event() }, { nil, "closed", "device is not open" })
			device.unplugged = false
			helpers.assert_eq(reader.open(PATH), true, "the slot takes the device again")
		end)
	end)

	helpers.it("reads every field of an event at full width", function()
		local stamp = 1764612345 * 1000000 + 987654
		with_keyboard({ Kernel.event(3, 0x135, -70000, stamp) }, function(reader)
			helpers.assert_eq(reader.open(PATH), true)
			local event, status, reason = reader.read_event()
			helpers.assert_eq(event, { type = 3, code = 0x135, value = -70000, seconds = 1764612345,
				microseconds = 987654, timestamp_us = stamp })
			helpers.assert_eq({ status, reason }, { "event" })
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 4/ Close Debt =============
-- ===================================
-- ===================================

helpers.describe("evdev_reader native close debt", function()
	helpers.it("never retries a close the kernel did not acknowledge", function()
		with_keyboard(nil, function(reader, kernel)
			Kernel.hold(reader, PATH)
			helpers.assert_eq(reader.has_native_origin_debt(), false)
			Kernel.take_levels(kernel)
			kernel.faults.close = function() return -1, 5 end
			helpers.assert_eq({ reader.close() }, { false, "close failed (errno=5)" })
			helpers.assert_eq(kernel.log[#kernel.log].level, "error")
			helpers.assert_eq({ reader.is_open(), reader.is_grabbed(), reader.device_path() }, { false, false })
			kernel.faults.close = nil
			helpers.assert_eq({ reader.close() }, { false, "close failed (errno=5)" }, "the debt stays")
			helpers.assert_eq(calls_of(kernel, "close"), 1, "its number may already name another file")
			helpers.assert_eq(reader.has_native_origin_debt(), true)
		end)
	end)

	helpers.it("stops every operation that would take a new descriptor", function()
		local devices = { [PATH] = {}, ["/dev/input/event4"] = {}, ["/dev/input/event5"] = {} }
		Kernel.with_reader(devices, function(reader, kernel)
			Kernel.hold(reader, PATH, "lost")
			helpers.assert_eq(reader.open("/dev/input/event4", "other"), true)
			kernel.faults.close = function() return -1, 5 end
			helpers.assert_eq(reader.close("lost"), false)
			kernel.faults.close = nil
			local before = #kernel.calls
			for name, refused in pairs({
				open = { reader.open("/dev/input/event5", "new") }, grab = { reader.grab("other") },
				bind = { reader.use_ffi_backend() }, replace = { reader._set_backend({}) },
				reset = { reader._reset_backend() },
			}) do helpers.assert_eq(refused, { false }, name .. " is refused") end
			helpers.assert_nil(reader.wait_any_readable(0), "the wait is refused")
			helpers.assert_eq({ reader.event_capabilities("other") }, { nil, "capability query is unavailable" })
			helpers.assert_eq(#kernel.calls, before, "and none of them reached the kernel")
			helpers.assert_eq(reader.close("other"), true, "a healthy device can still be closed")
		end)
	end)
end)
