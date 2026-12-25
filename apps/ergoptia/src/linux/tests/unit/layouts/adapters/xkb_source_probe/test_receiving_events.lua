--- tests/unit/layouts/adapters/xkb_source_probe/test_receiving_events.lua

--- ==============================================================================
--- MODULE: Device Change Events Of The Receiving Source
--- DESCRIPTION:
--- While a receiving source exists, a device or hierarchy change ends it. The
--- event is an Xlib cookie whose payload is not read but must still be freed
--- once; a forged event is refused, and an unresolved payload keeps the display.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Receiving = require("tests.support.layouts.adapters.xkb_probe_receiving_fixture")
local real = require("ffi")

local MAP = Receiving.MAP
local KINDS = { 1, 11 }

--- Reads one event during a settled source.
--- @return any receipt, string|nil reason
local function read_event(event, prepare, check)
	Receiving.settled(function(ports, x, probe)
		event.cookie = true
		x.send(event)
		if prepare then prepare(x) end
		local receipt, reason = probe.read(MAP, 2)
		check(receipt, reason, x, ports, probe)
	end)
end

local function release_cases()
	helpers.it("frees the payload once and ends the source", function()
		for _, kind in ipairs(KINDS) do
			read_event({ evtype = kind }, nil, function(receipt, _, x, ports, probe)
				helpers.assert_eq(receipt.group, 0, "the keyboard stays readable")
				helpers.assert_eq(x.count.XFreeEventData, 1)
				helpers.assert_eq(ports.current(), false)
				helpers.assert_eq(ports.retire(), true)
				probe.close()
				helpers.assert_eq(x:leaks(), "")
			end)
		end
	end)

	helpers.it("ends the source without a payload, and frees none", function()
		read_event({ evtype = 1 }, function(x) x.on.XGetEventData = function() return 0 end end,
			function(receipt, _, x, ports, probe)
				helpers.assert_eq(receipt.group, 0)
				helpers.assert_eq(x.count.XFreeEventData, nil)
				helpers.assert_eq(ports.current(), false)
				probe.close()
				helpers.assert_eq(x:leaks(), "")
			end)
	end)

	helpers.it("reads a property change as usual, and ends the source", function()
		read_event({ evtype = 12 }, nil, function(receipt, _, _, ports, probe)
			helpers.assert_eq(receipt.group, 0)
			helpers.assert_eq(probe.property_invalidation_view().fields.property, 300)
			helpers.assert_eq(ports.current(), false)
		end)
	end)
end

local function refusal_cases()
	helpers.it("fetches nothing from a forged event", function()
		for index, forged in ipairs({ { display = real.cast("struct _XDisplay *", 0x99) }, { extension = 130 }, { send_event = 1 } }) do
			forged.evtype = 11
			read_event(forged, nil, function(receipt, reason, x)
				helpers.assert_nil(receipt, index)
				helpers.assert_eq(reason, "native-output-cookie-refused", index)
				helpers.assert_eq(x.count.XGetEventData, nil, index)
			end)
		end
	end)

	helpers.it("keeps the display when the payload's custody is unknown", function()
		local throws = function() error("native failure") end
		local cases = {
			{ "XGetEventData", throws }, { "XGetEventData", function() return 2 end },
			{ "XFreeEventData", throws }, { "XFreeEventData", function() return 1 end },
		}
		for index, case in ipairs(cases) do
			read_event({ evtype = 1 }, function(x) x.on[case[1]] = case[2] end, function(receipt, reason, x, _, probe)
				helpers.assert_nil(receipt, index)
				helpers.assert_eq(reason, "native-output-cookie-unresolved", index)
				x.on = {}
				probe.close()
				helpers.assert_eq(x.count.XCloseDisplay, nil, index)
				helpers.assert_eq(select(2, probe.read(MAP, 2)), "native-cookie-retirement-pending", index)
			end)
		end
	end)

	helpers.it("leaves the event alone when closed as it arrives", function()
		read_event({ evtype = 12 }, function(x)
			x.on.XNextEvent = function(default, ...)
				x.probe.close()
				return default(...)
			end
		end, function(receipt, reason, x)
			helpers.assert_nil(receipt)
			helpers.assert_eq(reason, "native-queue-owner-retired")
			helpers.assert_eq(x.count.XGetEventData, nil)
			helpers.assert_eq(x:leaks(), "")
		end)
	end)
end

helpers.describe("xkb receiving events: release", release_cases)
helpers.describe("xkb receiving events: refusal", refusal_cases)
