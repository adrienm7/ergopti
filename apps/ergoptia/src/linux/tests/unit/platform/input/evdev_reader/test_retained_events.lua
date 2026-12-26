--- tests/unit/platform/input/evdev_reader/test_retained_events.lua

--- ==============================================================================
--- MODULE: Evdev Reader Retained Events
--- DESCRIPTION:
--- A key held back while others are read: its receipt goes on proving it until it
--- is let go, and never past the session it was read in.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.evdev_reader_kernel")

local KEYBOARD = "/dev/input/event3"

--- Runs a case over one held keyboard; it gets the first event and its receipt.
local function with_first(body)
	local queue = {}
	for _, code in ipairs({ 30, 31, 32 }) do queue[#queue + 1] = Kernel.event(1, code, 1) end
	Kernel.with_reader({ [KEYBOARD] = { queue = queue, keys = { 30 } } }, function(reader)
		Kernel.hold(reader, KEYBOARD)
		local event = reader.read_event()
		body(reader, reader.capture_event(event), event)
	end)
end

--- Whether a receipt still proves its event, and shows it.
local function proofs(reader, receipt)
	return { reader.event_current(receipt), reader.event_view(receipt) ~= nil }
end

local BOTH, NONE = { true, true }, { false, false }

helpers.describe("evdev_reader retained event", function()
	helpers.it("stays the current one across later reads, until it is let go", function()
		with_first(function(reader, receipt)
			reader.retain_event(receipt, true)
			reader.read_event()
			reader.read_event()
			helpers.assert_eq(proofs(reader, receipt), BOTH)
			helpers.assert_eq(reader.event_view(receipt).code, 30)
			reader.retain_event(receipt, false)
			helpers.assert_eq(proofs(reader, receipt), NONE)
		end)
	end)

	helpers.it("let go before the next read is still the current one", function()
		with_first(function(reader, receipt)
			reader.retain_event(receipt, true)
			reader.retain_event(receipt, false)
			helpers.assert_eq(proofs(reader, receipt), BOTH)
			reader.read_event()
			helpers.assert_eq(proofs(reader, receipt), NONE)
		end)
	end)

	helpers.it("is not brought back once another one was read", function()
		with_first(function(reader, receipt)
			reader.read_event()
			reader.retain_event(receipt, true)
			helpers.assert_eq(proofs(reader, receipt), NONE)
		end)
	end)

	helpers.it("ends with its session and with any change of its fields", function()
		for name, change in pairs({
			closed = function(reader) reader.close() end,
			["given back to the desktop"] = function(reader) reader.ungrab() end,
			altered = function(_, event) event.code = 99 end,
		}) do
			with_first(function(reader, receipt, event)
				reader.retain_event(receipt, true)
				change(reader, event)
				helpers.assert_eq(proofs(reader, receipt), NONE, name)
			end)
		end
	end)

	helpers.it("keeps no other event with it", function()
		with_first(function(reader, receipt)
			reader.retain_event(receipt, true)
			local second = reader.capture_event((reader.read_event()))
			reader.read_event()
			helpers.assert_eq({ proofs(reader, receipt), proofs(reader, second) }, { BOTH, NONE })
		end)
	end)

	helpers.it("a forged receipt retains nothing", function()
		with_first(function(reader)
			local forged = {}
			reader.retain_event(forged, true)
			helpers.assert_eq(proofs(reader, forged), NONE)
		end)
	end)
end)
