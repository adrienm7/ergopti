--- tests/unit/platform/system/test_session_signals_watch.lua

--- ==============================================================================
--- MODULE: Watching logind On The System Bus
--- DESCRIPTION:
--- The watch subscribes to logind's three signals through GIO and calls back
--- when one of them ends the session. The FFI and its callback are the real
--- ones; only the bus behind GIO is scripted, so no case needs a system bus.
--- ==============================================================================

-- Only LuaJIT, which the driver runs on, has the native calls this file models.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local ffi = require("ffi")
local Signals = require("platform.system.session_signals")

local CONNECTION = "the system bus"

--- A C string that lives as long as the returned value.
local function c_string(text) return ffi.new("char[?]", #text + 1, text) end

--- Watches a scripted bus.
--- @param bus table { no_gio, no_connection, refusal = an error, subscribe = function(index) -> id }
--- @param on_end function|nil
--- @return boolean subscribed, table seen What GIO and GLib were asked.
local function watch(bus, on_end)
	local seen = { subscriptions = {}, freed = {}, errors = {}, declared = "" }
	local gio = {
		g_bus_get_sync = function(kind, cancellable, slot)
			seen.kind, seen.cancellable = kind, cancellable
			if bus.refusal then slot[0] = bus.refusal end
			if not bus.no_connection then return CONNECTION end
			return nil
		end,
		g_dbus_connection_set_exit_on_close = function(connection, exits) seen.exits = { connection, exits } end,
		g_dbus_connection_signal_subscribe = function(connection, sender, iface, member, path, first, flags, callback)
			seen.subscriptions[#seen.subscriptions + 1] = { connection = connection, sender = sender, iface = iface,
				member = member, path = path, first = first, flags = flags }
			seen.callback = callback
			return bus.subscribe and bus.subscribe(#seen.subscriptions) or 5
		end,
	}
	local glib = {
		g_error_free = function(failure) seen.errors[#seen.errors + 1] = failure end,
		g_variant_print = function(value, annotate) seen.annotate = annotate; return ffi.cast("char *", value) end,
		g_free = function(memory) seen.freed[#seen.freed + 1] = ffi.string(ffi.cast("char *", memory)) end,
	}
	local scripted = setmetatable({
		load = function(name)
			seen.library = name
			if bus.no_gio then error("cannot open shared object file") end
			return gio
		end,
		cdef = function(text) seen.declared = seen.declared .. text; return ffi.cdef(text) end,
	}, { __index = ffi })
	return Signals.watch(scripted, glib, on_end or function() end), seen
end

helpers.describe("logind watch: the subscription", function()
	helpers.it("listens to a sleep, a lock and a session's own locked hint", function()
		local subscribed, seen = watch({})
		helpers.assert_eq(subscribed, true)
		helpers.assert_eq(seen.library, "libgio-2.0.so.0", "the library every distribution ships, not its development name")
		helpers.assert_eq(seen.kind, 1, "GIO's system bus, where logind is")
		helpers.assert_eq(seen.exits, { CONNECTION, 0 }, "a bus that restarts does not end the process")
		local logind, from = "org.freedesktop.login1", { connection = CONNECTION, sender = "org.freedesktop.login1", flags = 0 }
		local expected = {
			{ iface = logind .. ".Manager", member = "PrepareForSleep" }, { iface = logind .. ".Session", member = "Lock" },
			{ iface = "org.freedesktop.DBus.Properties", member = "PropertiesChanged", first = logind .. ".Session" },
		}
		for _, subscription in ipairs(expected) do
			for key, value in pairs(from) do subscription[key] = value end
		end
		helpers.assert_eq(seen.subscriptions, expected)
		helpers.assert_eq(#seen.errors, 0, "no error to release")
	end)

	helpers.it("declares to the FFI every function it calls", function()
		local _, seen = watch({})
		for _, name in ipairs({ "g_bus_get_sync", "g_dbus_connection_signal_subscribe", "g_variant_print", "g_free",
			"g_dbus_connection_set_exit_on_close" }) do
			helpers.assert_contains(seen.declared, name .. "(")
		end
	end)

	helpers.it("tells the caller when nothing will be heard", function()
		local subscribed, seen = watch({ no_gio = true })
		helpers.assert_eq(subscribed, false, "no GIO")
		helpers.assert_nil(seen.kind)
		local refusal = ffi.cast("void *", c_string("no such bus"))
		subscribed, seen = watch({ no_connection = true, refusal = refusal })
		helpers.assert_eq(subscribed, false, "no system bus")
		helpers.assert_eq(#seen.errors, 1, "GLib's error is released")
		helpers.assert_true(seen.errors[1] == refusal, "that very error")
		helpers.assert_eq(#seen.subscriptions, 0)
		helpers.assert_eq(watch({ no_connection = true }), false, "no bus and no reason")
		subscribed, seen = watch({ subscribe = function(index) return index == 2 and 0 or 9 end })
		helpers.assert_eq(subscribed, false, "one signal refused")
		helpers.assert_eq(#seen.subscriptions, 2)
	end)
end)

helpers.describe("logind watch: a signal", function()
	helpers.it("calls back on what ends the session, and releases what it printed", function()
		local ended = 0
		local _, seen = watch({}, function() ended = ended + 1 end)
		local cases = {
			{ "Lock", "()", 1 }, { "PrepareForSleep", "(false,)", 1 }, { "PrepareForSleep", "(true,)", 2 },
			{ "PropertiesChanged", "('org.freedesktop.login1.Session', {'LockedHint': <true>}, @as [])", 3 },
			{ "PropertiesChanged", "('org.freedesktop.login1.Session', {'IdleHint': <true>}, @as [])", 3 },
		}
		for index, case in ipairs(cases) do
			local member, parameters = c_string(case[1]), c_string(case[2])
			seen.callback(nil, nil, nil, nil, member, ffi.cast("void *", parameters), nil)
			helpers.assert_eq(ended, case[3], case[1] .. " " .. case[2])
			helpers.assert_eq(seen.freed[index], case[2])
			helpers.assert_eq(seen.annotate, 0, "printed without type annotations, as the signals are read")
		end
	end)

	helpers.it("survives a callback that raises", function()
		local calls = 0
		local _, seen = watch({}, function() calls = calls + 1; error("the listener is gone") end)
		local member, parameters = c_string("Lock"), c_string("()")
		for _ = 1, 2 do seen.callback(nil, nil, nil, nil, member, ffi.cast("void *", parameters), nil) end
		helpers.assert_eq(calls, 2, "the next signal is still heard")
	end)
end)
