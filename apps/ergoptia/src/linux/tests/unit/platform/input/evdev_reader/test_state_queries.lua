--- tests/unit/platform/input/evdev_reader/test_state_queries.lua

--- ==============================================================================
--- MODULE: evdev Reader, state queries
--- DESCRIPTION:
--- The questions asked of an open descriptor: which keys and LEDs are on, which
--- event types it has, where an axis stands and what each touch slot holds. A
--- question that cannot be answered in full is refused with its reason, never
--- answered with "nothing is pressed".
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local KEYBOARD, TOUCHPAD = "/dev/input/event3", "/dev/input/event7"
local BUSY = "native operation is unavailable"

--- Runs a case over one open keyboard and one open touchpad.
local function with_devices(body)
	local devices = {
		[KEYBOARD] = { keys = { 0, 1, 7, 8, 30, 0x2ff }, leds = { 0, 1, 10 }, types = { 0, 1, 4, 17, 20 }, misc = { 4, 31 } },
		[TOUCHPAD] = {
			axes = { [0] = { 11, 12, 13, 14, 15, 16 }, [0x3f] = { -1, -2, -3, -4, -5, -6 } },
			slots = { [0x30] = { 5, 6 }, [0x35] = { 101, 102, -103 }, [0x3d] = { 9 } },
		},
	}
	Kernel.with_reader(devices, function(reader, kernel)
		helpers.assert_eq(reader.open(KEYBOARD), true)
		helpers.assert_eq(reader.open(TOUCHPAD, reader.TOUCHPAD), true)
		body(reader, kernel)
	end)
end

--- Runs a case over a hand-made backend with one open device.
--- @param ports table Its query ports.
--- @param body function Called with (reader, backend).
local function with_backend(ports, body)
	Kernel.with_reader({}, function(reader)
		ports.open = function() return "handle" end
		ports.close = function() return true end
		reader._set_backend(ports)
		helpers.assert_eq(reader.open("/custom"), true)
		body(reader, ports)
	end)
end

--- Every query of the reader, by name, on one slot.
local function queries(reader, slot)
	return {
		pressed_keys = function() return reader.pressed_keys(slot, 7) end,
		active_leds = function() return reader.active_leds(slot, 7) end,
		abs_info = function() return reader.abs_info(slot, 0) end,
		mt_slot_values = function() return reader.mt_slot_values(slot, 0x35, 2) end,
	}
end




-- ===================================
-- ===================================
-- ======= 1/ Keys And LEDs ==========
-- ===================================
-- ===================================

helpers.describe("evdev_reader pressed keys and lock LEDs", function()
	helpers.it("reports each set bit up to the last code asked, and no other", function()
		with_devices(function(reader)
			for _, case in ipairs({
				{ last = 0x2ff, keys = { [0] = true, [1] = true, [7] = true, [8] = true, [30] = true, [0x2ff] = true } },
				{ last = 29, keys = { [0] = true, [1] = true, [7] = true, [8] = true } },
				{ last = 8, keys = { [0] = true, [1] = true, [7] = true, [8] = true } },
				{ last = 7.9, keys = { [0] = true, [1] = true, [7] = true } },
				{ last = "6", keys = { [0] = true, [1] = true } },
				{ last = 0, keys = { [0] = true } },
				{ last = -5, keys = { [0] = true } },
				{ last = false, keys = { [0] = true } },
			}) do
				helpers.assert_eq(reader.pressed_keys(nil, case.last), case.keys, "keys up to " .. tostring(case.last))
			end
			helpers.assert_eq(reader.active_leds(nil, 10), { [0] = true, [1] = true, [10] = true })
			helpers.assert_eq(reader.active_leds(nil, 9), { [0] = true, [1] = true })
		end)
	end)

	helpers.it("refuses a bitmap the kernel did not fill to the end", function()
		with_devices(function(reader)
			local refusal = { nil, "state ioctl did not acknowledge the full bitset" }
			helpers.assert_eq({ reader.active_leds(nil, 0x2ff) }, refusal, "the kernel has eight bytes of LEDs")
			helpers.assert_eq({ reader.pressed_keys(nil, 0x300) }, refusal, "and ninety-six of keys")
			helpers.assert_eq(reader.active_leds(nil, 0), { [0] = true }, "the refusal releases the reader")
		end)
	end)

	helpers.it("passes on why a backend has no bitmap", function()
		local answer
		with_backend({ read_bits = function() return answer() end }, function(reader)
			for _, case in ipairs({
				{ answer = function() return nil, "EIO" end, reason = "EIO" },
				{ answer = function() return nil end, reason = "invalid ioctl bitset" },
				{ answer = function() return "\1\0\0" end, reason = "invalid ioctl bitset" },
				{ answer = function() return { 1, 0 } end, reason = "invalid ioctl bitset" },
				{ answer = function() error("backend raised", 0) end, reason = "backend raised" },
				{ answer = function() error("ab", 0) end, reason = "ab" },
			}) do
				answer = case.answer
				helpers.assert_eq({ reader.pressed_keys(nil, 15) }, { nil, case.reason })
			end
			answer = function() return "\1\2" end
			helpers.assert_eq(reader.pressed_keys(nil, 15), { [0] = true, [9] = true })
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 2/ Refusals ===============
-- ===================================
-- ===================================

helpers.describe("evdev_reader query refusals", function()
	helpers.it("answers no question about a device that is not open", function()
		with_devices(function(reader, kernel)
			local before = #kernel.calls
			for name, query in pairs(queries(reader, "never opened")) do
				helpers.assert_eq({ query() }, { nil, "device is not open" }, name)
			end
			helpers.assert_eq({ reader.event_capabilities("never opened") }, { nil, "device is not open" })
			helpers.assert_eq(#kernel.calls, before, "nothing reached the kernel")
		end)
	end)

	helpers.it("answers no question from inside another system call", function()
		with_devices(function(reader, kernel)
			local inside = {}
			kernel.before.read = function()
				for name, query in pairs(queries(reader, reader.TOUCHPAD)) do inside[name] = { query() } end
				inside.event_capabilities = { reader.event_capabilities() }
			end
			local before = #kernel.calls
			reader.read_event()
			helpers.assert_eq(#kernel.calls, before + 1, "only the read reached the kernel")
			for _, name in ipairs({ "pressed_keys", "active_leds", "abs_info", "mt_slot_values" }) do
				helpers.assert_eq(inside[name], { nil, BUSY }, name)
			end
			helpers.assert_eq(inside.event_capabilities, { nil, "capability query is unavailable" })
		end)
	end)

	helpers.it("is itself a system call no other one may interrupt", function()
		with_devices(function(reader, kernel)
			kernel.before.ioctl = function()
				helpers.assert_eq(reader.close(), false, "a query in flight keeps its descriptor")
			end
			for name, query in pairs(queries(reader, reader.TOUCHPAD)) do
				helpers.assert_true(query() ~= nil, name .. " still answers")
				helpers.assert_eq(reader.is_open(), true)
			end
			kernel.before.ioctl = nil
			helpers.assert_eq(reader.close(), true, "and releases it afterwards")
		end)
	end)

	helpers.it("names the port a backend lacks", function()
		with_backend({}, function(reader)
			for name, reason in pairs({
				pressed_keys = "backend cannot query evdev state", active_leds = "backend cannot query evdev state",
				abs_info = "backend cannot query read_abs", mt_slot_values = "backend cannot query read_mt_slots",
			}) do helpers.assert_eq({ queries(reader)[name]() }, { nil, reason }, name) end
			helpers.assert_eq({ reader.event_capabilities() },
				{ nil, "backend cannot query original event capabilities" })
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Axes And Slots =========
-- ===================================
-- ===================================

helpers.describe("evdev_reader axis and slot state", function()
	helpers.it("names the six fields of an axis, first and last axis included", function()
		with_devices(function(reader)
			helpers.assert_eq(reader.abs_info(reader.TOUCHPAD, 0),
				{ value = 11, minimum = 12, maximum = 13, fuzz = 14, flat = 15, resolution = 16 })
			helpers.assert_eq(reader.abs_info(reader.TOUCHPAD, 0x3f),
				{ value = -1, minimum = -2, maximum = -3, fuzz = -4, flat = -5, resolution = -6 })
		end)
	end)

	helpers.it("indexes the slot values from zero, over exactly the slots asked", function()
		with_devices(function(reader)
			helpers.assert_eq(reader.mt_slot_values(reader.TOUCHPAD, 0x35, 3), { [0] = 101, [1] = 102, [2] = -103 })
			helpers.assert_eq(reader.mt_slot_values(reader.TOUCHPAD, 0x35, 1), { [0] = 101 })
			helpers.assert_eq(reader.mt_slot_values(reader.TOUCHPAD, 0x30, 2), { [0] = 5, [1] = 6 })
			helpers.assert_eq(reader.mt_slot_values(reader.TOUCHPAD, 0x3d, 1), { [0] = 9 })
		end)
	end)

	helpers.it("refuses a code or a count before asking the kernel", function()
		with_devices(function(reader, kernel)
			local before = #kernel.calls
			for _, code in ipairs({ -1, 0x40, 1.5, "0" }) do
				helpers.assert_eq({ reader.abs_info(reader.TOUCHPAD, code) }, { nil, "not an absolute axis code" })
			end
			for _, code in ipairs({ 0x2f, 0x3e, 0 }) do
				helpers.assert_eq({ reader.mt_slot_values(reader.TOUCHPAD, code, 1) }, { nil, "not a multitouch slot axis" })
			end
			for _, count in ipairs({ 0, 65, 1.5 }) do
				helpers.assert_eq({ reader.mt_slot_values(reader.TOUCHPAD, 0x35, count) }, { nil, "slot count out of range" })
			end
			helpers.assert_eq(#kernel.calls, before)
		end)
	end)

	helpers.it("reports the kernel's refusal of an axis the device does not have", function()
		with_devices(function(reader)
			helpers.assert_eq({ reader.abs_info(reader.TOUCHPAD, 5) }, { nil, "EVIOCGABS failed (errno=22)" })
			helpers.assert_eq({ reader.mt_slot_values(reader.TOUCHPAD, 0x36, 1) },
				{ nil, "EVIOCGMTSLOTS failed (errno=22)" })
		end)
	end)

	helpers.it("refuses an answer that lacks one value", function()
		local answer
		local port = function() return answer() end
		with_backend({ read_abs = port, read_mt_slots = port }, function(reader)
			local function both()
				return { abs = { reader.abs_info(nil, 0) }, slots = { reader.mt_slot_values(nil, 0x35, 6) } }
			end
			for _, missing in ipairs({ 1, 6 }) do
				answer = function()
					local values = { 1, 2, 3, 4, 5, 6 }
					values[missing] = "x"
					return values
				end
				helpers.assert_eq(both(), { abs = { nil, "EVIOCGABS answer is incomplete" },
					slots = { nil, "EVIOCGMTSLOTS answer is incomplete" } }, "value " .. missing)
			end
			answer = function() return nil end
			helpers.assert_eq(both(), { abs = { nil, "EVIOCGABS gave no answer" },
				slots = { nil, "EVIOCGMTSLOTS gave no answer" } })
			answer = function() return nil, "EIO" end
			helpers.assert_eq(both(), { abs = { nil, "EIO" }, slots = { nil, "EIO" } })
			answer = function() error({ 1, 2, 3, 4, 5, 6 }) end
			helpers.assert_nil(both().abs[1], "values that were raised are no answer")
			helpers.assert_nil(both().slots[1])
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 4/ Event Types ============
-- ===================================
-- ===================================

helpers.describe("evdev_reader event capabilities", function()
	helpers.it("returns the whole bitmap of the types and of the miscellaneous codes", function()
		with_devices(function(reader)
			helpers.assert_eq(reader.event_capabilities(), 0x120013)
			helpers.assert_eq(reader.event_capabilities(nil, 0), 0x120013)
			helpers.assert_eq(reader.event_capabilities(nil, 4), 0x80000010, "the last bit counts too")
			for _, kind in ipairs({ 1, 5, -1, "4" }) do
				helpers.assert_eq({ reader.event_capabilities(nil, kind) }, { nil, "unsupported capability query" })
			end
		end)
	end)

	helpers.it("accepts nothing but four bytes from the port it asked", function()
		local answer
		with_backend({ read_event_bits = function() return answer() end }, function(reader, backend)
			for _, wrong in ipairs({ function() return "\1\0\0" end, function() return "\1\0\0\0\0" end,
				function() return nil end, function() return { 1, 0, 0, 0 } end, function() error("abcd", 0) end }) do
				answer = wrong
				helpers.assert_eq({ reader.event_capabilities() }, { nil, "event capability query was not acknowledged" })
			end
			answer = function() return "\1\2\0\0" end
			helpers.assert_eq(reader.event_capabilities(), 0x201)
			answer = function() backend.read_event_bits = function() return "\9\0\0\0" end; return "\1\2\0\0" end
			helpers.assert_nil(reader.event_capabilities(), "an answer of a port replaced meanwhile is dropped")
			helpers.assert_eq(reader.event_capabilities(), 9, "the next question goes to the new port")
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 5/ Device Number ==========
-- ===================================
-- ===================================

helpers.describe("evdev_reader device number", function()
	helpers.it("names character devices only", function()
		Kernel.with_reader({ a = { number = 3393 }, b = { number = 12, node = "file" }, c = { number = 1 } }, function(reader, kernel)
			for _, path in ipairs({ "a", "b", "c" }) do helpers.assert_eq(reader.open(path, path), true) end
			local refusal = { nil, "the descriptor names no character device" }
			helpers.assert_eq({ reader.device_identity("a") }, { "3393" })
			helpers.assert_eq({ reader.device_identity("b") }, refusal, "a regular file has no device number")
			helpers.assert_eq({ reader.device_identity("c") }, { "1" }, "the smallest one")
			kernel.files[0].device.number = 2 ^ 53 - 1
			helpers.assert_eq(reader.device_identity("a"), "9007199254740991", "the largest exact one")
			kernel.files[0] = nil
			helpers.assert_eq({ reader.device_identity("a") }, refusal, "nor has a descriptor fstat refuses")
			helpers.assert_eq({ reader.device_identity("never opened") }, { nil, "device is not open" })
		end)
	end)

	helpers.it("names nothing when the device changes during the question", function()
		local during
		with_backend({ device_number = function() during(); return 77 end }, function(reader)
			local stale = { nil, "device changed during identity query" }
			during = function() reader.close() end
			helpers.assert_eq({ reader.device_identity() }, stale, "closed meanwhile")
			helpers.assert_eq(reader.open("/custom"), true)
			during = function() reader.close(); reader.open("/custom") end
			helpers.assert_eq({ reader.device_identity() }, stale, "reopened with the same handle")
			during = function() end
			helpers.assert_eq({ reader.device_identity() }, { "77" })
			during = function()
				reader._set_backend({ open = function() return "handle" end, device_number = function() return 5 end })
				reader.open("/other")
			end
			helpers.assert_eq({ reader.device_identity() }, stale, "another backend serves the slot")
		end)
	end)
end)
