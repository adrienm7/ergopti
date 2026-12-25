--- tests/unit/platform/system/test_tray_host_probe_calls_mut.lua

--- ==============================================================================
--- MODULE: Tray host probe: what it asks the session, call by call
--- DESCRIPTION:
--- status_notifier_host.lua had no test of its own: tray/host_check.lua was
--- tested over a stubbed probe. These cases run the real probe over recorded
--- libgio and libX11 doubles and state each bus call, each X11 read, every
--- release and every refusal the user's log would show.
--- ==============================================================================

local helpers = require("tests.helpers")
local Trace = require("tests.support.menu.native_trace_mut")

local GIO_NAMES = [[g_bus_get_sync g_dbus_connection_call_sync g_variant_new_string g_variant_new_tuple
	g_variant_get_child_value g_variant_get_variant g_variant_get_boolean g_variant_is_of_type g_variant_type_new
	g_variant_type_free g_variant_unref g_error_free g_object_unref g_dbus_connection_get_unique_name]]
local X11_NAMES = "XOpenDisplay XDefaultScreen XInternAtom XGetSelectionOwner XCloseDisplay"

--- A GVariant double.
--- @param name string
--- @param fields table|nil { child?, boolean? }
--- @return table
local function variant(name, fields)
	local value = fields or {}
	value.name = name
	return value
end

--- The reply NameHasOwner gives.
--- @param owned boolean
--- @return table
local function owner_reply(owned)
	return variant("owner-reply", { child = variant("owner-value", { boolean = owned and 1 or 0 }) })
end

--- The reply Properties.Get gives: a tuple holding a variant holding a value.
--- @param boolean integer|nil nil for a value that is not a boolean.
--- @return table
local function host_reply(boolean)
	return variant("host-reply", { child = variant("host-variant", { child = variant("host-value", { boolean = boolean }) }) })
end

--- A session: what the bus and the X server answer.
--- @param session table { bus_error?, no_connection?, replies?, errors?, unique?, display?, no_display?, atom?, owner?,
---   refused?, cdef_error? }
--- @param body function Receives the loaded probe and the trace.
--- @return any
local function in_session(session, body)
	local trace = Trace.new()
	local connection = { name = "bus" }
	local display = { name = "display" }
	local replies, errors = session.replies or {}, session.errors or {}
	local gio = Trace.library(trace, GIO_NAMES, {
		g_bus_get_sync = function(_, _, slot)
			if session.bus_error then slot[0] = { name = "bus-error", message = session.bus_error } end
			if session.no_connection then return nil end
			return connection
		end,
		g_variant_new_string = function(text) return { name = "'" .. text .. "'" } end,
		g_variant_new_tuple = function(children, count)
			local parts = {}
			for index = 0, count - 1 do parts[#parts + 1] = Trace.render(children[index]) end
			return { name = "<" .. table.concat(parts, " ") .. ">" }
		end,
		g_dbus_connection_call_sync = function(_, _, _, _, method, _, _, _, _, _, slot)
			if errors[method] then slot[0] = { name = method .. "-error", message = errors[method] } return nil end
			return replies[method]
		end,
		g_variant_get_child_value = function(value, index) return index == 0 and value.child or nil end,
		g_variant_get_variant = function(value) return value.child end,
		g_variant_type_new = function(text) return { name = "type-" .. text } end,
		g_variant_is_of_type = function(value, kind) return kind.name == "type-b" and value.boolean and 1 or 0 end,
		g_variant_get_boolean = function(value) return value.boolean end,
		g_dbus_connection_get_unique_name = function() return session.unique end,
	})
	local x11 = Trace.library(trace, X11_NAMES, {
		XOpenDisplay = function() return not session.no_display and display or nil end,
		XDefaultScreen = function() return 3 end,
		XInternAtom = function() return session.atom or 0 end,
		XGetSelectionOwner = function() return session.owner or 0 end,
	})
	local ffi = {
		cdef = function(text)
			trace.cdef = text
			trace.say("cdef")
			if session.cdef_error then error(session.cdef_error, 0) end
		end,
		load = function(name)
			trace.call("load", name)
			if (session.refused or {})[name] then error("cannot open " .. name, 0) end
			return name == "gio.test" and gio or x11
		end,
		new = function(kind, count)
			trace.call("new", kind, count)
			return { name = "slot" }
		end,
		string = function(text)
			assert(type(text) == "string", "ffi.string reads a NULL pointer")
			return text
		end,
	}
	return Trace.with(package.loaded, {
		ffi = ffi,
		["_generated.native_runtime"] = { x11 = "x11.test", network_runtime = { libraries = { gio = "gio.test" } } },
		["core.timing.engine.timings"] = Trace.timings({ ["ui.tray_host_bus_timeout_ms"] = 1234 }),
	}, function()
		local probe = helpers.fresh_module("tray.adapters.status_notifier_host")
		return Trace.with(os, { getenv = function(name)
			trace.call("getenv", name)
			return name == "DISPLAY" and session.display or nil
		end }, function()
			return Trace.without_new_globals(function() return body(probe, trace) end)
		end)
	end)
end

--- Runs one probe and gives its answers and its trace.
--- @param session table
--- @return table answers { facts, reason, lines }
local function probe_in(session)
	return in_session(session, function(probe, trace)
		local facts, reason = probe.probe()
		return { facts = facts, reason = reason, lines = trace.take() }
	end)
end

local BIND_LINES = { "cdef", 'load("gio.test")', 'load("x11.test")' }

--- Expected lines after the binding's.
--- @param ... string
--- @return table
local function after_bind(...)
	local lines = {}
	for index, line in ipairs(BIND_LINES) do lines[index] = line end
	for _, line in ipairs({ ... }) do lines[#lines + 1] = line end
	return lines
end




-- ==============================================
-- ==============================================
-- ======= 1/ The session bus ===================
-- ==============================================
-- ==============================================

helpers.describe("tray host probe: the watcher and its host", function()
	helpers.it("(probe-calls) asks for the watcher, then for its host, and releases every reply", function()
		local got = probe_in({ replies = { NameHasOwner = owner_reply(true), Get = host_reply(1) } })
		helpers.assert_eq(got.facts, { watcher = true, host = true, xembed = false })
		helpers.assert_nil(got.reason)
		helpers.assert_eq(got.lines, after_bind(
			'new("ErgoptiSniGError *[1]", nil)',
			"g_bus_get_sync(2, nil, slot)",
			'new("void *[?]", 1)',
			'g_variant_new_string("org.kde.StatusNotifierWatcher")',
			'new("ErgoptiSniGError *[1]", nil)',
			"g_variant_new_tuple(slot, 1)",
			'g_dbus_connection_call_sync(bus, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",'
				.. ' "NameHasOwner", <\'org.kde.StatusNotifierWatcher\'>, nil, 1, 1234, nil, slot)',
			"g_variant_get_child_value(owner-reply, 0)",
			'g_variant_type_new("b")',
			"g_variant_is_of_type(owner-value, type-b)",
			"g_variant_type_free(type-b)",
			"g_variant_get_boolean(owner-value)",
			"g_variant_unref(owner-value)",
			"g_variant_unref(owner-reply)",
			'new("void *[?]", 2)',
			'g_variant_new_string("org.kde.StatusNotifierWatcher")',
			'g_variant_new_string("IsStatusNotifierHostRegistered")',
			'new("ErgoptiSniGError *[1]", nil)',
			"g_variant_new_tuple(slot, 2)",
			'g_dbus_connection_call_sync(bus, "org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher",'
				.. ' "org.freedesktop.DBus.Properties", "Get",'
				.. " <'org.kde.StatusNotifierWatcher' 'IsStatusNotifierHostRegistered'>, nil, 1, 1234, nil, slot)",
			"g_variant_get_child_value(host-reply, 0)",
			"g_variant_get_variant(host-variant)",
			'g_variant_type_new("b")',
			"g_variant_is_of_type(host-value, type-b)",
			"g_variant_type_free(type-b)",
			"g_variant_get_boolean(host-value)",
			"g_variant_unref(host-value)",
			"g_variant_unref(host-variant)",
			"g_variant_unref(host-reply)",
			"g_object_unref(bus)",
			'getenv("DISPLAY")'))
	end)

	helpers.it("(probe-calls) a watcher without a registered host says so", function()
		local got = probe_in({ replies = { NameHasOwner = owner_reply(true), Get = host_reply(0) } })
		helpers.assert_eq(got.facts, { watcher = true, host = false, xembed = false })
	end)

	helpers.it("(probe-calls) no watcher is not asked about its host", function()
		local got = probe_in({ replies = { NameHasOwner = owner_reply(false), Get = host_reply(1) } })
		helpers.assert_eq(got.facts, { watcher = false, xembed = false })
		helpers.assert_eq(got.lines[#got.lines - 1], "g_object_unref(bus)")
		helpers.assert_eq(got.lines[#got.lines - 2], "g_variant_unref(owner-reply)", "nothing asked in between")
	end)

	helpers.it("(probe-calls) an unanswered or oddly typed host property leaves the host unknown", function()
		local odd = probe_in({ replies = { NameHasOwner = owner_reply(true), Get = host_reply(nil) } })
		helpers.assert_eq(odd.facts, { watcher = true, xembed = false })
		helpers.assert_eq({ odd.lines[#odd.lines - 5], odd.lines[#odd.lines - 4] },
			{ "g_variant_type_free(type-b)", "g_variant_unref(host-value)" }, "a value of another type is never read")
		local refused = probe_in({ replies = { NameHasOwner = owner_reply(true) }, errors = { Get = "no such property" } })
		helpers.assert_eq(refused.facts, { watcher = true, xembed = false })
		helpers.assert_nil(refused.reason)
		helpers.assert_eq(refused.lines[#refused.lines - 2], "g_error_free(Get-error)")
	end)

	helpers.it("(probe-calls) a refused bus call names the refusal and releases the connection", function()
		local got = probe_in({ errors = { NameHasOwner = "access denied" } })
		helpers.assert_nil(got.facts)
		helpers.assert_eq(got.reason, "NameHasOwner refused: access denied")
		helpers.assert_eq(got.lines[#got.lines - 1], "g_error_free(NameHasOwner-error)")
		helpers.assert_eq(got.lines[#got.lines], "g_object_unref(bus)")
	end)
end)

helpers.describe("tray host probe: the watcher and its host", function()
	helpers.it("(probe-calls) an unreachable session bus is a reason, never a missing tray", function()
		local refused = probe_in({ bus_error = "no address", no_connection = true, display = ":0", atom = 7, owner = 9 })
		helpers.assert_nil(refused.facts)
		helpers.assert_eq(refused.reason, "session bus unavailable: no address")
		helpers.assert_eq(refused.lines, after_bind('new("ErgoptiSniGError *[1]", nil)', "g_bus_get_sync(2, nil, slot)",
			"g_error_free(bus-error)"))
		local flagged = probe_in({ bus_error = "half open" })
		helpers.assert_eq(flagged.reason, "session bus unavailable: half open", "an error counts even beside a connection")
		local silent = probe_in({ no_connection = true })
		helpers.assert_nil(silent.facts)
		helpers.assert_eq(silent.reason, "session bus unavailable: no connection")
		helpers.assert_eq(silent.lines, after_bind('new("ErgoptiSniGError *[1]", nil)', "g_bus_get_sync(2, nil, slot)"))
	end)
end)




-- ==============================================
-- ==============================================
-- ======= 2/ The XEmbed tray ===================
-- ==============================================
-- ==============================================

helpers.describe("tray host probe: the XEmbed tray", function()

	--- The facts and the X11 part of the trace of one display.
	--- @param session table
	--- @return boolean xembed, table lines
	local function xembed_in(session)
		session.replies = { NameHasOwner = owner_reply(false) }
		local got = probe_in(session)
		local lines, reading = {}, false
		for _, line in ipairs(got.lines) do
			if reading then lines[#lines + 1] = line end
			reading = reading or line == "g_object_unref(bus)"
		end
		return got.facts.xembed, lines
	end

	helpers.it("(probe-calls) reads the owner of the default screen's tray selection", function()
		local owned, lines = xembed_in({ display = ":0", atom = 77, owner = 5 })
		helpers.assert_eq(owned, true)
		helpers.assert_eq(lines, { 'getenv("DISPLAY")', "XOpenDisplay(nil)", "XDefaultScreen(display)",
			'XInternAtom(display, "_NET_SYSTEM_TRAY_S3", 1)', "XGetSelectionOwner(display, 77)", "XCloseDisplay(display)" })
	end)

	helpers.it("(probe-calls) an unowned or never interned selection is no tray", function()
		local unowned, lines = xembed_in({ display = ":0", atom = 77, owner = 0 })
		helpers.assert_eq(unowned, false)
		helpers.assert_eq(lines[#lines], "XCloseDisplay(display)")
		local unknown, unknown_lines = xembed_in({ display = ":0", atom = 0, owner = 5 })
		helpers.assert_eq(unknown, false)
		helpers.assert_eq(unknown_lines[5], "XCloseDisplay(display)", "no owner is asked of a name nobody interned")
	end)

	helpers.it("(probe-calls) a session without X11 is never opened", function()
		local unset, unset_lines = xembed_in({ atom = 77, owner = 5 })
		helpers.assert_eq(unset, false)
		helpers.assert_eq(unset_lines, { 'getenv("DISPLAY")' })
		local empty, empty_lines = xembed_in({ display = "", atom = 77, owner = 5 })
		helpers.assert_eq(empty, false)
		helpers.assert_eq(empty_lines, { 'getenv("DISPLAY")' })
		local refused, refused_lines = xembed_in({ display = ":0", no_display = true, atom = 77, owner = 5 })
		helpers.assert_eq(refused, false)
		helpers.assert_eq(refused_lines, { 'getenv("DISPLAY")', "XOpenDisplay(nil)" })
		local absent, absent_lines = xembed_in({ display = ":0", atom = 77, owner = 5, refused = { ["x11.test"] = true } })
		helpers.assert_eq(absent, false, "a machine without libX11 still reads its bus")
		helpers.assert_eq(absent_lines, {})
	end)

end)




-- ==============================================
-- ==============================================
-- ======= 3/ The binding =======================
-- ==============================================
-- ==============================================

-- The C prototypes, from gio/gio.h, glib/gvariant.h and X11/Xlib.h: a wrong
-- width or arity corrupts the call without an error. LuaJIT lane only, the
-- one interpreter with an FFI to parse them.
local ok_ffi, ffi = pcall(require, "ffi")

if ok_ffi and ffi.typeinfo then
	helpers.it("(probe-calls) declares the C prototypes of the libraries it calls", function()
		local text = in_session({ replies = { NameHasOwner = owner_reply(false) } }, function(probe, trace)
			probe.probe()
			return trace.cdef
		end)
		local gerror = "struct{domain:uint32@0 code:int32@4 message:int8*@8}"
		helpers.assert_eq(Trace.declare(ffi, text), {
			ErgoptiSniGError = gerror,
			ErgoptiSniDisplay = "struct{}",
			g_bus_get_sync = "void*(int32, void*, " .. gerror .. "**)",
			g_dbus_connection_call_sync = "void*(void*, const int8*, const int8*, const int8*, const int8*, void*,"
				.. " void*, int32, int32, void*, " .. gerror .. "**)",
			g_variant_new_string = "void*(const int8*)",
			g_variant_new_tuple = "void*(void**, uint64)",
			g_variant_get_child_value = "void*(void*, uint64)",
			g_variant_get_variant = "void*(void*)",
			g_variant_get_boolean = "int32(void*)",
			g_variant_is_of_type = "int32(void*, const void*)",
			g_variant_type_new = "void*(const int8*)",
			g_variant_type_free = "void(void*)",
			g_variant_unref = "void(void*)",
			g_error_free = "void(" .. gerror .. "*)",
			g_object_unref = "void(void*)",
			g_dbus_connection_get_unique_name = "const int8*(void*)",
			XOpenDisplay = "struct{}*(const int8*)",
			XDefaultScreen = "int32(struct{}*)",
			XInternAtom = "uint64(struct{}*, const int8*, int32)",
			XGetSelectionOwner = "uint64(struct{}*, uint64)",
			XCloseDisplay = "int32(struct{}*)",
		})
	end)
end

helpers.describe("tray host probe: the binding", function()
	helpers.it("(probe-calls) names the watcher every tray host uses", function()
		in_session({}, function(probe) helpers.assert_eq(probe.WATCHER_NAME, "org.kde.StatusNotifierWatcher") end)
	end)

	helpers.it("(probe-calls) binds the libraries once, whichever question comes first", function()
		in_session({ unique = ":1.42", replies = { NameHasOwner = owner_reply(false) } }, function(probe, trace)
			local name, reason = probe.own_bus_name()
			helpers.assert_eq(name, ":1.42")
			helpers.assert_nil(reason)
			helpers.assert_eq(trace.take(), after_bind('new("ErgoptiSniGError *[1]", nil)', "g_bus_get_sync(2, nil, slot)",
				"g_dbus_connection_get_unique_name(bus)", "g_object_unref(bus)"))
			probe.probe()
			helpers.assert_eq(trace.take()[1], 'new("ErgoptiSniGError *[1]", nil)', "no second binding")
		end)
	end)

	helpers.it("(probe-calls) says why no library could be bound", function()
		in_session({}, function(probe)
			Trace.without_module("ffi", function()
				local facts, reason = probe.probe()
				helpers.assert_nil(facts)
				helpers.assert_eq(reason, "no LuaJIT FFI")
				local name, name_reason = probe.own_bus_name()
				helpers.assert_nil(name)
				helpers.assert_eq(name_reason, "no LuaJIT FFI")
			end)
		end)
		local refused = probe_in({ cdef_error = "syntax error near 'x'" })
		helpers.assert_nil(refused.facts)
		helpers.assert_eq(refused.reason, "ffi.cdef refused: syntax error near 'x'")
		helpers.assert_eq(refused.lines, { "cdef" })
		local missing = probe_in({ refused = { ["gio.test"] = true } })
		helpers.assert_nil(missing.facts)
		helpers.assert_eq(missing.reason, "cannot open gio.test")
	end)

	helpers.it("(probe-calls) accepts declarations another module already made", function()
		local got = probe_in({ cdef_error = "redefinition of 'ErgoptiSniGError'",
			replies = { NameHasOwner = owner_reply(false) } })
		helpers.assert_eq(got.facts, { watcher = false, xembed = false })
	end)

	helpers.it("(probe-calls) a connection without a usable name is refused", function()
		for _, unique in ipairs({ false, "" }) do
			in_session({ unique = unique or nil }, function(probe, trace)
				local name, reason = probe.own_bus_name()
				helpers.assert_nil(name)
				helpers.assert_eq(reason, "the session bus connection has no unique name")
				helpers.assert_eq(trace.lines[#trace.lines], "g_object_unref(bus)")
			end)
		end
		local cases = {
			{ session = { bus_error = "no address", no_connection = true, unique = ":1.1" }, reason = "no address",
				last = "g_error_free(bus-error)" },
			{ session = { bus_error = "half open", unique = ":1.1" }, reason = "half open", last = "g_error_free(bus-error)" },
			{ session = { no_connection = true, unique = ":1.1" }, reason = "no connection",
				last = "g_bus_get_sync(2, nil, slot)" },
		}
		for _, case in ipairs(cases) do
			in_session(case.session, function(probe, trace)
				local name, reason = probe.own_bus_name()
				helpers.assert_nil(name)
				helpers.assert_eq(reason, "session bus unavailable: " .. case.reason)
				helpers.assert_eq(trace.lines[#trace.lines], case.last)
			end)
		end
	end)
end)
