--- tests/unit/platform/input/evdev_reader/test_backend_lifecycle.lua

--- ==============================================================================
--- MODULE: evdev Reader, backend and device lifecycle
--- DESCRIPTION:
--- Replacing and resetting the syscall backend, opening and closing over a
--- hand-made one, and what each step tells the caller and the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local PATH = "/dev/input/event3"
local EVENT = Kernel.event(1, 30, 1)

--- A backend whose every port records its call; `answers` overrides one port.
--- @param answers table|nil Replacement ports.
--- @return table backend, table calls
local function recording_backend(answers)
	local calls, backend = {}, {}
	local defaults = {
		open = function(path) return "handle of " .. path end,
		ioctl = function() return true end,
		read = function() return EVENT end,
		close = function() return nil end,
	}
	for name, default in pairs(defaults) do
		local port = answers and answers[name] or default
		backend[name] = function(...)
			calls[#calls + 1] = { name, ... }
			return port(...)
		end
	end
	return backend, calls
end

--- Runs a case over a recording backend.
local function with_backend(answers, body)
	Kernel.with_reader({ [PATH] = {} }, function(reader, kernel)
		local backend, calls = recording_backend(answers)
		helpers.assert_nil(reader._set_backend(backend))
		Kernel.take_levels(kernel)
		body(reader, calls, kernel, backend)
	end)
end




-- ===================================
-- ===================================
-- ======= 1/ Backend Seam ===========
-- ===================================
-- ===================================

helpers.describe("evdev_reader backend replacement", function()
	helpers.it("forgets the devices of the backend it replaces", function()
		with_backend(nil, function(reader, _, kernel)
			reader.open(PATH)
			Kernel.take_levels(kernel)
			helpers.assert_nil(reader._set_backend((recording_backend())), "a hand-made backend may go with its devices")
			helpers.assert_eq(reader.is_open(), false)
			helpers.assert_contains(kernel.log[1].text, "custom")
			reader._set_backend(nil)
			helpers.assert_contains(kernel.log[2].text, "none")
			helpers.assert_eq(Kernel.take_levels(kernel), { "debug", "debug" })
		end)
	end)

	helpers.it("does not replace the native backend under an open device", function()
		Kernel.with_reader({ [PATH] = {} }, function(reader, kernel)
			helpers.assert_eq(reader.open(PATH), true)
			helpers.assert_eq(reader._set_backend(nil), false)
			helpers.assert_eq(reader.use_ffi_backend(), false)
			helpers.assert_eq(reader.is_open(), true)
			reader.close()
			helpers.assert_nil(reader._set_backend((recording_backend())))
			reader.open(PATH)
			helpers.assert_nil(reader._set_backend((recording_backend())), "the native rule went with the native backend")
			helpers.assert_eq(reader.use_ffi_backend(), true)
			helpers.assert_eq(reader.open(PATH), true)
			helpers.assert_eq(kernel.files[1].path, PATH, "the next open goes to the kernel again")
		end)
	end)

	helpers.it("closes every device when it resets, whatever one close does", function()
		local reader
		with_backend({ close = function()
			assert(reader.close("a") == false and reader.open(PATH, "c") == false, "the reset is not interrupted")
			error("close raised", 0)
		end }, function(current, calls, kernel)
			reader = current
			reader.open("a", "a"); reader.open("b", "b")
			reader.is_open("never opened")
			Kernel.take_levels(kernel)
			helpers.assert_nil(reader._reset_backend())
			local closed = {}
			for index = 3, #calls do closed[#closed + 1] = calls[index][1] .. " " .. tostring(calls[index][2]) end
			table.sort(closed)
			helpers.assert_eq(closed, { "close handle of a", "close handle of b" })
			helpers.assert_eq(Kernel.take_levels(kernel), { "debug" })
			helpers.assert_eq({ reader.is_open("a"), reader.is_open("b") }, { false, false })
			Kernel.without_ffi(kernel, function() helpers.assert_eq(reader.open(PATH), false, "no backend is left") end)
			helpers.assert_eq(reader.open(PATH), true, "and the reader is free")
			helpers.assert_eq(kernel.files[0].path, PATH)
		end)
	end)

	helpers.it("releases every native device when it resets, and stops at one it cannot close", function()
		Kernel.with_reader({ a = {}, b = {} }, function(reader, kernel)
			Kernel.hold(reader, "a", "a"); Kernel.hold(reader, "b", "b")
			helpers.assert_nil(reader._reset_backend())
			helpers.assert_eq({ kernel.files[0], kernel.files[1] }, {}, "both descriptors are closed")
			helpers.assert_eq(reader.wait_any_readable(0), nil)
			helpers.assert_nil(reader._set_backend((recording_backend())))
			reader.open(PATH)
			helpers.assert_nil(reader._reset_backend(), "the reset forgot the native backend")
			helpers.assert_eq(reader.open("a", "a"), true)
			kernel.faults.close = function() return -1, 5 end
			helpers.assert_eq(reader._reset_backend(), false)
			helpers.assert_eq(reader.has_native_origin_debt(), true)
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 2/ Availability ===========
-- ===================================
-- ===================================

helpers.describe("evdev_reader availability", function()
	helpers.it("asks the access probe about the path, and says why a device cannot be read", function()
		local restore = helpers.keep_loaded({ "platform.input.device_access" })
		local asked = {}
		package.loaded["platform.input.device_access"] = { readable = function(path)
			asked[#asked + 1] = path
			return path == PATH
		end }
		local called, reason = pcall(function()
			with_backend(nil, function(reader, calls, kernel)
				Kernel.without_ffi(kernel, function() helpers.assert_eq({ reader.is_available(PATH) }, { true }) end)
				local ok, why = reader.is_available("/dev/input/event9")
				helpers.assert_eq(ok, false)
				helpers.assert_contains(why, "/dev/input/event9 is not readable")
				helpers.assert_contains(why, "input group", "the usual cause is named")
				for _, path in ipairs({ "", 5 }) do
					helpers.assert_eq({ reader.is_available(path) }, { false, "no device path" })
				end
				helpers.assert_eq({ reader.is_available() }, { false, "no device path" })
				helpers.assert_eq(asked, { PATH, "/dev/input/event9" })
				helpers.assert_eq(#calls, 0, "the probe opens nothing through the backend")
			end)
			Kernel.with_reader({}, function(reader)
				helpers.assert_eq({ reader.is_available(PATH) }, { true }, "the native binding is made on demand")
			end)
		end)
		restore()
		if not called then error(reason, 0) end
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Opening ================
-- ===================================
-- ===================================

helpers.describe("evdev_reader open over a backend", function()
	helpers.it("refuses what is not a path, with an error", function()
		with_backend(nil, function(reader, calls, kernel)
			for _, path in ipairs({ "", 5, false }) do
				helpers.assert_eq(reader.open(path), false)
				helpers.assert_eq(Kernel.take_levels(kernel), { "error" })
			end
			helpers.assert_eq(#calls, 0)
		end)
	end)

	helpers.it("keeps the device it has", function()
		with_backend(nil, function(reader, calls, kernel)
			helpers.assert_eq(reader.open(PATH), true)
			helpers.assert_eq(reader.open("/dev/input/event9"), true)
			helpers.assert_eq(#calls, 1, "a second open asks the system for nothing")
			helpers.assert_eq(reader.device_path(), PATH)
			helpers.assert_eq(Kernel.take_levels(kernel), { "success", "debug" })
		end)
	end)

	helpers.it("reports each way an open can fail and stays usable", function()
		local answer
		with_backend({ open = function() return answer() end }, function(reader, _, kernel, backend)
			for _, case in ipairs({
				{ answer = function() return nil, "EACCES" end, reason = "EACCES", logged = "EACCES" },
				{ answer = function() return false, "EBUSY" end, reason = "EBUSY", logged = "EBUSY" },
				{ answer = function() error("open raised", 0) end, logged = "raised" },
			}) do
				answer = case.answer
				helpers.assert_eq({ reader.open(PATH) }, { false, case.reason })
				helpers.assert_eq(reader.is_open(), false)
				helpers.assert_contains(kernel.log[1].text, case.logged)
				helpers.assert_eq(Kernel.take_levels(kernel), { "error" })
			end
			answer = function() return 0 end
			helpers.assert_eq(reader.open(PATH), true)
			reader.close()
			backend.open = nil
			helpers.assert_eq(reader.open(PATH), false, "a backend without open opens nothing")
		end)
	end)

	helpers.it("starts a reopened device ungrabbed", function()
		with_backend(nil, function(reader, calls)
			helpers.assert_eq({ reader.is_open(), reader.is_grabbed(), reader.device_path() }, { false, false })
			Kernel.hold(reader, PATH)
			helpers.assert_eq({ reader.is_open(), reader.is_grabbed(), reader.device_path() }, { true, true, PATH })
			helpers.assert_eq({ reader.close() }, { true })
			helpers.assert_eq({ reader.is_open(), reader.is_grabbed(), reader.device_path() }, { false, false })
			helpers.assert_eq(reader.open(PATH), true)
			helpers.assert_eq(reader.is_grabbed(), false)
			helpers.assert_eq(calls[#calls], { "open", PATH, 0x80800 })
		end)
	end)

	helpers.it("lists the grabbed devices only, sorted", function()
		with_backend(nil, function(reader)
			helpers.assert_eq(reader.grabbed_paths(), {})
			for _, path in ipairs({ "e", "b", "d", "a" }) do Kernel.hold(reader, path, path) end
			reader.open("c", reader.TOUCHPAD)
			reader.close("d")
			helpers.assert_eq(reader.grabbed_paths(), { "a", "b", "e" }, "neither the touchpad nor the closed device")
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 4/ Grab And Close =========
-- ===================================
-- ===================================

helpers.describe("evdev_reader grab and close over a backend", function()
	helpers.it("needs an open device and an acknowledgement to grab", function()
		local answer = function() return false end
		with_backend({ ioctl = function() return answer() end }, function(reader, calls, kernel)
			helpers.assert_eq(reader.grab(), false)
			helpers.assert_eq(Kernel.take_levels(kernel), { "error" }, "grabbing nothing is an error")
			helpers.assert_eq(reader.ungrab(), true, "a closed device is not grabbed")
			reader.open(PATH)
			helpers.assert_eq(reader.ungrab(), true, "nor is a watched one")
			helpers.assert_eq(#calls, 1)
			answer = function() error("ioctl raised", 0) end
			helpers.assert_eq(reader.grab(), false)
			answer = function() return true end
			helpers.assert_eq(reader.grab(), true)
			answer = function() error("ioctl raised", 0) end
			helpers.assert_eq(reader.ungrab(), false)
			helpers.assert_eq(reader.is_grabbed(), true)
			answer = function() return true end
			helpers.assert_eq(reader.ungrab(), true)
			helpers.assert_eq(reader.is_grabbed(), false)
		end)
	end)

	helpers.it("lets no other operation in while the grab changes", function()
		local during = function() end
		with_backend({ ioctl = function() during(); return true end }, function(reader)
			reader.open(PATH)
			local refused = 0
			during = function()
				refused = refused + 1
				helpers.assert_eq({ reader.close(), reader.grab(), reader.ungrab(), reader.open(PATH, "other") },
					{ false, false, false, false })
			end
			helpers.assert_eq({ reader.grab(), reader.ungrab() }, { true, true })
			helpers.assert_eq(refused, 2)
		end)
	end)

	helpers.it("takes the grab back before it closes, and closes even if that fails", function()
		with_backend({ ioctl = function(_, _, argument)
			if argument == 0 then error("release raised", 0) end
			return true
		end }, function(reader, calls)
			Kernel.hold(reader, PATH)
			helpers.assert_eq(reader.close(), true)
			local handle = "handle of " .. PATH
			helpers.assert_eq({ calls[3], calls[4] }, { { "ioctl", handle, 0x40044590, 0 }, { "close", handle } })
			helpers.assert_eq(reader.close(), true, "a closed device needs no second close")
			helpers.assert_eq(#calls, 4)
		end)
	end)

	helpers.it("accepts a close that says nothing, and fences the slot after any other answer", function()
		for _, case in ipairs({
			{ close = function() return nil end },
			{ close = function() return true end },
			{ close = function() return false, "EIO" end, reason = "EIO" },
			{ close = function() return nil, "ignored" end },
			{ close = function() return 0 end, reason = "backend did not acknowledge close" },
			{ close = function() return false end, reason = "backend did not acknowledge close" },
			{ close = function() error("close raised", 0) end, reason = "close raised" },
		}) do
			with_backend({ close = case.close }, function(reader, calls, kernel)
				reader.open(PATH)
				Kernel.take_levels(kernel)
				local acknowledged = case.reason == nil
				helpers.assert_eq({ reader.close() }, { acknowledged, case.reason })
				helpers.assert_eq(Kernel.take_levels(kernel), { acknowledged and "info" or "error" })
				helpers.assert_eq({ reader.open(PATH) }, { acknowledged, case.reason }, "the slot after " .. tostring(case.reason))
				helpers.assert_eq(Kernel.take_levels(kernel), { acknowledged and "success" or "error" })
				helpers.assert_eq(reader.has_native_origin_debt(), false, "a hand-made backend fences its slot only")
				helpers.assert_eq(reader.open(PATH, "other"), true)
				helpers.assert_eq(#calls, acknowledged and 4 or 3)
			end)
		end
	end)
end)




-- ===================================
-- ===================================
-- ======= 5/ Reading ================
-- ===================================
-- ===================================

helpers.describe("evdev_reader reads over a backend", function()
	helpers.it("retires the device after a read it cannot understand", function()
		local answer
		with_backend({ read = function() return answer() end }, function(reader, calls)
			for _, case in ipairs({
				{ answer = function() return nil, "fatal" end, reason = "device read failed" },
				{ answer = function() return nil, "fatal", "gone" end, reason = "gone" },
				{ answer = function() return EVENT .. "\0" end, reason = "input_event size mismatch (25/24 bytes)" },
				{ answer = function() error("read broke", 0) end, reason = "read raised: read broke" },
			}) do
				answer = case.answer
				helpers.assert_eq(reader.open(PATH), true)
				helpers.assert_eq({ reader.read_event() }, { nil, "fatal", case.reason })
				helpers.assert_eq(reader.is_open(), false, case.reason)
				helpers.assert_eq(calls[#calls][1], "close", "the descriptor is given back")
			end
			answer = function() return nil, nil, "quiet" end
			helpers.assert_eq(reader.open(PATH), true)
			helpers.assert_eq({ reader.read_event() }, { nil, "would_block", "quiet" }, "an unnamed absence is idle")
			helpers.assert_eq(calls[#calls], { "read", "handle of " .. PATH, 24 })
		end)
	end)

	helpers.it("refuses a second read from inside the first", function()
		local reader, inside
		with_backend({ read = function() inside = { reader.read_event() }; return EVENT end }, function(current)
			reader = current
			reader.open(PATH)
			helpers.assert_eq(reader.read_event().code, 30)
			helpers.assert_eq(inside, { nil, "closed", "native operation is unavailable" })
		end)
	end)

	helpers.it("retires the device when the event layout is unknown", function()
		local codec = require("platform.input.event")
		for _, case in ipairs({
			{ port = "native_size", answer = function() error("no layout") end, reason = "input_event size is unavailable" },
			{ port = "native_size", answer = function() return nil end, reason = "input_event size is unavailable" },
			{ port = "decode", answer = function() error("no layout") end, reason = "input_event decode failed" },
			{ port = "decode", answer = function() return nil end, reason = "input_event decode failed" },
		}) do
			local original = codec[case.port]
			codec[case.port] = case.answer
			local called, reason = pcall(with_backend, nil, function(reader)
				codec[case.port] = original
				reader.open(PATH)
				helpers.assert_eq({ reader.read_event() }, { nil, "fatal", case.reason })
				helpers.assert_eq(reader.is_open(), false)
			end)
			codec[case.port] = original
			if not called then error(reason, 0) end
		end
	end)
end)

helpers.describe("evdev_reader drains over a backend", function()
	helpers.it("drains what is there, logs a failing handler and says how the drain ended", function()
		local left = 3
		with_backend({ read = function()
			left = left - 1
			if left < 0 then return nil, "would_block", "EAGAIN" end
			return Kernel.event(1, 30 + left, 1)
		end }, function(reader, _, kernel)
			local closed = { 0, "closed", "device is not open" }
			helpers.assert_eq({ reader.drain(function() end) }, closed)
			reader.open(PATH)
			helpers.assert_eq({ reader.drain("not a function") }, closed)
			helpers.assert_eq(left, 3, "nothing is read without a handler")
			Kernel.take_levels(kernel)
			helpers.assert_eq({ reader.drain(function(event) if event.code == 31 then error("handler broke", 0) end end) },
				{ 3, "would_block", "EAGAIN" })
			helpers.assert_contains(kernel.log[1].text, "handler broke")
			helpers.assert_eq(Kernel.take_levels(kernel), { "error" }, "one line, for the one failure")
			left = 1000
			helpers.assert_eq({ reader.drain(function() end) }, { 256, "bounded" })
			helpers.assert_eq(left, 744, "a bounded drain leaves the rest in the queue")
		end)
	end)

	helpers.it("publishes the request numbers of the kernel headers", function()
		with_backend(nil, function(reader)
			for name, value in pairs({ EVIOCGRAB = 0x40044590, GRAB_ON = 1, GRAB_OFF = 0, O_NONBLOCK = 2048,
				MAX_EVENTS_PER_DRAIN = 256, EVIOCGKEY_NR = 0x18, EVIOCGLED_NR = 0x19, EVIOCGMTSLOTS_NR = 0x0a,
				EVIOCGABS_BASE = 0x80184540, KEYBOARD = "keyboard", POINTER = "pointer", TOUCHPAD = "touchpad" }) do
				helpers.assert_eq(reader[name], value, name)
			end
		end)
	end)
end)
