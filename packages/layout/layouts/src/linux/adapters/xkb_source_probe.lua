--- layouts/adapters/xkb_source_probe.lua

--- ==============================================================================
--- MODULE: Native X11 Physical Source Qualification
--- DESCRIPTION:
--- Owns a lazy native connection and acknowledges the actual server keymap and
--- group before conditional shortcut acquisition or delivery. XKB event receipts
--- fence away-and-back changes. There is no competing timer or layout watcher.
--- ==============================================================================

local M = {}
local number_row_sources = setmetatable({}, { __mode = "k" })
local asynchronous_number_row_sources = setmetatable({}, { __mode = "k" })
local DisplayServer = require("core.ui.engine.display_server")
local Logger = require("core.logger.engine.shim")
local LOG = "layouts.adapters.xkb_source_probe"
local Runtime = require("_generated.native_runtime")

local _native, _connection, _display_name = nil, nil, nil
local receiving_controllers = setmetatable({}, { __mode = "k" })
local original_receiving_capture = nil
-- Which C declarations of the receiving source this process already holds.
local receiving_declared = {}
local _retiring_connection, _construction, _closing, _binding = nil, nil, nil, nil
local _property_facts = { status = "unavailable", reason = "native-xi-undeclared" }
local _generation, _last_keymap, _last_group = 0, nil, nil
local _locked_generation, _last_locked = 0, nil
local _input_generation, _last_input = 0, nil
local _last_canonical_keymap = nil
local _last_expected, _last_canonical_expected = nil, nil
-- Replaced by a new table at each XkbNewKeyboardNotify and XkbMapNotify event: any
-- change of the core keyboard's keymap reaches this connection as one of them.
local _keymap_events = nil
-- The keymap text read() last downloaded, on which connection and at which
-- keymap event: while neither moved, the server still holds that keymap,
-- and read() reuses the text instead of downloading and serializing it again
-- (about 0.6 ms of every injected press on an idle Xvfb, more on a busy server).
local _downloaded = { connection = nil, events = nil, text = nil }
local CORE_KEYBOARD = 0x100
local GROUP_COMPONENTS = 0xf0
local LOCKED_COMPONENT = 0x8
local INPUT_COMPONENTS = 0xf -- Effective, depressed, latched and locked masks.
local OBSERVED_COMPONENTS = GROUP_COMPONENTS + INPUT_COMPONENTS
local SOURCE_EVENTS = 0x7





-- =========================================
-- =========================================
-- ======= 1/ Native connection ============
-- =========================================
-- =========================================

--- Declares property invalidation only; the original XKB event buffer is unchanged.
local function declare_property_abi(ffi)
	local declared = pcall(ffi.cdef, [[
		typedef struct {
			int type; unsigned long serial; int send_event; struct _XDisplay *display;
			int extension, evtype; unsigned int cookie; void *data;
		} ErgoptiXIPropertyCookieV2;
		typedef struct {
			int type; unsigned long serial; int send_event; struct _XDisplay *display;
			int extension, evtype; unsigned long time; int deviceid;
			unsigned long property; int what;
		} ErgoptiXIPropertyEventV2;
		typedef struct { int deviceid, mask_len; unsigned char *mask; } ErgoptiXIPropertyMaskV2;
		int XQueryExtension(struct _XDisplay *, const char *, int *, int *, int *);
		int XIQueryVersion(struct _XDisplay *, int *, int *);
		int XISelectEvents(struct _XDisplay *, unsigned long, ErgoptiXIPropertyMaskV2 *, int);
		int XGetEventData(struct _XDisplay *, ErgoptiXIPropertyCookieV2 *);
		void XFreeEventData(struct _XDisplay *, ErgoptiXIPropertyCookieV2 *);
	]])
	local complete = pcall(function()
		assert(ffi.sizeof("ErgoptiXIPropertyCookieV2") <= ffi.sizeof("ErgoptiXkbEvent"))
		ffi.typeof("ErgoptiXIPropertyEventV2")
		ffi.typeof("ErgoptiXIPropertyMaskV2")
		assert(ffi.offsetof("ErgoptiXIPropertyEventV2", "property") > ffi.offsetof("ErgoptiXIPropertyEventV2", "deviceid"))
	end)
	return (declared or complete) and complete
end

--- Accepts Lua test ports or FFI function/function-pointer ctypes, never handles.
--- Symbol resolution and type conversion are protected by the binding caller.
local function required_port(ffi, owner, name)
	local port = owner[name]
	if type(port) == "function" then return port end
	if type(port) == "cdata" and port ~= nil then
		local signature = tostring(ffi.typeof(port))
		if signature:match("^ctype<[^{}()]+%([^()]*%)>$")
			or signature:match("^ctype<[^{}()]+%(%*%)%([^()]*%)>$") then return port end
	end
	return nil
end

--- Captures all construction, queue and cookie cleanup ports before any open.
--- @return table|nil ports nil when one of them cannot be called.
local function resolve_ports(native)
	local ffi = native.ffi
	local specs = {
		{ "open", native.x11, "XOpenDisplay" }, { "close", native.x11, "XCloseDisplay" },
		{ "query_xkb", native.x11, "XkbQueryExtension" },
		{ "select_xkb", native.x11, "XkbSelectEvents" },
		{ "select_details", native.x11, "XkbSelectEventDetails" },
		{ "xcb", native.bridge, "XGetXCBConnection" },
		{ "setup", native.xkb11, "xkb_x11_setup_xkb_extension" },
		{ "context", native.xkb, "xkb_context_new" }, { "unref", native.xkb, "xkb_context_unref" },
		{ "sync", native.x11, "XSync" }, { "pending", native.x11, "XPending" },
		{ "next", native.x11, "XNextEvent" }, { "new", ffi, "new" }, { "cast", ffi, "cast" },
	}
	if native.xi then
		for _, spec in ipairs({
			{ "query_xi", native.x11, "XQueryExtension" }, { "root", native.x11, "XDefaultRootWindow" },
			{ "version_xi", native.xi, "XIQueryVersion" }, { "select_xi", native.xi, "XISelectEvents" },
			{ "get", native.x11, "XGetEventData" }, { "free", native.x11, "XFreeEventData" },
		}) do table.insert(specs, spec) end
	end
	local ports = { specs = specs }
	for _, spec in ipairs(specs) do
		local port = required_port(ffi, spec[2], spec[3])
		if not port then return nil end
		ports[spec[1]] = port
	end
	return ports
end

--- Whether every captured port is still the one its library answers with.
local function ports_current(native)
	local called, current = pcall(function()
		for _, spec in ipairs(native.ports.specs) do
			if spec[2][spec[3]] ~= native.ports[spec[1]] then return false end
		end
		return true
	end)
	return called and current == true
end

local function bind_native()
	if _native then return _native end
	local ok, ffi = pcall(require, "ffi")
	if not ok then return nil, "native-ffi-unavailable" end
	local declared, detail = pcall(ffi.cdef, [[
		struct _XDisplay;
		struct xcb_connection_t;
		struct xkb_context;
		struct xkb_keymap;
		typedef struct {
			unsigned char group, locked_group;
			unsigned short base_group, latched_group;
			unsigned char mods, base_mods, latched_mods, locked_mods, compat_state;
			unsigned char grab_mods, compat_grab_mods, lookup_mods, compat_lookup_mods;
			unsigned short ptr_buttons;
		} ErgoptiXkbState;
		typedef struct {
			int type; unsigned long serial; int send_event; struct _XDisplay *display;
			unsigned long time; int xkb_type; int device; unsigned int changed;
			int group, base_group, latched_group, locked_group;
			unsigned int mods, base_mods, latched_mods, locked_mods;
			int compat_state;
			unsigned char grab_mods, compat_grab_mods, lookup_mods, compat_lookup_mods;
			int ptr_buttons; unsigned char keycode; char event_type, req_major, req_minor;
		} ErgoptiXkbStateEvent;
		typedef union { long pad[24]; ErgoptiXkbStateEvent state; } ErgoptiXkbEvent;
		struct _XDisplay *XOpenDisplay(const char *display);
		int XCloseDisplay(struct _XDisplay *display);
		unsigned long XDefaultRootWindow(struct _XDisplay *display);
		unsigned long XInternAtom(struct _XDisplay *display, const char *name, int only_if_exists);
		int XGetWindowProperty(struct _XDisplay *, unsigned long, unsigned long, long, long, int,
			unsigned long, unsigned long *, int *, unsigned long *, unsigned long *, unsigned char **);
		int XFree(void *pointer);
		struct ErgoptiNumberRowNames { const char *rules, *model, *layout, *variant, *options; };
		void xkb_context_set_log_level(struct xkb_context *context, int level);
		void xkb_context_include_path_clear(struct xkb_context *context);
		int xkb_context_include_path_append(struct xkb_context *context, const char *path);
		int xkb_context_include_path_append_default(struct xkb_context *context);
		struct xkb_keymap *xkb_keymap_new_from_names(struct xkb_context *, const struct ErgoptiNumberRowNames *, int);
		unsigned int xkb_keymap_num_layouts(struct xkb_keymap *keymap);
		int XSync(struct _XDisplay *display, int discard);
		int XPending(struct _XDisplay *display);
		int XNextEvent(struct _XDisplay *display, ErgoptiXkbEvent *event);
		int XkbQueryExtension(struct _XDisplay *, int *, int *, int *, int *, int *);
		int XkbGetState(struct _XDisplay *, unsigned int, ErgoptiXkbState *);
		int XkbSelectEvents(struct _XDisplay *, unsigned int, unsigned int, unsigned int);
		int XkbSelectEventDetails(struct _XDisplay *, unsigned int, unsigned int, unsigned long, unsigned long);
		struct xcb_connection_t *XGetXCBConnection(struct _XDisplay *display);
		int xkb_x11_setup_xkb_extension(struct xcb_connection_t *, unsigned short, unsigned short, int,
			unsigned short *, unsigned short *, unsigned char *, unsigned char *);
		int xkb_x11_get_core_keyboard_device_id(struct xcb_connection_t *);
		struct xkb_keymap *xkb_x11_keymap_new_from_device(struct xkb_context *, struct xcb_connection_t *, int, int);
		struct xkb_context *xkb_context_new(int flags);
		void xkb_context_unref(struct xkb_context *context);
		void xkb_keymap_unref(struct xkb_keymap *keymap);
		struct xkb_keymap *xkb_keymap_new_from_string(struct xkb_context *, const char *, int, int);
		char *xkb_keymap_get_as_string(struct xkb_keymap *keymap, int format);
		void free(void *pointer);
	]])
	if not declared and not tostring(detail):find("redefin") then return nil, "native-declarations-refused" end
	local bound, native = pcall(function()
		return { ffi = ffi, x11 = ffi.load(Runtime.x11), bridge = ffi.load(Runtime.x11_xcb),
			xkb = ffi.load(Runtime.xkbcommon), xkb11 = ffi.load(Runtime.xkbcommon_x11), bit = require("bit") }
	end)
	if not bound then return nil, "native-x11-libraries-unavailable" end
	local xi_name = rawget(Runtime, "xi")
	if xi_name ~= nil then
		if type(xi_name) ~= "string" or xi_name == "" then return nil, "native-xi-declaration-refused" end
		if not declare_property_abi(ffi) then return nil, "native-xi-declarations-refused" end
		local xi_bound, xi = pcall(ffi.load, xi_name)
		if not xi_bound or xi == nil then return nil, "native-xi-library-unavailable" end
		native.xi = xi
	end
	local resolved, ports = pcall(resolve_ports, native)
	if not resolved or not ports then return nil, "native-required-ports-refused" end
	native.ports = ports
	_native = native
	return native
end

--- Binding cannot recursively publish a second bundle during symbol lookup.
local function bind()
	if _binding then return nil, "native-binding-busy" end
	local attempt, previous = {}, _native
	_binding = attempt
	local called, native, reason = pcall(bind_native)
	local current = _binding == attempt and not attempt.cancelled
	_binding = nil
	if not called or not current then _native = previous; return nil, "native-binding-refused" end
	return native, reason
end

--- Whether a native release took its handle back, answering what it should.
local function given_back(release, handle, expected)
	local called, answer = pcall(release, handle)
	return called and answer == expected
end

--- Keeps the physical Display alive until drain/cookie/cleanup custody is settled.
--- Closing admission spans Logger sinks even after the retired roster is cleared.
local function finish_retirement(connection)
	if connection.receiving then
		for controller in pairs(connection.receiving) do
			if controller.retire() ~= true then return end
		end
	end
	if _closing or connection.draining or connection.borrowed ~= 0 or connection.cookie_debt
		or connection.cleanup_debt or connection.acquisition_debt then return end
	_closing = true
	-- A release that failed is never tried again: the connection stays retired.
	if (connection.context ~= nil and not given_back(connection.unref_context, connection.context, nil))
		or not given_back(connection.close_display, connection.display, 0) then
		connection.cleanup_debt, _closing = true, nil
		return
	end
	_retiring_connection = nil
	pcall(Logger.info, LOG, "Closed the native X11 source connection.")
	_closing = nil
end

--- Internal retirement preserves an exact ongoing construction attempt.
local function retire_published()
	local connection = _connection
	_connection, _display_name, _last_keymap, _last_group = nil, nil, nil, nil
	-- A read still running must not match the map of a server it has left.
	_last_canonical_keymap = nil
	_property_facts = { status = "unavailable", reason = "native-property-connection-retired" }
	if connection then connection.retired = true; _retiring_connection = connection end
	if _retiring_connection then
		finish_retirement(_retiring_connection)
		if _retiring_connection then
			_property_facts = { status = "retiring", reason = "native-cookie-retirement-pending" }
		end
	end
end

--- Public close cancels unpublished construction; returned handles are disposed
--- after the active call unwinds, never guessed absent during that call.
function M.close()
	if _binding then _binding.cancelled = true end
	if _construction then _construction.cancelled = true end
	retire_published()
end

local function construction_current(native, attempt)
	local current = ports_current(native)
	return current and _construction == attempt and not attempt.cancelled
		and _closing == nil and _retiring_connection == nil and _connection == nil
end

local function abandon_construction(connection)
	if connection.display ~= nil or connection.acquisition_debt then
		_retiring_connection = connection
		finish_retirement(connection)
		if _retiring_connection then
			_property_facts = { status = "retiring", reason = "native-construction-retirement-pending" }
		end
	end
end

local function connect(native, display_name)
	if _construction or _closing then return nil, "native-connection-busy" end
	if _retiring_connection then return nil, "native-cookie-retirement-pending" end
	if _connection and _display_name == display_name then return _connection end
	local ports = native.ports
	local connection = { native = native, borrowed = 0,
		unref_context = ports.unref, close_display = ports.close,
		get_cookie = ports.get, free_cookie = ports.free, cast = ports.cast,
		sync = ports.sync, pending = ports.pending, next_event = ports.next }
	local attempt = {}
	_construction = attempt
	if _connection then retire_published() end
	--- Ends the construction once it is no longer the one in progress.
	local function still_ours()
		if not construction_current(native, attempt) then error(attempt) end
	end
	local called, reason = pcall(function()
		still_ours()
		local opened, display = pcall(ports.open, display_name)
		if not opened then connection.acquisition_debt = true; return "native-display-acquisition-unresolved" end
		if display == nil then return "native-display-unavailable" end
		connection.display = display
		local opcode, event, failure = ports.new("int[1]"), ports.new("int[1]"), ports.new("int[1]")
		local major, minor = ports.new("int[1]", 1), ports.new("int[1]", 0)
		still_ours()
		if ports.query_xkb(display, opcode, event, failure, major, minor) == 0 then return "native-xkb-unavailable" end
		still_ours()
		local xcb = ports.xcb(display)
		still_ours()
		if xcb == nil or ports.setup(xcb, 1, 0, 0, nil, nil, nil, nil) == 0 then return "native-xkb-connection-unavailable" end
		connection.xcb = xcb
		still_ours()
		local allocated, context = pcall(ports.context, 0)
		if not allocated then connection.acquisition_debt = true; return "native-context-acquisition-unresolved" end
		if context == nil then return "native-context-unavailable" end
		connection.context = context
		still_ours()
		if ports.select_xkb(display, CORE_KEYBOARD, SOURCE_EVENTS, SOURCE_EVENTS) == 0 then return "native-source-events-unavailable" end
		still_ours()
		if ports.select_details(display, CORE_KEYBOARD, 2, OBSERVED_COMPONENTS, OBSERVED_COMPONENTS) == 0 then return "native-source-events-unavailable" end
		if native.xi then
			local extension, xi_event, xi_error = ports.new("int[1]"), ports.new("int[1]"), ports.new("int[1]")
			local xi_major, xi_minor = ports.new("int[1]", 2), ports.new("int[1]", 0)
			local mask = ports.new("unsigned char[2]")
			mask[1] = 16 -- XI_PropertyEvent (12), native XI2.h bit; no input event selection.
			local selected = ports.new("ErgoptiXIPropertyMaskV2[1]")
			selected[0].deviceid, selected[0].mask_len, selected[0].mask = 0, 2, mask -- XIAllDevices.
			still_ours()
			if ports.query_xi(display, "XInputExtension", extension, xi_event, xi_error) == 0 then return "native-property-events-unavailable" end
			still_ours()
			if ports.version_xi(display, xi_major, xi_minor) ~= 0 or tonumber(xi_major[0]) < 2 then return "native-property-events-unavailable" end
			still_ours()
			local root = ports.root(display)
			still_ours()
			if ports.select_xi(display, root, selected, 1) ~= 0 then return "native-property-events-unavailable" end
			connection.xi_opcode = tonumber(extension[0])
		end
		connection.event_base = tonumber(event[0])
		connection.xkb_opcode = tonumber(opcode[0])
		still_ours()
	end)
	if not called or reason then
		abandon_construction(connection)
		_construction = nil
		if called then return nil, reason end
		return nil, reason == attempt and "native-construction-owner-retired" or "native-construction-refused"
	end
	_connection, _display_name = connection, display_name
	_property_facts = { status = "unavailable", reason = connection.xi_opcode and "native-property-unobserved" or "native-xi-undeclared" }
	_generation = _generation + 1
	_locked_generation, _last_locked = _locked_generation + 1, nil
	_input_generation, _last_input = _input_generation + 1, nil
	local logged = pcall(Logger.info, LOG, "Opened the native X11 source connection with group and keymap event ownership.")
	local ports_match = ports_current(native)
	local current = logged and ports_match and _construction == attempt and not attempt.cancelled
		and _connection == connection and not connection.retired and _retiring_connection == nil and _closing == nil
	if not current then
		retire_published()
		_construction = nil
		return nil, "native-construction-owner-retired"
	end
	_construction = nil
	return connection
end




-- =========================================
-- =========================================
-- ======= 2/ Acknowledged receipts ========
-- =========================================
-- =========================================

--- Checks an unsigned native value before any lossy Lua-number conversion.
local function scalar_unsigned(value, maximum)
	if value > maximum then return nil end
	return tonumber(value)
end

local function connection_current(native, connection)
	local current = ports_current(native)
	return current and _connection == connection and not connection.retired
		and not connection.cookie_debt
		and connection.draining == true and _retiring_connection == nil and _construction == nil and _closing == nil
end

--- Borrows only the original Display and frees exactly once after successful get.
--- Initialized scalar copies are detached; payload.display is deliberately unread.
local function property_cookie(native, connection, event)
	local cookie = connection.cast("ErgoptiXIPropertyCookieV2 *", event)
	if not connection_current(native, connection)
		or tonumber(cookie[0].type) ~= 35 or cookie[0].display ~= connection.display
		or tonumber(cookie[0].send_event) ~= 0 or tonumber(cookie[0].extension) ~= connection.xi_opcode
		or tonumber(cookie[0].evtype) ~= 12 then return nil, "native-property-envelope-refused" end
	connection.borrowed = connection.borrowed + 1
	local fetched, acquired = pcall(connection.get_cookie, connection.display, cookie)
	if not fetched or (acquired ~= 0 and acquired ~= 1) then
		M.close() -- What is still borrowed keeps the display open.
		return nil, "native-cookie-acquisition-unresolved"
	end
	if acquired == 0 then
		connection.borrowed = connection.borrowed - 1
		return nil, "native-property-cookie-unavailable"
	end
	local copied, facts = pcall(function()
		if not connection_current(native, connection) or cookie[0].data == nil then return nil end
		local body = connection.cast("ErgoptiXIPropertyEventV2 *", cookie[0].data)[0]
		-- libXi wireToPropertyEvent initializes these fields, not payload.display.
		if tonumber(body.type) ~= 35 or tonumber(body.send_event) ~= 0
			or tonumber(body.extension) ~= connection.xi_opcode or tonumber(body.evtype) ~= 12
			or body.serial ~= cookie[0].serial then return nil end
		local serial = scalar_unsigned(body.serial, 9007199254740991)
		local time = scalar_unsigned(body.time, 4294967295)
		local property = scalar_unsigned(body.property, 4294967295)
		local device, what = tonumber(body.deviceid), tonumber(body.what)
		if not serial or not time or not property or property == 0 or device < 0
			or (what ~= 0 and what ~= 1 and what ~= 2) then return nil end
		return { serial = serial, time = time, property = property, deviceid = device, what = what }
	end)
	-- No exception/refusal path after acquired=1 bypasses this original free.
	local freed, free_value = pcall(connection.free_cookie, connection.display, cookie)
	if not freed or free_value ~= nil then
		M.close()
		return nil, "native-cookie-release-unresolved"
	end
	connection.borrowed = connection.borrowed - 1
	if not connection_current(native, connection) then return nil end
	if not copied or not facts then return nil, "native-property-scalars-refused" end
	return facts
end

--- Counts every notification the server sent so far.
--- @param replied boolean|nil True right after a reply, which the server sends
---   after them: they are queued already, without a synchronizing round trip.
--- @return boolean drained, string|nil reason
local function drain(native, connection, replied)
	if connection.draining or connection.retired or connection.cookie_debt then return false, "native-queue-unavailable" end
	connection.draining = true
	local called, reason = pcall(function()
		if not replied then connection.sync(connection.display, 0) end
		local event = native.ports.new("ErgoptiXkbEvent[1]")
		while connection_current(native, connection) and connection.pending(connection.display) > 0 do
			if not connection_current(native, connection) then return end
			connection.next_event(connection.display, event)
			if not connection_current(native, connection) then return end
		local state = event[0].state
		if tonumber(state.type) == connection.event_base then
			local kind = tonumber(state.xkb_type)
			if kind == 0 or kind == 1 or (kind == 2 and native.bit.band(tonumber(state.changed), GROUP_COMPONENTS) ~= 0) then
				_generation = _generation + 1
			end
			if kind == 0 or kind == 1 then _keymap_events = {} end
			if connection.receiving and (kind == 0 or kind == 1
				or (kind == 2 and native.bit.band(tonumber(state.changed), GROUP_COMPONENTS + LOCKED_COMPONENT) ~= 0)) then
				connection.receiving_revision = {}
			end
			if kind == 0 or kind == 1 or (kind == 2 and native.bit.band(tonumber(state.changed), LOCKED_COMPONENT) ~= 0) then
				_locked_generation = _locked_generation + 1
			end
			if kind == 0 or kind == 1 or (kind == 2 and native.bit.band(tonumber(state.changed), INPUT_COMPONENTS) ~= 0) then
				_input_generation = _input_generation + 1
			end
		end
			if connection.xi_opcode and tonumber(state.type) == 35 then
				local outer = connection.cast("ErgoptiXIPropertyCookieV2 *", event)
				local kind = tonumber(outer[0].evtype)
				local facts, refusal
				if connection.receiving and (kind == 1 or kind == 11) then
					-- XI_DeviceChanged / XI_HierarchyChanged. No dynamic class/info
					-- array is interpreted; any genuine event invalidates the census.
					if outer[0].display ~= connection.display or tonumber(outer[0].extension) ~= connection.xi_opcode
						or tonumber(outer[0].send_event) ~= 0 then return "native-output-cookie-refused" end
					connection.borrowed = connection.borrowed + 1
					local obtained, status = pcall(connection.get_cookie, connection.display, outer)
					local clean = obtained and status == 0
					if obtained and status == 1 then
						local released, result = pcall(connection.free_cookie, connection.display, outer)
						clean = released and result == nil
					end
					connection.borrowed = connection.borrowed - 1
					connection.receiving_revision = {}
					if not clean then connection.cookie_debt = true; return "native-output-cookie-unresolved" end
				else
					facts, refusal = property_cookie(native, connection, event)
					connection.receiving_revision = {}
				end
				if not connection_current(native, connection) then return refusal or "native-property-owner-retired" end
				_property_facts = facts and { status = "observed", fields = facts } or { status = "refused", reason = refusal }
			end
		end
	end)
	local current = connection_current(native, connection)
	connection.draining = false
	if connection.retired then finish_retirement(connection) end
	if not called then
		if _connection == connection then _property_facts = { status = "refused", reason = "native-queue-observation-refused" } end
		return false, "native-queue-observation-refused"
	end
	if not current or reason then return false, reason or "native-queue-owner-retired" end
	return true
end

--- Detached invalidation observations only; no native epoch or capability grant.
--- @return table Detached status/reason and optional scalar fields.
function M.property_invalidation_view()
	local result = { status = _property_facts.status, reason = _property_facts.reason }
	if _property_facts.fields then
		result.fields = {}
		for key, value in pairs(_property_facts.fields) do result.fields[key] = value end
	end
	return result
end

--- Orders complete alias declarations without changing any alias name or target,
--- and blanks the group names. The codec preserves declaration order, which
--- differs between X11 and xkbcomp.
local function ordered_aliases(text)
	local result, sections = text:gsub("(xkb_keycodes[^\n]*{\n)(.-)(\n};)", function(header, body, footer)
		body = body .. "\n"
		local aliases = {}
		-- Native serializers align alias columns; only horizontal spacing is syntax.
		local declaration = "\talias[ \t]+<[^<>\n]+>[ \t]+=[ \t]+<[^<>\n]+>;\n"
		for line in body:gmatch(declaration) do aliases[#aliases + 1] = line end
		table.sort(aliases)
		local index = 0
		body = body:gsub(declaration, function()
			index = index + 1
			return aliases[index]
		end)
		return header .. body .. footer:sub(2)
	end)
	if sections ~= 1 then return nil end
	-- A group name types nothing, and xkbcomp prints a name byte at or above
	-- 0x80 as a sign-extended octal escape that libxkbcommon reads back as other
	-- bytes: a layout named « bépo » or « Français — Ergopti » never matched its
	-- printed copy, and every key press it was asked to type was refused.
	return (result:gsub('(\n[ \t]*name%[%a*%d+%][ \t]*=[ \t]*)"[^\n]*";', '%1"";'))
end

M._ordered_aliases = ordered_aliases

--- Projects native serialization through the capture owner's exact parser codec.
--- X11 may retain unreferenced types and interprets that a parsed map omits.
local function canonical_keymap(native, connection, text)
	local keymap = native.xkb.xkb_keymap_new_from_string(connection.context, text, 1, 0)
	if keymap == nil then return nil end
	local bytes = native.xkb.xkb_keymap_get_as_string(keymap, 1)
	local canonical = bytes ~= nil and native.ffi.string(bytes) or nil
	if bytes ~= nil then native.ffi.C.free(bytes) end
	native.xkb.xkb_keymap_unref(keymap)
	return canonical and ordered_aliases(canonical) or nil
end

--- Asks the X server checked XInput and XKB requests over the connection the probe
--- already owns. hold, release and debt are that connection's own accounting: a
--- request holds the display until its answer or its discard, and debt() ends the
--- receiving source for good, so nothing here needs a second flag for either.
--- @param owner_current function Whether the receiving source still stands.
--- @param hold function () -> boolean, release function (), debt function (record).
--- @return table|nil checked { query_device, query_property, select_xkb, poll,
---   cancel, current, retirement_ready }, nil on an ABI it does not know.
local function build_checked_xi(ffi, native, connection, owner_current, hold, release, debt)
	if not ffi.abi("le") or not ffi.abi("64bit")
		or (ffi.arch ~= "x64" and ffi.arch ~= "arm64") then return nil end
	if not receiving_declared.checked then
		ffi.cdef([[
			typedef struct { void *iov_base; size_t iov_len; } ErgoptiIovec107;
			typedef struct {
				size_t count; void *ext; uint8_t opcode, isvoid;
			} ErgoptiXcbRequest107;
			struct xcb_generic_error_t;
			uint64_t xcb_send_request64(struct xcb_connection_t *, int, ErgoptiIovec107 *, const ErgoptiXcbRequest107 *);
			int xcb_poll_for_reply64(struct xcb_connection_t *, uint64_t, void **, struct xcb_generic_error_t **);
			void xcb_discard_reply64(struct xcb_connection_t *, uint64_t);
			int xcb_connection_has_error(struct xcb_connection_t *);
		]])
		receiving_declared.checked = true
	end
	if ffi.sizeof("ErgoptiIovec107") ~= 16 or ffi.offsetof("ErgoptiIovec107", "iov_len") ~= 8
		or ffi.sizeof("ErgoptiXcbRequest107") ~= 24 or ffi.offsetof("ErgoptiXcbRequest107", "ext") ~= 8
		or ffi.offsetof("ErgoptiXcbRequest107", "opcode") ~= 16 then return nil end
	-- libxcb is an actual DT_NEEDED dependency of already declared xkb11.
	-- No new ffi.load, soname fallback, queue owner, display or input poller.
	local handle = native.xkb11
	local ports = { send = handle.xcb_send_request64,
		poll = handle.xcb_poll_for_reply64, discard = handle.xcb_discard_reply64,
		error = handle.xcb_connection_has_error,
		free = ffi.C.free, new = ffi.new, string = ffi.string, cast = ffi.cast }
	local xi_opcode, xkb_opcode, xcb = connection.xi_opcode, connection.xkb_opcode, connection.xcb
	local busy = false
	local function current()
		local called, value = pcall(function()
			return handle.xcb_send_request64 == ports.send and handle.xcb_poll_for_reply64 == ports.poll
				and handle.xcb_discard_reply64 == ports.discard
				and handle.xcb_connection_has_error == ports.error and ffi.C.free == ports.free
				and ffi.new == ports.new and ffi.string == ports.string and ffi.cast == ports.cast
				and owner_current()
		end)
		return called and value == true
	end
	--- Drops the interest in a request whose answer will not be read.
	local function discard(request)
		local called, answer = pcall(ports.discard, xcb, request.sequence)
		if not called or answer ~= nil then debt(request) end
	end
	--- Gives one block of libxcb back.
	local function free(pointer)
		if pointer == nil then return end
		local called, answer = pcall(ports.free, pointer)
		if not called or answer ~= nil then debt(pointer) end
	end
	-- A read past the end of the bytes raises, which refuses the whole reply.
	local function u16(bytes, offset)
		return bytes:byte(offset + 1) + bytes:byte(offset + 2) * 256
	end
	local function u32(bytes, offset) return u16(bytes, offset) + u16(bytes, offset + 2) * 65536 end
	local function p16(n) return string.char(n % 256, math.floor(n / 256)) end
	local function p32(n) return p16(n % 65536) .. p16(math.floor(n / 65536)) end
	--- Sends one request.
	--- @return table|nil request nil when no answer is awaited.
	local function send(opcode, bytes, major, isvoid)
		if busy or major < 128 or major > 255 then return nil end
		busy = true
		if not hold() then busy = false; return nil end
		local request = { isvoid = isvoid, opcode = opcode }
		local called, sent = pcall(function()
			if ports.error(xcb) ~= 0 then return false end
			-- libxcb 1.17.0 xcb_out.c: RAW skips extension-cache/length rewriting.
			-- Bind the whole short wire header to the original negotiated opcode.
			bytes = string.char(major, opcode) .. p16(#bytes / 4) .. bytes:sub(5)
			request.bytes = ports.new("unsigned char[?]", #bytes + 1, bytes)
			-- Zeroed by LuaJIT: the last vector stays empty, for libxcb's padding.
			request.vector = ports.new("ErgoptiIovec107[4]")
			request.vector[2].iov_base, request.vector[2].iov_len = request.bytes, #bytes
			request.descriptor = ports.new("ErgoptiXcbRequest107[1]")
			request.descriptor[0].count, request.descriptor[0].ext = 2, nil
			request.descriptor[0].opcode, request.descriptor[0].isvoid = opcode, isvoid and 1 or 0
			if not current() then return false end
			-- CHECKED|RAW=3; vector[-2] and vector[-1] are allocated and retained.
			request.sequence = ports.send(xcb, 3, request.vector + 2, request.descriptor)
			if request.sequence == 0 then return false end
			request.awaited = true
			return ports.error(xcb) == 0 and current()
			-- No new flush/wait. The original Probe queue drive owns XSync and
			-- thus its existing local-X11 synchronous transport posture.
		end)
		busy = false
		if not called then
			-- A throwing send may have enqueued a request without returning its sequence.
			debt(request)
			return nil
		end
		if sent then return request end
		if request.awaited then discard(request) end
		release()
		return nil
	end
	--- Asks for one device, or for all of them (0, XIAllDevices): no ID guesses.
	local function query_device(device)
		return send(48, "\0\0\0\0" .. p16(device) .. p16(0), xi_opcode, false)
	end
	local function query_property(device, atom)
		-- Native protocol Atom is CARD32; delete=false, type=XA_STRING, offset=0,
		-- length=256 words gives at most 1024 bytes, never a write or delete.
		return send(59, "\0\0\0\0" .. p16(device) .. "\0\0" .. p32(atom) .. p32(31) .. p32(0) .. p32(256), xi_opcode, false)
	end
	local function select_xkb(device)
		-- XKBproto.h xkbSelectEventsReq16 / XKB.h minor1, masks7/255.
		-- No Xlib asynchronous error handler or guessed public Xlib structure.
		return send(1, "\0\0\0\0" .. p16(device) .. p16(7) .. p16(0) .. p16(7)
			.. p16(255) .. p16(255), xkb_opcode, true)
	end
	--- Reads one XIKeyClass: its key codes as a set, nil when malformed.
	local function key_class(bytes, position, words)
		local keys = u16(bytes, position + 6)
		if keys > 768 or words ~= 2 + keys then return nil end
		local set = {}
		for index = 1, keys do
			local code = u32(bytes, position + 4 + index * 4)
			if set[code] then return nil end
			set[code] = true
		end
		return set
	end
	local function devices(bytes)
		local count = u16(bytes, 8)
		if count > 128 then return nil end
		local result, seen, position = {}, {}, 32
		for _ = 1, count do
			local id, use, attachment = u16(bytes, position), u16(bytes, position + 2), u16(bytes, position + 4)
			local classes, name_length = u16(bytes, position + 6), u16(bytes, position + 8)
			local enabled = bytes:byte(position + 11)
			if id == 0 or seen[id] or use < 1 or use > 5 or classes > 128 or name_length > 1024
				or (enabled ~= 0 and enabled ~= 1) then return nil end
			seen[id] = true
			local device = { id = id, use = use, attachment = attachment, enabled = enabled == 1, key_sources = {} }
			position = position + 12 + math.floor((name_length + 3) / 4) * 4
			for _ = 1, classes do
				local kind, words, source = u16(bytes, position), u16(bytes, position + 2), u16(bytes, position + 4)
				if words < 2 then return nil end
				if kind == 0 then
					if device.key_sources[source] then return nil end
					local set = key_class(bytes, position, words)
					if not set then return nil end
					device.key_sources[source] = set
				end
				position = position + words * 4
			end
			result[#result + 1] = device
		end
		return position == #bytes and result or nil
	end
	local function property(bytes)
		local kind, remaining, count = u32(bytes, 8), u32(bytes, 12), u32(bytes, 16)
		local format = bytes:byte(21)
		if kind == 0 and remaining == 0 and count == 0 and format == 0 and #bytes == 32 then return { absent = true } end
		if kind ~= 31 or remaining ~= 0 or format ~= 8 or count > 1024
			or #bytes ~= 32 + math.floor((count + 3) / 4) * 4 then return nil end
		local path = bytes:sub(33, 32 + count)
		if not path:match("^/dev/input/event[0-9]+$") then return nil end
		return { path = path }
	end
	--- What a complete reply holds, nil when it does not answer the request.
	local function answer(request, reply)
		if request.isvoid then return reply == nil end
		if reply == nil then return nil end
		local copied, fields = pcall(function()
			local prefix = ports.string(reply, 32)
			local words = u32(prefix, 4)
			if prefix:byte(1) ~= 1 or prefix:byte(2) ~= request.opcode
				or u16(prefix, 2) ~= tonumber(ports.cast("uint16_t", request.sequence))
				or words > 4096 then return nil end
			local bytes = ports.string(reply, 32 + words * 4)
			if request.opcode == 48 then return devices(bytes) end
			return property(bytes)
		end)
		return copied and fields
	end
	--- Reads the answer of a request, which is consumed unless this one waits.
	--- @return any fields Falsy for a refusal, true for a confirmed subscription.
	--- @return boolean|nil waiting True while the server has not answered yet.
	local function poll(request)
		if busy then return nil end
		busy = true
		local allocated, reply_slot, failure_slot = pcall(function()
			return ports.new("void *[1]"), ports.new("struct xcb_generic_error_t *[1]")
		end)
		if not allocated then busy = false; return nil end -- Still awaited: cancel() takes it back.
		local called, value = pcall(ports.poll, xcb, request.sequence, reply_slot, failure_slot)
		local reply, failure = reply_slot[0], failure_slot[0]
		local usable = called and failure == nil and ports.error(xcb) == 0 and current()
		if usable and value == 0 and reply == nil then busy = false; return nil, true end
		-- libxcb answers a checked void request 1 with neither reply nor error, only
		-- once its sequence is completed. Original XSync drives that boundary.
		local fields = usable and value == 1 and answer(request, reply)
		request.awaited = false
		free(reply)
		if failure ~= reply then free(failure) end
		if not called then debt(request) elseif value ~= 1 then discard(request) end
		release()
		busy = false
		return fields, false
	end
	--- Takes back a request nobody will poll any more, once.
	local function cancel(request)
		if not request.awaited then return end
		request.awaited = false
		discard(request)
		release()
	end
	return { query_device = query_device, query_property = query_property,
		select_xkb = select_xkb, retirement_ready = function() return not busy end,
		poll = poll, cancel = cancel, current = current }
end

--- Finds the X device of the writer's own keyboard, by the kernel node each device
--- names, and looks at both twice. It grants no output.
--- @param checked table build_checked_xi()'s requests.
--- @param writer table The private ports of the original Writer capability.
--- @param atom number The Device Node property.
--- @return table association { start, drive, retire, current, retirement_ready };
---   drive() runs only on the existing Hook pump.
local function build_output_association(checked, writer, atom, hold, release, debt)
	local ALL_DEVICES = 0
	local busy, retired = false, true -- Until start() holds the display.
	local request, step               -- What the server was asked, and what reads its answer.
	local candidates, index, masters
	local nodes, selected, node, path, observed = {}, nil, nil, nil, nil
	local function current()
		local called, value = pcall(function()
			return not retired and (node == nil or writer.current(node) == true) and checked.current()
		end)
		return called and value == true
	end
	--- Gives back the request, the nodes and the display, once.
	local function retire()
		if retired then return end
		retired = true
		if request then checked.cancel(request) end
		for position = #nodes, 1, -1 do
			if not given_back(writer.retire, nodes[position], true) then debt(nodes[position]) end
		end
		if not given_back(writer.closed, nil, true) then debt(nodes) end
		release()
	end
	--- Whether two answers describe one device with the same keys of its own.
	local function same_device(a, b)
		if a.id ~= b.id or a.use ~= b.use or a.attachment ~= b.attachment or a.enabled ~= b.enabled then return false end
		local before, after = a.key_sources[a.id], b.key_sources[b.id]
		for key in pairs(before) do if after[key] ~= true then return false end end
		for key in pairs(after) do if before[key] ~= true then return false end end
		return true
	end
	--- Waits for the answer of one request.
	local function ask(asked, read)
		request, step = asked, read
		return asked ~= nil
	end
	local function on_second_property(property)
		if property.path ~= path then return false end
		observed = { device = selected.id, attachment = selected.attachment, path = path }
		return true
	end
	local function on_second_look(devices)
		if #devices ~= 1 or not same_device(selected, devices[1]) then return false end
		return ask(checked.query_property(selected.id, atom), on_second_property)
	end
	local on_property
	--- Asks the next candidate for its node, or the only match for a second look.
	local function advance()
		index = index + 1
		if candidates[index] then return ask(checked.query_property(candidates[index].id, atom), on_property) end
		if #nodes ~= 1 then return false end
		local keys = selected.key_sources[selected.id]
		if selected.id > 127 or selected.attachment > 127 or not masters[selected.attachment] or not keys then return false end
		for code = 10, 19 do if keys[code] ~= true then return false end end
		return ask(checked.query_device(selected.id), on_second_look)
	end
	on_property = function(property)
		if not property.absent then
			local found, disposition = writer.acquire_path(property.path)
			if found then
				nodes[#nodes + 1] = found -- Retain before any observer.
				if disposition ~= "matched" then return false end
				selected, node, path = candidates[index], found, property.path
			elseif disposition ~= "nonmatch" then
				return false
			end
		end
		return advance()
	end
	local function on_devices(devices)
		candidates, index, masters = {}, 0, {}
		for _, device in ipairs(devices) do
			if device.use == 2 and device.enabled then masters[device.id] = true end
			-- Test association for every enabled keyboard slave, including IDs
			-- outside xkbcommon's narrower range. Never hide a second match.
			if device.use == 4 and device.enabled then candidates[#candidates + 1] = device end
		end
		return advance()
	end
	--- Asks for the devices.
	--- @return boolean started
	local function start()
		if not hold() then return false end
		retired = false
		return ask(checked.query_device(ALL_DEVICES), on_devices)
	end
	--- Takes one step.
	--- @return table|nil facts { device, attachment, path } once both looks agree.
	--- @return boolean|nil going Without facts: whether a later drive may find them.
	local function drive()
		if busy then return nil end
		busy = true -- Before the writer is asked: a retirement from its answer waits.
		local still = current()
		if observed or not still then
			busy = false
			return still and observed or nil
		end
		local called, going = pcall(function()
			local fields, waiting = checked.poll(request)
			return waiting or (fields and step(fields))
		end)
		local kept = called and going and current()
		if not kept then retire() end
		busy = false
		if not kept then return nil end
		return observed, true
	end
	return { start = start, drive = drive, retire = retire, current = current,
		retirement_ready = function() return not busy end }
end

--- Lends the selected device's and its master's map, over the same borrowed
--- display, XCB connection and context. No cached or core-only map can substitute
--- for the selected slave/master join.
--- @param association table build_output_association()'s, started.
--- @param drain function () -> boolean, input_epoch function () -> number.
--- @return table map { inspect, current }
local function build_receiving_map(ffi, native, connection, association, drain, hold, release, debt, input_epoch)
	if not receiving_declared.map then
		ffi.cdef([[
			struct xkb_state;
			struct xkb_state *xkb_x11_state_new_from_device(struct xkb_keymap *, struct xcb_connection_t *, int32_t);
			void xkb_state_unref(struct xkb_state *);
			unsigned int xkb_state_serialize_mods(struct xkb_state *, int);
			unsigned int xkb_state_serialize_layout(struct xkb_state *, int);
			unsigned int xkb_keymap_mod_get_index(struct xkb_keymap *, const char *);
			size_t strnlen(const char *, size_t);
		]])
		receiving_declared.map = true
	end
	local ports = { keymap = native.xkb11.xkb_x11_keymap_new_from_device,
		state = native.xkb11.xkb_x11_state_new_from_device,
		core = native.xkb11.xkb_x11_get_core_keyboard_device_id,
		map_unref = native.xkb.xkb_keymap_unref, state_unref = native.xkb.xkb_state_unref,
		map_text = native.xkb.xkb_keymap_get_as_string, map_parse = native.xkb.xkb_keymap_new_from_string, mod_index = native.xkb.xkb_keymap_mod_get_index,
		mods = native.xkb.xkb_state_serialize_mods, layout = native.xkb.xkb_state_serialize_layout,
		free = ffi.C.free, length = ffi.C.strnlen, string = ffi.string }
	local lease = nil -- The running inspection: what it borrowed, in order.
	local function current()
		local called, value = pcall(function()
			return native.xkb11.xkb_x11_keymap_new_from_device == ports.keymap
				and native.xkb11.xkb_x11_state_new_from_device == ports.state
				and native.xkb11.xkb_x11_get_core_keyboard_device_id == ports.core
				and native.xkb.xkb_keymap_unref == ports.map_unref and native.xkb.xkb_state_unref == ports.state_unref
				and native.xkb.xkb_keymap_get_as_string == ports.map_text
				and native.xkb.xkb_keymap_new_from_string == ports.map_parse and native.xkb.xkb_keymap_mod_get_index == ports.mod_index
				and native.xkb.xkb_state_serialize_mods == ports.mods and native.xkb.xkb_state_serialize_layout == ports.layout
				and ffi.C.free == ports.free and ffi.C.strnlen == ports.length and ffi.string == ports.string
				and association.current()
		end)
		return called and value == true
	end
	local function uint(value, maximum)
		return type(value) == "number" and value >= 0 and value % 1 == 0 and value <= maximum
	end
	--- Borrows one native object until the end of the inspection.
	local function borrow(give_back, port, ...)
		if not current() then return nil end
		local called, value = pcall(port, ...)
		if not called then debt(lease); return nil end
		if value == nil then return nil end
		lease[#lease + 1] = { value = value, give_back = give_back }
		return value
	end
	local function text(map)
		local pointer = borrow(ports.free, ports.map_text, map, 1)
		if not pointer then return nil end
		local size = tonumber(ports.length(pointer, 1048577))
		if size == 0 or size > 1048576 then return nil end
		return ports.string(pointer, size)
	end
	-- Both sides go through the same parse and serialization: libxkbcommon
	-- 1.13 drops the types a parsed map never references, so a raw text
	-- and its own reparsed copy no longer compare equal.
	local function project(raw)
		if not raw then return nil end
		local parsed = borrow(ports.map_unref, ports.map_parse, connection.context, raw, 1, 0)
		local rendered = parsed and text(parsed)
		return rendered and ordered_aliases(rendered) or nil
	end
	--- The state of the acknowledged map, with the objects it was read from.
	local function scope_of(expected_map, expected_groups)
		local facts = association.drive()
		if not facts then return nil end
		if tonumber(ports.core(connection.xcb)) ~= facts.attachment then return nil end
		local slave = borrow(ports.map_unref, ports.keymap, connection.context, connection.xcb, facts.device, 0)
		local master = borrow(ports.map_unref, ports.keymap, connection.context, connection.xcb, facts.attachment, 0)
		if not slave or not master then return nil end
		local slave_map, master_map = project(text(slave)), project(text(master))
		local acknowledged = project(expected_map)
		if not acknowledged or slave_map ~= acknowledged or master_map ~= acknowledged then return nil end
		local state = borrow(ports.state_unref, ports.state, master, connection.xcb, facts.attachment)
		if not state then return nil end
		local group = tonumber(ports.layout(state, 128))
		local depressed, latched, locked = tonumber(ports.mods(state, 1)), tonumber(ports.mods(state, 2)), tonumber(ports.mods(state, 4))
		local shift, lock = tonumber(ports.mod_index(master, "Shift")), tonumber(ports.mod_index(master, "Lock"))
		if not uint(group, expected_groups - 1) or not uint(depressed, 4294967295)
			or not uint(latched, 4294967295) or not uint(locked, 4294967295)
			or not uint(shift, 31) or not uint(lock, 31) then return nil end
		return { keymap = master, state = state, group = group, raw_map = master_map,
			depressed = depressed, latched = latched, locked = locked, shift_mask = 2 ^ shift,
			caps = math.floor(locked / (2 ^ lock)) % 2 == 1, device = facts.device, attachment = facts.attachment }
	end
	--- Lends the receiving scope to a callback, for the time of its call.
	--- @param receive function (scope, current) -> any
	--- @return any|nil result What the callback answered, nil when anything moved.
	local function inspect(expected_map, expected_groups, receive)
		if lease or type(expected_map) ~= "string" or expected_map == ""
			or not uint(expected_groups, 255) or expected_groups == 0 or type(receive) ~= "function" then return nil end
		local own = {}
		lease = own
		if not hold() then lease = nil; return nil end
		local called, result = pcall(function()
			if not drain() then return nil end
			local observed_input_epoch = input_epoch()
			local scope = scope_of(expected_map, expected_groups)
			if not scope then return nil end
			-- This current predicate is valid only within this retained buffer scope.
			local function scoped_current()
				return lease == own and input_epoch() == observed_input_epoch and current()
			end
			if not scoped_current() then return nil end
			local value = receive(scope, scoped_current)
			if not drain() or not scoped_current() then return nil end
			return value
		end)
		for index = #own, 1, -1 do
			if not given_back(own[index].give_back, own[index].value, nil) then debt(own) end
		end
		release()
		lease = nil
		if not called or not current() then return nil end
		return result
	end
	return { inspect = inspect, current = current }
end

--- The downloaded keymap text while no keymap notification was counted since.
--- @param connection table
--- @return string|nil text
local function reusable_keymap(connection)
	return _downloaded.connection == connection and _downloaded.events == _keymap_events and _downloaded.text or nil
end

--- Reads the state and its keymap in one round trip, which each typed character
--- pays for. The state's reply comes after every notification that precedes it:
--- once those are counted, a text none of them outdated is the server's keymap.
--- @param state cdata ErgoptiXkbState[1], filled.
--- @return string|nil text nil to read the keymap again, string|nil reason nothing can be read.
local function read_at_one_reply(native, connection, state)
	if not reusable_keymap(connection) then return nil end
	if native.x11.XkbGetState(connection.display, CORE_KEYBOARD, state) ~= 0 then return nil, "native-group-unavailable" end
	local drained, reason = drain(native, connection, true)
	if not drained then return nil, reason end
	return reusable_keymap(connection)
end

--- Reads actual native server state, requiring the capture owner's exact map.
--- @param expected string Canonical serialization of the loaded native keymap.
--- @param groups integer Number of groups in that loaded native keymap.
--- @return table|nil receipt { group, generation, backend, observed_current }.
--- @return string|nil reason Native qualification refusal.
--- The core keyboard's keymap text from the server, reused while no keymap
--- notification was drained since it was downloaded (see _downloaded).
--- @return string|nil text, string|nil reason
local function download_keymap(native, connection)
	local reused = reusable_keymap(connection)
	if reused then return reused end
	local events = _keymap_events
	local device = native.xkb11.xkb_x11_get_core_keyboard_device_id(connection.xcb)
	if device < 0 then return nil, "native-keyboard-unavailable" end
	local keymap = native.xkb11.xkb_x11_keymap_new_from_device(connection.context, connection.xcb, device, 0)
	if keymap == nil then return nil, "native-keymap-unavailable" end
	local bytes = native.xkb.xkb_keymap_get_as_string(keymap, 1)
	local text = bytes ~= nil and native.ffi.string(bytes) or nil
	if bytes ~= nil then native.ffi.C.free(bytes) end
	native.xkb.xkb_keymap_unref(keymap)
	if text == nil then return nil, "native-keymap-identity-unavailable" end
	_downloaded.connection, _downloaded.events, _downloaded.text = connection, events, text
	return text
end

local function read(expected, groups, require_locked, require_input)
	assert(type(expected) == "string" and expected ~= "", "the acknowledged keymap identity is required")
	assert(type(groups) == "number" and groups >= 1 and groups % 1 == 0, "the native group count is required")
	local display_name = os.getenv("DISPLAY")
	if not display_name or display_name == "" then
		if _connection then M.close() end
		return nil, "native-display-unavailable"
	end
	if DisplayServer.is_wayland() then return nil, "native-wayland-seat-unqualified" end
	local native, reason = bind()
	if not native then return nil, reason end
	local connection
	connection, reason = connect(native, display_name)
	if not connection then return nil, reason end
	local before, after = native.ffi.new("ErgoptiXkbState[1]"), native.ffi.new("ErgoptiXkbState[1]")
	local actual, download_reason = read_at_one_reply(native, connection, before)
	if download_reason then return nil, download_reason end
	local one_reply, drained, drain_reason = actual ~= nil, nil, nil
	if one_reply then
		after = before
	else
		drained, drain_reason = drain(native, connection)
		if not drained then return nil, drain_reason end
		if native.x11.XkbGetState(connection.display, CORE_KEYBOARD, before) ~= 0 then return nil, "native-group-unavailable" end
		-- A keymap change before the drain above has been counted, and one after it
		-- is counted by the drain below, which reports the race.
		actual, download_reason = download_keymap(native, connection)
		if actual == nil and download_reason ~= "native-keymap-identity-unavailable" then return nil, download_reason end
		if native.x11.XkbGetState(connection.display, CORE_KEYBOARD, after) ~= 0 then return nil, "native-group-unavailable" end
	end
	local group = tonumber(after[0].group)
	local locked = tonumber(after[0].locked_mods)
	local effective, depressed, latched = tonumber(after[0].mods), tonumber(after[0].base_mods), tonumber(after[0].latched_mods)
	if require_input and (tonumber(before[0].mods) ~= effective or tonumber(before[0].base_mods) ~= depressed
		or tonumber(before[0].latched_mods) ~= latched) then
		drain(native, connection); return nil, "native-input-modifiers-raced"
	end
	if require_locked and tonumber(before[0].locked_mods) ~= locked then
		drain(native, connection); return nil, "native-locked-modifiers-raced"
	end
	if tonumber(before[0].group) ~= group then drain(native, connection) return nil, "native-group-raced" end
	if actual == nil then return nil, "native-keymap-identity-unavailable" end
	if actual ~= _last_keymap then
		local canonical = canonical_keymap(native, connection, actual)
		if canonical == nil then return nil, "native-keymap-canonicalization-refused" end
		_last_canonical_keymap = canonical
	end
	if actual ~= _last_keymap or group ~= _last_group then
		_last_keymap, _last_group = actual, group
		_generation = _generation + 1
	end
	if _last_locked ~= locked then _last_locked = locked; _locked_generation = _locked_generation + 1 end
	if not _last_input or _last_input.mods ~= effective or _last_input.base_mods ~= depressed
		or _last_input.latched_mods ~= latched or _last_input.locked_mods ~= locked then
		_last_input = { mods = effective, base_mods = depressed, latched_mods = latched, locked_mods = locked }
		_input_generation = _input_generation + 1
	end
	local acknowledged_epoch, acknowledged_locked = _generation, _locked_generation
	local acknowledged_input = _input_generation
	if not one_reply then -- Else nothing was asked since that reply: no race.
		drained, drain_reason = drain(native, connection)
		if not drained then return nil, drain_reason end
	end
	if _generation ~= acknowledged_epoch then return nil, "native-source-raced" end
	if require_locked and _locked_generation ~= acknowledged_locked then return nil, "native-locked-modifiers-raced" end
	if require_input and _input_generation ~= acknowledged_input then return nil, "native-input-modifiers-raced" end
	if expected ~= _last_expected then
		-- The same projection as the server's map above (libxkbcommon 1.13
		-- drops unreferenced types when it reserializes).
		local canonical = canonical_keymap(native, connection, expected)
		if canonical == nil then return nil, "native-keymap-canonicalization-refused" end
		_last_expected, _last_canonical_expected = expected, canonical
	end
	if _last_canonical_keymap ~= _last_canonical_expected then return nil, "native-keymap-unacknowledged" end
	if group < 0 or group >= groups then return nil, "native-group-outside-keymap" end
	if require_input then
		local observed_connection, observed_native = connection, native
		local observed_map, observed_expected = _last_canonical_keymap, _last_canonical_expected
		local observed_source, observed_lock, observed_input = _generation, _locked_generation, _input_generation
		return { group = group, generation = _generation, backend = "x11",
			mods = effective, base_mods = depressed, latched_mods = latched, locked_mods = locked,
			locked_generation = _locked_generation, input_generation = _input_generation,
			-- This seals observed state only. It performs no native read or latch clearing.
			observed_current = function()
				return _connection == observed_connection and _native == observed_native
					and _generation == observed_source and _locked_generation == observed_lock
					and _input_generation == observed_input and _last_group == group
					and _last_locked == locked and _last_input ~= nil
					and _last_input.mods == effective and _last_input.base_mods == depressed
					and _last_input.latched_mods == latched and _last_input.locked_mods == locked
					and _last_canonical_keymap == observed_map and _last_canonical_expected == observed_expected
			end }
	end
	if require_locked then
		local observed_connection, observed_native = connection, native
		local observed_map, observed_expected = _last_canonical_keymap, _last_canonical_expected
		local observed_source, observed_lock = _generation, _locked_generation
		return { group = group, generation = _generation, backend = "x11",
			locked_mods = locked, locked_generation = _locked_generation,
			-- Seals already observed native currency after later callbacks. It
			-- performs no native reads and does not claim a kernel/source lease.
			observed_current = function()
				return _connection == observed_connection and _native == observed_native
					and _generation == observed_source and _locked_generation == observed_lock
					and _last_group == group and _last_locked == locked
					and _last_canonical_keymap == observed_map and _last_canonical_expected == observed_expected
			end }

	end
	local observed_connection, observed_native = connection, native
	local observed_map, observed_expected = _last_canonical_keymap, _last_canonical_expected
	local observed_source = _generation
	return { group = group, generation = _generation, backend = "x11",
		-- Group-only admission preserves ordinary modifier semantics while
		-- retaining the actual issuer after a later callback. No native query runs.
		observed_current = function()
			return _connection == observed_connection and _native == observed_native
				and _generation == observed_source and _last_group == group
				and _last_canonical_keymap == observed_map and _last_canonical_expected == observed_expected
		end }
end


--- Reads actual native RMLVO metadata through the already-owned X11 connection.
--- The metadata alone is never layout proof: installed() also compiles the exact
--- requested registry source and checks its full native map/group through read().
local function number_row_names(native, connection)
	local ffi = native.ffi
	local atom = native.x11.XInternAtom(connection.display, "_XKB_RULES_NAMES", 1)
	if tonumber(atom) == 0 then return nil end
	local actual, format = ffi.new("unsigned long[1]"), ffi.new("int[1]")
	local count, remaining, bytes = ffi.new("unsigned long[1]"), ffi.new("unsigned long[1]"), ffi.new("unsigned char *[1]")
	local status = native.x11.XGetWindowProperty(connection.display,
		native.x11.XDefaultRootWindow(connection.display), atom, 0, 1024, 0, 31,
		actual, format, count, remaining, bytes)
	local raw
	if status == 0 and tonumber(actual[0]) == 31 and tonumber(format[0]) == 8
		and tonumber(count[0]) <= 4096 and tonumber(remaining[0]) == 0 and bytes[0] ~= nil then
		local _, result = pcall(ffi.string, bytes[0], tonumber(count[0]))
		raw = result -- The text of a failure lacks the final NUL, refused below.
	end
	if bytes[0] ~= nil then native.x11.XFree(bytes[0]) end
	if type(raw) ~= "string" or raw:sub(-1) ~= "\0" then return nil end
	local fields, offset = {}, 1
	while offset <= #raw do
		local last = raw:find("\0", offset)
		fields[#fields + 1] = raw:sub(offset, last - 1)
		offset = last + 1
	end
	if #fields ~= 5 or fields[1] == "" or fields[3] == "" then return nil end
	for _, text in ipairs(fields) do
		if #text > 1024 or (text ~= "" and not text:match("^[A-Za-z0-9_+,:%-]+$")) then return nil end
	end
	return fields, raw
end

--- Proves that the desired installed registry layout owns the native group.
--- Its full map is compiled with the installed user tree first, then compared
--- with the real server map. A preference-only activation cannot grant admission.
--- @param id string Existing installed registry id.
--- @param include_root string Absolute verified installed XKB directory.
--- @return table|nil proof Exact expected map, group and native generation.
function M.installed_number_row_source(id, include_root)
	if type(id) ~= "string" or not id:match("^[a-z][a-z0-9_]*$")
		or type(include_root) ~= "string" or include_root:sub(1, 1) ~= "/"
		or include_root:find("\0") then return nil, "number-row-invalid-installed-source" end
	local native, reason = bind()
	if not native then return nil, reason end
	local display_name = os.getenv("DISPLAY")
	if not display_name or display_name == "" or DisplayServer.is_wayland() then return nil, "number-row-native-source-unavailable" end
	local connection
	connection, reason = connect(native, display_name)
	if not connection then return nil, reason end
	local fields, raw = number_row_names(native, connection)
	if not fields then return nil, "number-row-native-layout-names-unavailable" end
	local context, keymap, bytes
	local called, expected, groups = pcall(function()
		context = native.xkb.xkb_context_new(0)
		if context == nil then return nil end
		-- Suppress parser Error/Warning output from this private preparation
		-- context; ordinary source-owner contexts keep their existing logging.
		native.xkb.xkb_context_set_log_level(context, 10)
		native.xkb.xkb_context_include_path_clear(context)
		if native.xkb.xkb_context_include_path_append(context, include_root) ~= 1
			or native.xkb.xkb_context_include_path_append_default(context) ~= 1 then return nil end
		local names = native.ffi.new("struct ErgoptiNumberRowNames[1]")
		names[0].rules, names[0].model, names[0].layout, names[0].variant, names[0].options = unpack(fields)
		keymap = native.xkb.xkb_keymap_new_from_names(context, names, 0)
		if keymap == nil then return nil end
		bytes = native.xkb.xkb_keymap_get_as_string(keymap, 1)
		if bytes == nil then return nil end
		return native.ffi.string(bytes), tonumber(native.xkb.xkb_keymap_num_layouts(keymap))
	end)
	if bytes ~= nil then native.ffi.C.free(bytes) end
	if keymap ~= nil then native.xkb.xkb_keymap_unref(keymap) end
	if context ~= nil then native.xkb.xkb_context_unref(context) end
	if not called or not groups then
		return nil, "number-row-installed-map-unavailable"
	end
	local receipt = M.read(expected, groups)
	if not receipt or _connection ~= connection then
		return nil, "number-row-installed-source-raced"
	end
	local _, current_raw = number_row_names(native, connection)
	if _connection ~= connection or _generation ~= receipt.generation or raw ~= current_raw then return nil, "number-row-installed-source-raced" end
	local layout_ids = {}
	for value in (fields[3] .. ","):gmatch("(.-),") do layout_ids[#layout_ids + 1] = value end
	if layout_ids[receipt.group + 1] ~= id then return nil, "number-row-desired-layout-inactive" end
	local capability = setmetatable({}, { __newindex = function() error("installed native proofs are immutable", 2) end, __metatable = false })
	number_row_sources[capability] = { keymap = expected, groups = groups, group = receipt.group,
		generation = receipt.generation, layout_id = id, rules = raw, include_root = include_root }
	return capability
end

--- Binds an already-acknowledged capture serialization of the same native map.
--- This keeps the existing source parser cache stable on ordinary key input.
function M.bind_number_row_capture(capability, keymap)
	local owned = number_row_sources[capability]
	if not owned or type(keymap) ~= "string" then return false end
	local receipt = M.read(keymap, owned.groups)
	if not receipt or receipt.group ~= owned.group or receipt.generation ~= owned.generation then return false end
	owned.keymap = keymap
	return true
end

--- Checks only this issuer's exact installation/source epoch, never a caller map.
function M.number_row_source_current(capability)
	local owned = number_row_sources[capability]
	if not owned then return false end
	local receipt = M.read(owned.keymap, owned.groups)
	if not receipt or receipt.group ~= owned.group or receipt.generation ~= owned.generation then return false end
	local _, raw = number_row_names(_native, _connection)
	return raw == owned.rules
end

--- Captures actual installed-id/RMLVO currency without synchronous include compilation.
--- The current full native map is acknowledged before an owned child is started.
function M.capture_number_row_namespace(id, expected, groups)
 if type(id) ~= "string" or not id:match("^[a-z][a-z0-9_]*$") then return nil end
 local receipt = M.read(expected, groups)
 local native, connection = _native, _connection
 if not receipt then return nil end
 local fields, raw = number_row_names(native, connection)
 if not fields then return nil end
 local layouts = {}; for value in (fields[3] .. ","):gmatch("(.-),") do layouts[#layouts + 1] = value end
 if layouts[receipt.group + 1] ~= id then return nil end
 local after = M.read(expected, groups)
 if not after or after.generation ~= receipt.generation or _connection ~= connection then return nil end
 local _, current_raw = number_row_names(native, connection)
 if _connection ~= connection or _generation ~= after.generation or raw ~= current_raw then return nil end
 local cap = setmetatable({}, { __newindex = function() error("native namespace snapshots are immutable", 2) end, __metatable = false })
 asynchronous_number_row_sources[cap] = { map = expected, groups = groups, fields = fields, raw = raw,
  generation = receipt.generation, group = receipt.group, connection = connection }
 return cap
end

--- Returns only the exact issuer's detached namespace while the native epoch holds.
function M.number_row_namespace_view(capability)
 local owned = asynchronous_number_row_sources[capability]
 if not owned or _connection ~= owned.connection then return nil end
 local before = M.read(owned.map, owned.groups)
 if not before or _connection ~= owned.connection then return nil end
 local _, raw = number_row_names(_native, owned.connection)
 if _connection ~= owned.connection then return nil end
 local after = M.read(owned.map, owned.groups)
 if not after or after.generation ~= owned.generation or raw ~= owned.raw then return nil end
 local fields = owned.fields
 return { rules = fields[1], model = fields[2], layout = fields[3], variant = fields[4], options = fields[5],
  generation = owned.generation, group = owned.group }
end

--- Canonicalizes only a fully resolved child projection, never user include syntax.
--- This native string parser cannot read include paths under the closed token gate.
function M.acknowledge_number_row_projection(capability, projected, groups)
 local owned = asynchronous_number_row_sources[capability]
 if not owned or not M.number_row_namespace_view(capability) or type(projected) ~= "string"
  or projected == "" or #projected > 1048576 or projected:find("%z")
  or projected:lower():find("%f[%a_]include%f[^%w_]") or groups ~= owned.groups then return nil end
 local native = _native
 local context, keymap, pointer
 local called, canonical = pcall(function()
  context = native.xkb.xkb_context_new(0)
  if context == nil then return nil end
  native.xkb.xkb_context_set_log_level(context, 10)
  keymap = native.xkb.xkb_keymap_new_from_string(context, projected, 1, 0)
  if keymap == nil then return nil end
  pointer = native.xkb.xkb_keymap_get_as_string(keymap, 1)
  if pointer == nil then return nil end
  return native.ffi.string(pointer)
 end)
 if pointer ~= nil then native.ffi.C.free(pointer) end
 if keymap ~= nil then native.xkb.xkb_keymap_unref(keymap) end
 if context ~= nil then native.xkb.xkb_context_unref(context) end
 if not called or type(canonical) ~= "string" then return nil end
 local receipt = M.read(canonical, groups)
 if not receipt or receipt.generation ~= owned.generation
  or not M.number_row_namespace_view(capability) then return nil end
 return canonical
end

--- Existing group/keymap receipt retains its generation semantics across locks.
function M.read(expected, groups) return read(expected, groups, false) end

--- The server's core keyboard keymap as libxkbcommon serializes it, through
--- this module's own connection: the text `xkbcli dump-keymap-x11` prints,
--- without its fork (about 40 ms a resolve through xkbcomp before). The text
--- is the probe's identity source, so the first read() after it reuses it.
--- @return string|nil text, string|nil reason
function M.dump_keymap()
	local display_name = os.getenv("DISPLAY")
	if not display_name or display_name == "" then return nil, "native-display-unavailable" end
	if DisplayServer.is_wayland() then return nil, "native-wayland-seat-unqualified" end
	local native, reason = bind()
	if not native then return nil, reason end
	local connection
	connection, reason = connect(native, display_name)
	if not connection then return nil, reason end
	local drained, drain_reason = drain(native, connection)
	if not drained then return nil, drain_reason end
	return download_keymap(native, connection)
end

--- Detached native locked-modifier receipt. Locked XKB event epochs reject
--- away-and-back races without treating ordinary key transitions as rebinds.
function M.read_locked(expected, groups) return read(expected, groups, true) end

--- Reads actual depressed, latched, effective and locked native modifiers.
--- Input epochs detect observed away-and-back changes independently of the
--- existing group-only and locked-only receipt semantics. No mask is cleared.
function M.read_input_state(expected, groups) return read(expected, groups, true, true) end


--- Captures the receiving device on this Probe's original queue and connection.
--- Writer supplies only its original opaque kernel issuer; no profile boolean.

function M.capture_receiving_source(kernel)
	local Writer = require("platform.input.uinput_writer")
	local kernel_ports = Writer.kernel_source_ports
	if type(kernel_ports) ~= "function" then return nil end
	local writer = kernel_ports(kernel)
	if M.capture_receiving_source ~= original_receiving_capture or type(writer) ~= "table"
		or type(writer.owner_current) ~= "function" or type(writer.acquire_path) ~= "function"
		or type(writer.current) ~= "function" or type(writer.retire) ~= "function"
		or type(writer.closed) ~= "function" or type(writer.close) ~= "function" then return nil end
	local display_name = os.getenv("DISPLAY")
	if DisplayServer.is_wayland() or type(display_name) ~= "string" or display_name == "" then return nil end
	local native = bind()
	if not native or not native.xi then return nil end -- No undeclared soname fallback.
	local connection = connect(native, display_name)
	if not connection or not connection.xi_opcode or not drain(native, connection) then return nil end
	connection.receiving = connection.receiving or {}
	local revision = connection.receiving_revision
	local intern_atom = native.x11.XInternAtom
	local retired, constructing, unresolved = false, true, false
	-- What a failed native call may still use stays referenced: kept.
	local controller, association, target, checked = { kept = {} }, nil, nil, nil
	local subscriptions = { index = 1, complete = false }
	local writer_ports = {}
	for _, name in ipairs({ "owner_current", "acquire_path", "current", "retire", "closed", "close" }) do writer_ports[name] = writer[name] end
	local function current()
		if retired or unresolved or M.capture_receiving_source ~= original_receiving_capture
			or package.loaded["platform.input.uinput_writer"] ~= Writer or Writer.kernel_source_ports ~= kernel_ports
			or kernel_ports(kernel) ~= writer or native.x11.XInternAtom ~= intern_atom
			or _connection ~= connection or connection.receiving_revision ~= revision
			or not ports_current(native) then return false end
		for name, port in pairs(writer_ports) do if writer[name] ~= port then return false end end
		return writer_ports.owner_current() == true and writer_ports.closed() == true
	end
	--- Borrows the display while the source stands.
	local function hold()
		local called, held = pcall(current)
		if not called or not held then return false end
		connection.borrowed = connection.borrowed + 1
		return true
	end
	-- No recursive close while controller cleanup is in flight.
	local function release() connection.borrowed = connection.borrowed - 1 end
	--- Ends the source and keeps its display for good: a native call left something
	--- whose custody nobody can tell.
	local function debt(record)
		unresolved = true -- Never retired, so the connection never closes.
		table.insert(controller.kept, record)
	end
	controller.retire = function()
		if controller.retiring then return false end
		if controller.closed then return true end
		retired = true
		if constructing or (association and not association.retirement_ready())
			or (checked and not checked.retirement_ready()) then return false end
		controller.retiring = true
		if subscriptions.request then checked.cancel(subscriptions.request) end
		if association then association.retire() end
		if not given_back(writer_ports.close, nil, true) then debt(writer_ports) end
		controller.retiring = false
		if unresolved then return false end
		controller.closed = true
		connection.receiving[controller] = nil
		return true
	end
	connection.receiving[controller] = controller -- Before any constructor/FFI callbacks.
	local called, value = pcall(function()
		local mask = native.ports.new("unsigned char[2]")
		mask[0], mask[1] = 2, 24 -- DeviceChanged (1), Hierarchy (11), Property (12).
		local selected = native.ports.new("ErgoptiXIPropertyMaskV2[1]")
		selected[0].deviceid, selected[0].mask_len, selected[0].mask = 0, 2, mask
		if not current() or native.ports.select_xi(connection.display, native.ports.root(connection.display), selected, 1) ~= 0
			or not current() then return false end
		local atom = tonumber(intern_atom(connection.display, "Device Node", 1))
		if not atom or atom <= 0 or atom > 4294967295 or atom % 1 ~= 0 or not current() then return false end
		checked = build_checked_xi(native.ffi, native, connection, current, hold, release, debt)
		if not checked then return false end
		association = build_output_association(checked, writer_ports, atom, hold, release, debt)
		if not association.start() then return false end
		target = build_receiving_map(native.ffi, native, connection, association,
			function() return drain(native, connection) end, hold, release, debt,
			function() return _input_generation end)
		return current()
	end)
	constructing = false
	if not called or value ~= true then controller.retire(); return nil end
	local capability = {}
	receiving_controllers[capability] = controller
	controller.current = target.current
	controller.drive = function()
		if not drain(native, connection) then return false end
		local facts, going = association.drive()
		if not facts then
			if going then return nil end
			return false
		end
		if not subscriptions.complete then
			if subscriptions.request then
				local confirmed, waiting = checked.poll(subscriptions.request)
				if waiting then return nil end
				if not confirmed then return false end
				subscriptions.index = subscriptions.index + 1
			end
			if subscriptions.index <= 2 then
				local id = subscriptions.index == 1 and facts.device or facts.attachment
				subscriptions.request = checked.select_xkb(id)
				if not subscriptions.request then return false end
				return nil -- Retained checked void ACK on the next original queue drive.
			end
			subscriptions.complete = true
		end
		return controller.current()
	end
	controller.input_allowed = function(source)
		-- Data exclusion only. An input lease is authenticated separately by Hook.
		-- Canonical kernel event names exclude symlink/by-id/hardlink aliases that
		-- are absent from the original /proc device inventory.
		if type(source) ~= "string" or #source > 1024 or not subscriptions.complete then return false end
		local number = source:match("^/dev/input/event([0-9]+)$")
		if not number or (#number > 1 and number:sub(1, 1) == "0") then return false end
		local facts = association.drive()
		return facts ~= nil and facts.path ~= source
	end
	controller.inspect = function(expected, groups, receive)
		if controller.drive() ~= true then return nil end
		return target.inspect(expected, groups, receive)
	end
	return capability
end
function M.receiving_source_ports(capability)
	local controller = receiving_controllers[capability]
	if not controller then return nil end
	return { current = controller.current, drive = controller.drive,
		inspect = controller.inspect, retire = controller.retire, input_allowed = controller.input_allowed }
end
original_receiving_capture = M.capture_receiving_source

return M
