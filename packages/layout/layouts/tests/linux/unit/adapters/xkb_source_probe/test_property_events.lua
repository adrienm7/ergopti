--- tests/unit/layouts/adapters/xkb_source_probe/test_property_events.lua

--- ==============================================================================
--- MODULE: XInput Property Events Of The X11 Source Probe
--- DESCRIPTION:
--- A device property change arrives as an Xlib cookie: its payload is borrowed
--- and must be freed exactly once, whatever the payload says. Only plain scalars
--- that pass their protocol bounds leave the probe, and a cookie whose custody is
--- unknown retires the connection instead of closing it under Xlib.
--- ==============================================================================

-- LuaJIT alone has ffi, and the daemon runs on it. The runner check that loads
-- every module under Lua 5.4 has nothing to drive here.
if not pcall(require, "ffi") then return true end

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.xkb_source_probe_fixture")
local real = require("ffi")

local MAP = Fixture.keymap("us")
local FACTS = { serial = 77, time = 1000, property = 300, deviceid = 9, what = 1 }

--- Runs a body on an open connection that declared libXi.
local function connected(body)
	Fixture.with({ xi = true }, function(probe, x)
		probe.read(MAP, 2)
		body(probe, x)
	end)
end

--- Sends one property event and returns what the probe then says about it.
local function observe(event, prepare)
	local view, frees
	connected(function(probe, x)
		event.cookie = true
		x.send(event)
		if prepare then prepare(x, probe) end
		helpers.assert_eq(probe.read(MAP, 2).group, 0, "the keyboard stays readable")
		view, frees = probe.property_invalidation_view(), x.count.XFreeEventData or 0
		probe.close()
		helpers.assert_eq(x:leaks(), "", "nothing stays borrowed")
	end)
	return view, frees
end

local function observed_cases()
	helpers.it("reports the scalars of a property change, freed once", function()
		local view, frees = observe({})
		helpers.assert_eq(view, { status = "observed", fields = FACTS })
		helpers.assert_eq(frees, 1)
	end)

	helpers.it("hands out copies only", function()
		connected(function(probe, x)
			x.send({ cookie = true })
			probe.read(MAP, 2)
			local view = probe.property_invalidation_view()
			view.status, view.fields.property = "forged", 1
			helpers.assert_eq(probe.property_invalidation_view(), { status = "observed", fields = FACTS })
		end)
	end)

	helpers.it("keeps the last event of a queue", function()
		connected(function(probe, x)
			x.send({ cookie = true, body = { property = 301 } })
			x.send({ cookie = true, body = { property = 302 } })
			probe.read(MAP, 2)
			helpers.assert_eq(probe.property_invalidation_view().fields.property, 302)
			helpers.assert_eq(x.count.XFreeEventData, 2)
		end)
	end)

	helpers.it("accepts each field up to its protocol bound", function()
		local cases = { { "serial", 0 }, { "serial", 9007199254740991 }, { "time", 0 }, { "time", 4294967295 },
			{ "property", 1 }, { "property", 4294967295 }, { "deviceid", 0 }, { "deviceid", 2147483647 },
			{ "what", 0 }, { "what", 2 } }
		for _, case in ipairs(cases) do
			local name, value = case[1], case[2]
			local view = observe({ serial = name == "serial" and value or nil, body = { [name] = value } })
			helpers.assert_eq(view.status, "observed", name .. " " .. value)
			helpers.assert_eq(view.fields[name], value, name)
		end
	end)
end

local function refused_cases()
	helpers.it("does not fetch an event that is not a genuine property change", function()
		local cases = { { display = real.cast("struct _XDisplay *", 0x99) }, { send_event = 1 }, { extension = 130 },
			{ evtype = 11 }, { evtype = 1 } }
		for index, event in ipairs(cases) do
			local view, frees = observe(event, function(x)
				x.on.XGetEventData = function() error("this event must not be fetched") end
			end)
			helpers.assert_eq(view, { status = "refused", reason = "native-property-envelope-refused" }, index)
			helpers.assert_eq(frees, 0)
		end
	end)

	helpers.it("frees nothing when Xlib has no payload to lend", function()
		local view, frees = observe({}, function(x) x.on.XGetEventData = function() return 0 end end)
		helpers.assert_eq(view, { status = "refused", reason = "native-property-cookie-unavailable" })
		helpers.assert_eq(frees, 0)
	end)

	helpers.it("refuses a payload outside the protocol, and still frees it", function()
		local bodies = { { type = 34 }, { send_event = 1 }, { extension = 130 }, { evtype = 11 }, { serial = 78 },
			{ time = 4294967296 }, { property = 0 }, { property = 4294967296 }, { deviceid = -1 }, { what = 3 }, { what = -1 } }
		for index, body in ipairs(bodies) do
			local view, frees = observe({ body = body })
			helpers.assert_eq(view, { status = "refused", reason = "native-property-scalars-refused" }, index)
			helpers.assert_eq(frees, 1, index)
		end
		local view = observe({ serial = 9007199254740992, body = { serial = 9007199254740992 } })
		helpers.assert_eq(view.reason, "native-property-scalars-refused", "a serial Lua cannot hold exactly")
	end)

	helpers.it("frees a payload that carries no data", function()
		local view, frees = observe({}, function(x)
			x.on.XGetEventData = function() return 1 end
			x.on.XFreeEventData = function() end
		end)
		helpers.assert_eq(view, { status = "refused", reason = "native-property-scalars-refused" })
		helpers.assert_eq(frees, 1)
	end)
end

--- Reads one event whose handling retires the probe.
local function retire_during(hooks, reason, remaining)
	connected(function(probe, x)
		x.send({ cookie = true })
		x.send({ cookie = true })
		hooks(x, probe)
		local receipt, why = probe.read(MAP, 2)
		helpers.assert_nil(receipt)
		helpers.assert_eq(why, reason)
		helpers.assert_eq(x.count.XNextEvent, 1, "the second event is left alone")
		helpers.assert_eq(x:leaks(), remaining)
		probe.close()
		helpers.assert_eq(x:leaks(), remaining, "a second close changes nothing")
	end)
end

local function custody_cases()
	helpers.it("keeps the display when it cannot tell whether a payload was lent", function()
		for _, acquire in ipairs({ function() error("native failure") end, function() return 2 end }) do
			retire_during(function(x) x.on.XGetEventData = acquire end,
				"native-cookie-acquisition-unresolved", "context,display")
			connected(function(probe, x)
				x.send({ cookie = true })
				x.on.XGetEventData = acquire
				probe.read(MAP, 2)
				helpers.assert_eq(select(2, probe.read(MAP, 2)), "native-cookie-retirement-pending", "it closed itself")
			end)
		end
	end)

	helpers.it("keeps the display when a payload was not given back", function()
		for _, free in ipairs({ function() error("native failure") end, function() return 1 end }) do
			retire_during(function(x) x.on.XFreeEventData = free end,
				"native-cookie-release-unresolved", "context,cookie,display")
		end
	end)

	helpers.it("opens nothing over a connection whose payload is unresolved", function()
		connected(function(probe, x)
			x.send({ cookie = true })
			x.on.XFreeEventData = function() return 1 end
			probe.read(MAP, 2)
			helpers.assert_eq(probe.property_invalidation_view(),
				{ status = "retiring", reason = "native-cookie-retirement-pending" })
			helpers.assert_eq(select(2, probe.read(MAP, 2)), "native-cookie-retirement-pending")
			helpers.assert_eq(#x.opened, 1)
		end)
	end)

	helpers.it("frees the payload, then closes, when closed while it is lent", function()
		for _, name in ipairs({ "XGetEventData", "XFreeEventData" }) do
			retire_during(function(x, probe)
				x.on[name] = function(default, ...)
					local answer = default(...)
					probe.close()
					return answer
				end
			end, "native-property-owner-retired", "")
		end
	end)

	helpers.it("reads nothing of a payload lent after the close", function()
		connected(function(probe, x)
			local casts = {}
			x.send({ cookie = true })
			x.on.XGetEventData = function(default, ...)
				local answer = default(...)
				probe.close()
				x.on.cast = function(cast, name, ...) casts[#casts + 1] = name return cast(name, ...) end
				return answer
			end
			probe.read(MAP, 2)
			helpers.assert_eq(casts, {})
		end)
	end)

	helpers.it("fetches nothing when closed while it looks at the envelope", function()
		retire_during(function(x, probe)
			x.on.cast = function(default, ...)
				probe.close()
				return default(...)
			end
			x.on.XGetEventData = function() error("this event must not be fetched") end
		end, "native-property-envelope-refused", "")
	end)
end

helpers.describe("xkb source probe: property change", observed_cases)
helpers.describe("xkb source probe: refused property event", refused_cases)
helpers.describe("xkb source probe: payload custody", custody_cases)
