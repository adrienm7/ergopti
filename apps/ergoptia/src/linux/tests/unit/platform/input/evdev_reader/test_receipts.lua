--- tests/unit/platform/input/evdev_reader/test_receipts.lua

--- ==============================================================================
--- MODULE: evdev Reader, event and held-key receipts
--- DESCRIPTION:
--- A receipt proves that a key event, or a set of held keys, came from a native
--- grabbed device in its present session. These cases state which events earn
--- one, what it shows, and each thing that ends it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local A, B = "/dev/input/event3", "/dev/input/event4"

--- Runs a case over one held keyboard and its queued events.
local function with_keyboard(queue, body)
	local devices = { [A] = { queue = queue }, [B] = {} }
	Kernel.with_reader(devices, function(reader, kernel)
		Kernel.hold(reader, A)
		-- Pressed once the keyboard is taken: those held before are released first.
		devices[A].keys, devices[B].keys = { 0, 29, 0x2ff }, { 42 }
		body(reader, kernel, devices[A])
	end)
end

--- Reads one key press and returns it with its receipt.
local function press(reader, slot)
	local event = reader.read_event(slot)
	return event, reader.capture_event(event, slot)
end

--- What a receipt still proves.
--- @return table proofs { this very event, a detached view, the session }
local function proofs(reader, receipt)
	return { reader.event_current(receipt), reader.event_view(receipt) ~= nil, reader.source_current(receipt) }
end

local ALL, NONE = { true, true, true }, { false, false, false }




-- ===================================
-- ===================================
-- ======= 1/ Event Receipts =========
-- ===================================
-- ===================================

helpers.describe("evdev_reader event receipts", function()
	helpers.it("shows the facts of the event and of its session", function()
		local stamp = 1764612345 * 1000000 + 987654
		with_keyboard({ Kernel.event(1, 30, 1, stamp), Kernel.event(1, 30, 0) }, function(reader)
			local _, receipt = press(reader)
			local view = { source = A, slot = reader.KEYBOARD, generation = 1, read_epoch = 1, origin = "native-evdev",
				type = 1, code = 30, value = 1, seconds = 1764612345, microseconds = 987654, timestamp_us = stamp }
			helpers.assert_eq(reader.event_view(receipt), view)
			local _, second = press(reader)
			helpers.assert_eq(reader.event_view(second).read_epoch, 2)
			helpers.assert_eq(proofs(reader, receipt), { false, false, true }, "the first event is past, its session is not")
			reader.close()
			Kernel.hold(reader, B)
			helpers.assert_eq(proofs(reader, second), NONE)
		end)
	end)

	helpers.it("numbers each session of a slot differently and restarts its reads", function()
		with_keyboard({ Kernel.event(1, 30, 1), Kernel.event(1, 31, 1) }, function(reader, _, device)
			local _, first = press(reader)
			local seen = { [reader.event_view(first).generation] = true }
			reader.close()
			Kernel.hold(reader, A)
			device.queue[1] = Kernel.event(1, 31, 1)
			local _, second = press(reader)
			local view = reader.event_view(second)
			helpers.assert_nil(seen[view.generation], "a session number is never reused")
			helpers.assert_true(view.generation > 1, "session numbers grow")
			helpers.assert_eq(view.read_epoch, 1)
		end)
	end)

	helpers.it("is earned by key events in the kernel's own ranges", function()
		for _, case in ipairs({
			{ 1, 1, 0, true }, { 1, 0x2ff, 2, true }, { 1, 30, 1, true },
			{ 1, 0, 1, false }, { 1, 0x300, 1, false }, { 1, 30, 3, false }, { 1, 30, -1, false },
			{ 2, 30, 1, false }, { 4, 4, 1, false }, { 0, 1, 1, false },
		}) do
			with_keyboard({ Kernel.event(case[1], case[2], case[3]) }, function(reader)
				local event, receipt = press(reader)
				helpers.assert_eq({ event.type, event.code, event.value }, { case[1], case[2], case[3] })
				helpers.assert_eq(receipt ~= nil, case[4], table.concat({ case[1], case[2], case[3] }, ":"))
			end)
		end
	end)
end)

helpers.describe("evdev_reader event receipt admission", function()
	helpers.it("is never earned later by an event that had no right to it when it was read", function()
		Kernel.with_reader({ [A] = { queue = { Kernel.event(1, 30, 1) } } }, function(reader)
			reader.open(A)
			local event = reader.read_event()
			reader.grab()
			helpers.assert_nil(reader.capture_event(event), "the desktop saw this key too")
		end)
		local codec = require("platform.input.event")
		local original = codec.decode
		codec.decode = function(...)
			local event = original(...)
			event.code = 99
			return event
		end
		local called, reason = pcall(with_keyboard, { Kernel.event(1, 30, 1) }, function(reader)
			local event = reader.read_event()
			event.code = 30
			helpers.assert_nil(reader.capture_event(event), "a wrong decoding is not corrected afterwards")
		end)
		codec.decode = original
		if not called then error(reason, 0) end
	end)

	helpers.it("is given in the slot and for the object that was read, once", function()
		with_keyboard({ Kernel.event(1, 30, 1) }, function(reader)
			local event, receipt = press(reader)
			helpers.assert_true(rawequal(reader.capture_event(event), receipt), "one event has one receipt")
			helpers.assert_nil(reader.capture_event(event, "other"))
			helpers.assert_nil(reader.capture_event({ type = 1, code = 30, value = 1 }))
			helpers.assert_eq(proofs(reader, {}), NONE, "a forged receipt proves nothing")
		end)
	end)

	helpers.it("ends while the event is altered in any field", function()
		with_keyboard({ Kernel.event(1, 30, 1, 5000007) }, function(reader)
			local event, receipt = press(reader)
			for _, field in ipairs({ "type", "code", "value", "seconds", "microseconds", "timestamp_us", "remapped" }) do
				local original = event[field]
				event[field] = 77
				helpers.assert_eq(proofs(reader, receipt), NONE, "altered " .. field)
				helpers.assert_nil(reader.capture_event(event), "altered " .. field)
				event[field] = original
				helpers.assert_eq(proofs(reader, receipt), ALL, "restored " .. field)
			end
			setmetatable(event, {})
			helpers.assert_eq(proofs(reader, receipt), NONE, "an event with a metatable")
		end)
	end)
end)

helpers.describe("evdev_reader event receipt revocation", function()
	helpers.it("ends while any export of the event codec is replaced", function()
		with_keyboard({ Kernel.event(1, 30, 1) }, function(reader)
			local codec = require("platform.input.event")
			local event, receipt = press(reader)
			for _, name in ipairs({ "decode", "native_size", "unpack_u16_le", "unpack_i32_le", "unpack_uint_le", "EV_KEY", "EV_SYN" }) do
				local original = codec[name]
				codec[name] = 99
				local proved, receipt_given = proofs(reader, receipt), reader.capture_event(event)
				codec[name] = original
				helpers.assert_eq(proved, NONE, "replaced " .. name)
				helpers.assert_nil(receipt_given, "replaced " .. name)
				helpers.assert_eq(proofs(reader, receipt), ALL, "restored " .. name)
			end
		end)
	end)

	helpers.it("ends inside a system call, at an ungrab and at a lost queue", function()
		with_keyboard({ Kernel.event(1, 30, 1) }, function(reader, kernel, device)
			local event, receipt = press(reader)
			local inside
			kernel.before.ioctl = function() inside = proofs(reader, receipt); inside.again = reader.capture_event(event) end
			reader.pressed_keys(nil, 1)
			helpers.assert_eq(inside, NONE)
			kernel.before.ioctl = nil
			helpers.assert_eq(proofs(reader, receipt), ALL)
			device.queue[1] = Kernel.event(0, 3, 0)
			reader.read_event()
			helpers.assert_eq(proofs(reader, receipt), NONE, "the kernel dropped events")
		end)
		with_keyboard({ Kernel.event(1, 30, 1) }, function(reader)
			local _, receipt = press(reader)
			reader.ungrab()
			helpers.assert_eq(proofs(reader, receipt), NONE, "the desktop reads the device too")
			reader.grab()
			helpers.assert_eq(proofs(reader, receipt), NONE)
		end)
	end)

	helpers.it("ends when another device's close is owed", function()
		with_keyboard({ Kernel.event(1, 30, 1) }, function(reader, kernel)
			reader.open(B, "b")
			local event, receipt = press(reader)
			kernel.faults.close = function() return -1, 5 end
			reader.close("b")
			helpers.assert_eq(proofs(reader, receipt), NONE)
			helpers.assert_nil(reader.capture_event(event))
		end)
	end)

	helpers.it("is not earned by an ordinary synchronisation report", function()
		with_keyboard({ Kernel.event(1, 30, 1), Kernel.event(0, 0, 0), Kernel.event(4, 3, 9) }, function(reader)
			local _, receipt = press(reader)
			reader.read_event(); reader.read_event()
			helpers.assert_eq(reader.source_current(receipt), true, "neither a report nor a scan code 3 is a lost queue")
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 2/ Joined Proof ===========
-- ===================================
-- ===================================

helpers.describe("evdev_reader event receipt joined to a source owner", function()
	helpers.it("accepts the owner of the event's own session with its four witnesses", function()
		with_keyboard({ Kernel.event(1, 30, 1) }, function(reader)
			Kernel.hold(reader, B, "b")
			local lease, observer = reader.capture_source_owner()
			local other, other_observer = reader.capture_source_owner("b")
			local _, receipt = press(reader)
			local capture, current, retire = reader.capture_source_owner, reader.source_owner_current, reader.retire_source
			local function joined(...) return reader.source_current(receipt, ...) end
			helpers.assert_eq(joined(lease, observer, capture, current, retire), true)
			helpers.assert_eq(joined(other, other_observer, capture, current, retire), false, "another device")
			helpers.assert_eq(joined({}, observer, capture, current, retire), false, "a forged owner")
			local genuine = { lease, observer, capture, current, retire }
			for position = 1, 5 do
				local given, alone = { unpack(genuine, 1, 5) }, { [position] = genuine[position] }
				given[position] = nil
				helpers.assert_eq(joined(unpack(given, 1, 5)), false, "witness " .. position .. " missing")
				helpers.assert_eq(joined(unpack(alone, 1, 5)), false, "witness " .. position .. " alone")
				if position > 1 then
					given[position] = function() return true end
					helpers.assert_eq(joined(unpack(given, 1, 5)), false, "witness " .. position .. " forged")
				end
			end
			lease.extra = 1
			helpers.assert_eq(joined(lease, observer, capture, current, retire), false, "an altered owner")
			lease.extra = nil
			reader.read_event()
			helpers.assert_eq(joined(lease, observer, capture, current, retire), true, "a later read ends no session")
			reader.close()
			helpers.assert_eq(joined(lease, observer, capture, current, retire), false)
		end)
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Held Keys ==============
-- ===================================
-- ===================================

helpers.describe("evdev_reader held-key receipts", function()
	helpers.it("shows the held keys in code order, up to the last one asked", function()
		with_keyboard({}, function(reader)
			local view = reader.pressed_keys_view(reader.capture_pressed_keys())
			helpers.assert_eq(view, { source = A, slot = reader.KEYBOARD, generation = 1, read_epoch = 0, query_epoch = 2,
				max_code = 0x2ff, down = { 0, 29, 0x2ff }, origin = "native-evdev" })
			for _, case in ipairs({ { 0x2fe, { 0, 29 } }, { 28, { 0 } }, { 0, { 0 } } }) do
				view = reader.pressed_keys_view(reader.capture_pressed_keys(nil, case[1]))
				helpers.assert_eq({ view.max_code, view.down }, case)
			end
			helpers.assert_eq(view.query_epoch, 5, "each question has its number, the grab's own first")
		end)
	end)

	helpers.it("asks for a whole code between 0 and the last key, on an open native device", function()
		with_keyboard({}, function(reader, kernel)
			local before = #kernel.calls
			for _, last in ipairs({ -1, 0x300, 0.5, 0 / 0, "5", false }) do
				helpers.assert_nil(reader.capture_pressed_keys(nil, last), tostring(last))
			end
			helpers.assert_nil(reader.capture_pressed_keys("never opened"))
			reader.open(B, "watched")
			before = before + 1
			helpers.assert_nil(reader.capture_pressed_keys("watched"), "a watched device proves no held key")
			helpers.assert_eq(#kernel.calls, before)
			reader.close()
			helpers.assert_nil(reader.capture_pressed_keys())
		end)
	end)

	helpers.it("ends at the next read or key question, not at an LED question", function()
		with_keyboard({}, function(reader)
			local receipt = reader.capture_pressed_keys()
			reader.active_leds(nil, 1)
			helpers.assert_eq(reader.pressed_keys_current(receipt), true)
			reader.pressed_keys(nil, 1)
			helpers.assert_eq({ reader.pressed_keys_current(receipt), reader.pressed_keys_view(receipt) }, { false })
			receipt = reader.capture_pressed_keys()
			reader.read_event()
			helpers.assert_eq({ reader.pressed_keys_current(receipt), reader.pressed_keys_view(receipt) }, { false })
			helpers.assert_eq(reader.pressed_keys_current({}), false, "a forged receipt")
		end)
	end)

	helpers.it("numbers a first ordinary question like a first receipt", function()
		with_keyboard({}, function(reader)
			reader.pressed_keys(nil, 1)
			helpers.assert_eq(reader.pressed_keys_view(reader.capture_pressed_keys()).query_epoch, 3)
		end)
	end)

	helpers.it("is not given for an answer that was raised or incomplete", function()
		with_keyboard({}, function(reader, kernel)
			kernel.before.ioctl = function() error(string.rep("x", 96), 0) end
			helpers.assert_nil(reader.capture_pressed_keys(), "a message as long as the bitmap is no bitmap")
			kernel.before.ioctl = nil
			kernel.faults.ioctl = function() return 95 end
			helpers.assert_nil(reader.capture_pressed_keys())
			kernel.faults.ioctl = nil
			local codec = require("platform.input.event")
			local original = codec.decode
			kernel.before.ioctl = function() codec.decode = nil end
			local given = reader.capture_pressed_keys()
			codec.decode, kernel.before.ioctl = original, nil
			helpers.assert_nil(given, "the codec changed during the question")
			helpers.assert_eq(type(reader.capture_pressed_keys()), "table", "each refusal releases the reader")
		end)
	end)
end)
