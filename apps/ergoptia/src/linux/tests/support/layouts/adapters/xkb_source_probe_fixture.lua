--- tests/support/layouts/adapters/xkb_source_probe_fixture.lua

--- ==============================================================================
--- MODULE: X Server Double For The Native Source Probe
--- DESCRIPTION:
--- Answers the libX11, libXi, libxkbcommon and libxkbcommon-x11 calls of
--- layouts/adapters/xkb_source_probe.lua from one in-memory server. Structures
--- are real LuaJIT cdata, so field offsets and integer widths stay the real ones;
--- only the library functions are Lua.
---
--- FEATURES & RATIONALE:
--- 1. Every handle a call returns is owned until the matching release: a second
---    release, or a use after it, is an error, and leaks() lists what remains.
--- 2. An event the server sent waits on the wire until a reply or XSync reads it,
---    as Xlib does, so a missing synchronization is visible.
--- 3. on[name] intercepts one native function: it receives the default answer
---    and the arguments, to refuse, throw, or act in the middle of a call.
--- ==============================================================================

local helpers = require("tests.helpers")
local real = require("ffi")

local M = {}

local PROBE = "layouts.adapters.xkb_source_probe"
local LOGGER = "core.logger.engine.shim"
local RUNTIME = "_generated.native_runtime"
local CORE_KEYBOARD = 0x100
-- The C declarations this process already holds, by their text.
local declarations = {}

local XKB_EVENT = 85
local XKB_OPCODE = 135
local XI_OPCODE = 131
local ROOT = 469
local CORE_DEVICE = 3
-- What the codec drops from a map it parsed: a type no key references.
M.UNREFERENCED = '\ttype "UNUSED" {};\n'





-- ======================================
-- ======================================
-- ======= 1/ Keymaps and handles =======
-- ======================================
-- ======================================

--- Builds the text of a small keymap.
--- @param name string Distinguishes one keymap from another.
--- @param extra string|nil Lines added to its symbols section.
--- @return string text
function M.keymap(name, extra)
	return 'xkb_keymap {\nxkb_keycodes "evdev" {\n\t<AC01> = 38;\n\talias <ALGR> = <RALT>;\n};\n'
		.. 'xkb_symbols "' .. name .. '" {\n\tname[1]="' .. name .. '";\n' .. (extra or "") .. "};\n};\n"
end

--- Names a pointer by its address, since two cdata of one address are two keys.
local function key(handle)
	return type(handle) == "cdata" and tonumber(real.cast("uintptr_t", handle)) or handle
end

--- Records a handle as owned by the caller until release().
function M.own(x, kind, handle)
	x.live[key(handle)] = { kind = kind, handle = handle }
	return handle
end

--- Fails on a handle that is not owned as that kind: never returned, or released.
function M.owned(x, kind, handle)
	local entry = x.live[key(handle)]
	if not entry or entry.kind ~= kind then
		x.misuse[#x.misuse + 1] = kind
		error("fixture: " .. kind .. " used or released while not owned", 0)
	end
	return handle
end

--- Ends the ownership of a handle.
function M.release(x, kind, handle)
	M.owned(x, kind, handle)
	x.live[key(handle)] = nil
end

--- Lists the kinds still owned, sorted, and any misuse the product caught.
--- @return string "" when each handle was released exactly once.
local function leaks(x)
	local kinds = {}
	for _, entry in pairs(x.live) do kinds[#kinds + 1] = entry.kind end
	for _, kind in ipairs(x.misuse) do kinds[#kinds + 1] = "misused " .. kind end
	table.sort(kinds)
	return table.concat(kinds, ",")
end

--- Wraps one native answer: counted, logged unless quiet, and interceptable.
function M.port(x, name, default, quiet)
	return function(...)
		x.count[name] = (x.count[name] or 0) + 1
		if not quiet then x.calls[#x.calls + 1] = name end
		local hook = x.on[name]
		if hook then return hook(default, ...) end
		return default(...)
	end
end





-- ==============================
-- ==============================
-- ======= 2/ Libraries =========
-- ==============================
-- ==============================

--- Moves what the server sent into the client queue, as any reply does.
local function read_wire(x)
	for _, event in ipairs(x.wire) do x.queue[#x.queue + 1] = event end
	x.wire = {}
end

--- Writes an XInput cookie whose body XGetEventData hands over later.
local function write_cookie(x, target, event)
	local cookie = real.cast("ErgoptiXIPropertyCookieV2 *", target)[0]
	cookie.type, cookie.serial, cookie.send_event = 35, event.serial or 77, event.send_event or 0
	cookie.display = event.display or x.display
	cookie.extension, cookie.evtype = event.extension or XI_OPCODE, event.evtype or 12
	cookie.data = nil
	x.cookie_event = event
end

local function next_event(x, target)
	local event = table.remove(x.queue, 1)
	if not event then error("fixture: XNextEvent would block", 0) end
	if event.cookie then return write_cookie(x, target, event) end
	local state = target[0].state
	state.type, state.xkb_type, state.changed = event.type or XKB_EVENT, event.kind or 0, event.changed or 0
end

local function write_state(x, state)
	for name, value in pairs(x.state) do state[0][name] = value end
end

local function window_property(x, _, root, atom, offset, length, delete, kind, ...)
	local actual, format, count, remaining, bytes = ...
	local property = x.properties[tonumber(atom)]
	x.property_request = { root = tonumber(root), offset = offset, length = length, delete = delete, kind = kind }
	if not property then return 1 end
	local data = real.new("unsigned char[?]", #property.data + 1, property.data)
	actual[0], format[0] = property.type or 31, property.format or 8
	count[0], remaining[0] = property.count or #property.data, property.remaining or 0
	bytes[0] = M.own(x, "property", data)
	return property.status or 0
end

--- Declares libX11 and its XCB bridge.
local function xlib(x)
	local lib = {}
	local function define(name, default, quiet) lib[name] = M.port(x, name, default, quiet) end
	define("XOpenDisplay", function(name)
		x.opened[#x.opened + 1] = name
		x.display = real.cast("struct _XDisplay *", 0x1000 * #x.opened)
		return M.own(x, "display", x.display)
	end)
	define("XCloseDisplay", function(display) M.release(x, "display", display) return 0 end)
	define("XkbQueryExtension", function(_, opcode, event, _, major, minor)
		x.xkb_version = { major[0], minor[0] }
		opcode[0], event[0] = XKB_OPCODE, XKB_EVENT
		return 1
	end)
	define("XkbSelectEvents", function(_, ...) x.selected_events = { ... } return 1 end)
	define("XkbSelectEventDetails", function(_, ...) x.selected_details = { ... } return 1 end)
	define("XSync", function(_, discard)
		if discard ~= 0 then x.wire = {} end
		read_wire(x)
		return 1
	end)
	define("XPending", function(display) M.owned(x, "display", display) return #x.queue end)
	define("XNextEvent", function(_, target) next_event(x, target) return 0 end)
	define("XkbGetState", function(display, device, state)
		M.owned(x, "display", display)
		if device ~= CORE_KEYBOARD then return 1 end
		read_wire(x)
		write_state(x, state)
		return 0
	end)
	define("XInternAtom", function(_, name, only_if_exists)
		return only_if_exists == 1 and x.atoms[name] or 0
	end)
	define("XDefaultRootWindow", function() return ROOT end)
	define("XGetWindowProperty", function(...) return window_property(x, ...) end)
	define("XFree", function(pointer) M.release(x, "property", pointer) return 1 end)
	return lib, { XGetXCBConnection = M.port(x, "XGetXCBConnection", function() return x.xcb end) }
end

--- Declares libXi and the libX11 calls that serve its cookies.
local function xinput(x, x11)
	x11.XQueryExtension = M.port(x, "XQueryExtension", function(_, name, opcode)
		if name ~= "XInputExtension" then return 0 end
		opcode[0] = XI_OPCODE
		return 1
	end)
	x11.XGetEventData = M.port(x, "XGetEventData", function(_, cookie)
		local body = real.new("ErgoptiXIPropertyEventV2[1]")
		local values = { type = 35, serial = 77, send_event = 0, extension = XI_OPCODE, evtype = 12,
			time = 1000, deviceid = 9, property = 300, what = 1 }
		for name, value in pairs(x.cookie_event.body or {}) do values[name] = value end
		for name, value in pairs(values) do body[0][name] = value end
		M.own(x, "cookie", body)
		cookie[0].data = body
		return 1
	end)
	x11.XFreeEventData = M.port(x, "XFreeEventData", function(_, cookie)
		M.release(x, "cookie", cookie[0].data)
	end)
	return {
		XIQueryVersion = M.port(x, "XIQueryVersion", function(_, major, minor)
			x.xi_version = { major[0], minor[0] }
			return 0
		end),
		XISelectEvents = M.port(x, "XISelectEvents", function(_, root, selected, count)
			local mask = selected[0]
			x.xi_selections[#x.xi_selections + 1] = { root = tonumber(root), count = count, device = mask.deviceid,
				bytes = mask.mask_len == 2 and { mask.mask[0], mask.mask[1] } or {} }
			return 0
		end),
	}
end

local function compile_names(x, context, names)
	local record = { paths = context.paths, log_level = context.log_level, names = {} }
	for _, field in ipairs({ "rules", "model", "layout", "variant", "options" }) do
		record.names[field] = real.string(names[0][field])
	end
	x.compiled = record
	return M.own(x, "keymap", { text = x.compiled_map or x.keymap })
end

--- Declares libxkbcommon: a parsed map loses its comments and unreferenced types.
local function xkbcommon(x)
	local lib = {}
	local function define(name, default) lib[name] = M.port(x, name, default) end
	define("xkb_context_new", function(flags)
		if flags ~= 0 then return nil end
		return M.own(x, "context", { paths = { "system" } })
	end)
	define("xkb_context_unref", function(context) M.release(x, "context", context) end)
	define("xkb_context_set_log_level", function(context, level) context.log_level = level end)
	define("xkb_context_include_path_clear", function(context) context.paths = {} end)
	define("xkb_context_include_path_append", function(context, path)
		context.paths[#context.paths + 1] = path
		return 1
	end)
	define("xkb_context_include_path_append_default", function(context)
		context.paths[#context.paths + 1] = "default"
		return 1
	end)
	define("xkb_keymap_new_from_names", function(context, names, flags)
		return flags == 0 and compile_names(x, context, names) or nil
	end)
	define("xkb_keymap_new_from_string", function(context, text, format, flags)
		M.owned(x, "context", context)
		if format ~= 1 or flags ~= 0 or text:find("unparsable", 1, true) then return nil end
		x.parsed_log_level = context.log_level
		return M.own(x, "keymap", { text = (text:gsub('\ttype "UNUSED" {};\n', ""):gsub("//[^\n]*\n", "")) })
	end)
	define("xkb_keymap_get_as_string", function(map, format)
		M.owned(x, "keymap", map)
		return format == 1 and M.own(x, "text", { text = map.text }) or nil
	end)
	define("xkb_keymap_unref", function(map) M.release(x, "keymap", map) end)
	define("xkb_keymap_num_layouts", function(map) M.owned(x, "keymap", map) return x.groups end)
	return lib
end

local function xkbcommon_x11(x)
	return {
		xkb_x11_setup_xkb_extension = M.port(x, "xkb_x11_setup_xkb_extension", function(xcb, major, minor, flags)
			return xcb == x.xcb and major == 1 and minor == 0 and flags == 0 and 1 or 0
		end),
		xkb_x11_get_core_keyboard_device_id = M.port(x, "xkb_x11_get_core_keyboard_device_id",
			function() return CORE_DEVICE end),
		xkb_x11_keymap_new_from_device = M.port(x, "xkb_x11_keymap_new_from_device", function(context, _, device, flags)
			M.owned(x, "context", context)
			if flags ~= 0 then return nil end
			read_wire(x)
			return M.own(x, "keymap", { text = (x.device_maps or {})[device] or x.keymap })
		end),
	}
end





-- ==================================
-- ==================================
-- ======= 3/ Installation ==========
-- ==================================
-- ==================================

--- Declares the ffi module: real layouts, fake libraries, owned texts.
local function fake_ffi(x, libraries)
	local fake = { sizeof = real.sizeof, typeof = real.typeof, offsetof = real.offsetof,
		abi = real.abi, arch = "x64", C = {} }
	fake.cdef = M.port(x, "cdef", function(text)
		-- Each fresh probe declares again what one process may declare only once,
		-- and each refused redeclaration would fill LuaJIT's bounded type table.
		if declarations[text] then return end
		declarations[text] = true
		local declared, detail = pcall(real.cdef, text)
		if not declared and not tostring(detail):find("redefin", 1, true) then error(detail, 0) end
	end, true)
	fake.load = M.port(x, "load", function(name)
		x.loaded[#x.loaded + 1] = name
		return libraries[name] or error("fixture: no library " .. tostring(name), 0)
	end, true)
	fake.new = M.port(x, "new", real.new, true)
	fake.cast = M.port(x, "cast", real.cast, true)
	fake.string = M.port(x, "string", function(pointer, size)
		if type(pointer) ~= "table" then return real.string(pointer, size) end
		return M.owned(x, "text", pointer).text
	end, true)
	fake.C.free = M.port(x, "free", function(pointer)
		-- malloc'd by the library, whatever it holds: a text or a raw reply.
		local entry = x.live[key(pointer)]
		M.release(x, entry and entry.kind == "reply" and "reply" or "text", pointer)
	end)
	return fake
end

--- Creates the server state and its libraries.
local function new_server(options)
	local x = { calls = {}, count = {}, on = {}, live = {}, misuse = {}, opened = {}, loaded = {}, wire = {},
		queue = {}, xi_selections = {}, atoms = {}, properties = {}, logs = 0, groups = 2, xcb = { xcb = true },
		display_name = options.display_name or ":7", wayland = false, keymap = M.keymap("us"),
		state = { group = 0, mods = 0, base_mods = 0, latched_mods = 0, locked_mods = 0 } }
	x.leaks = leaks
	--- Publishes the RMLVO names the server keeps on its root window.
	function x.publish_names(...)
		x.atoms._XKB_RULES_NAMES = 40
		x.properties[40] = { data = table.concat({ ... }, "\0") .. "\0" }
	end
	x.x11, x.bridge = xlib(x)
	x.xkb, x.xkb11 = xkbcommon(x), xkbcommon_x11(x)
	local libraries = { ["libX11.fake"] = x.x11, ["libX11-xcb.fake"] = x.bridge, ["libxkbcommon.fake"] = x.xkb,
		["libxkbcommon-x11.fake"] = x.xkb11 }
	x.runtime = { x11 = "libX11.fake", x11_xcb = "libX11-xcb.fake", xkbcommon = "libxkbcommon.fake",
		xkbcommon_x11 = "libxkbcommon-x11.fake" }
	if options.xi then
		x.xi = xinput(x, x.x11)
		x.runtime.xi, libraries["libXi.fake"] = "libXi.fake", x.xi
	end
	x.ffi = fake_ffi(x, libraries)
	--- Sends one notification, seen by the client at its next reply.
	function x.send(event) x.wire[#x.wire + 1] = event end
	--- Replaces the server's keymap, which it announces as XkbMapNotify.
	function x.replace_keymap(text) x.keymap = text x.send({ kind = 1 }) end
	--- Replaces the state, which it announces as XkbStateNotify.
	function x.change_state(values, changed)
		for name, value in pairs(values) do x.state[name] = value end
		x.send({ kind = 2, changed = changed })
	end
	return x
end

--- Runs a body against a fresh probe bound to a fresh server, then restores all.
--- @param options table|nil { xi = declare libXi, display_name = string }
--- @param body function(probe, x)
function M.with(options, body)
	local x = new_server(options or {})
	local restore = helpers.keep_loaded({ "ffi", LOGGER, RUNTIME, PROBE })
	local DisplayServer = require("core.ui.engine.display_server")
	local is_wayland, getenv = DisplayServer.is_wayland, os.getenv
	local logger = helpers.make_logger_stub()
	logger.info = function() x.logs = x.logs + 1 if x.on.log then x.on.log(x.logs) end end
	package.loaded.ffi, package.loaded[LOGGER], package.loaded[RUNTIME] = x.ffi, logger, x.runtime
	DisplayServer.is_wayland = function() return x.wayland end
	os.getenv = function(name) -- luacheck: ignore
		if name == "DISPLAY" then return x.display_name end
		return getenv(name)
	end
	local ok, failure = pcall(function()
		local probe = helpers.fresh_module(PROBE)
		x.probe = probe
		body(probe, x)
	end)
	DisplayServer.is_wayland, os.getenv = is_wayland, getenv -- luacheck: ignore
	restore()
	if not ok then error(failure, 0) end
end

return M
