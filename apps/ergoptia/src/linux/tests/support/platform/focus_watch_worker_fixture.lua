--- tests/support/platform/focus_watch_worker_fixture.lua

--- ==============================================================================
--- MODULE: Controlled Resident Focus Worker Callbacks
--- DESCRIPTION:
--- Executes the actual worker's publication, listener and request bodies against
--- controlled native ports. The retained-focus checker remains production code;
--- no native GTK, GLib callback ABI or kernel qualification is claimed here.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")
local Focus = require("platform.focus.atspi_focus")
local Json = require("core.text.engine.json")

--- Builds the original worker closures with separately controlled native events.
--- @param source string|nil Worker source; absent selects the actual driver file.
--- @return table state Native observations and callable original worker bodies.
function M.new(source)
	if source == nil then
		local file = assert(io.open(helpers.driver_root() .. "/platform/focus/atspi_focus_watch_worker.lua", "r"))
		source = file:read("*a"); file:close()
	end
	local emit = assert(source:match('(\tlocal function emit%(kind, snapshot, caret, title, paste%).-)\n\tlocal handles = nil'), "worker emit body missing")
	local publish = assert(source:match('(\tlocal handles = nil.-)\n\tlocal function abort'), "worker publisher body missing")
	local schedule = assert(source:match('(\tlocal function schedule%(%).-)\n\tlocal ok, error_message'), "worker scheduler body missing")
	local event = assert(source:match('(\t\tevent_callback = ffi%.cast.-)\n\t\tlistener = atspi%.atspi_event_listener_new'), "worker event body missing")
	local timer = assert(source:match('(\t\ttimer_callback = ffi%.cast.-)\n\t\ttimer = glib%.g_timeout_add'), "worker timer body missing")
	local caret = assert(source:match('(\t\tcaret_callback = ffi%.cast.-)\n\t\tevent_callback = ffi%.cast'), "worker caret body missing")
	local control = assert(source:match('(\t\tlocal control_buffer, control_pending.-)\n\t\tcontrol_source = glib%.g_unix_fd_add'), "worker control body missing")
	local state = { now = 1000, messages = {}, current = "A", checks = 0, scans = 0, released = 0, events_freed = 0,
		selection_reads = 0, caret_reads = 0, role_reads = 0, offset_reads = 0 }
	local fields = { A = { role = 61, selected = 0 }, B = { role = 40, selected = 0 } }
	state.fields = fields
	local window = {}
	local api
	local backend = {
		clear = function() end,
		focused = function(node) state.checks = state.checks + 1; return node == fields[state.current] end,
		active = function()
			local callback = state.during_check; state.during_check = nil
			if callback then callback() end
			return true
		end,
		role = function(node) return node.role end,
		selection_length = function(node) state.selection_reads = state.selection_reads + 1; return node.selected end,
		caret_boxes = function(node) state.caret_reads = state.caret_reads + 1; return node.after, node.before end,
		caret_offset = function(node) state.offset_reads = state.offset_reads + 1; return node.offset end,
		release = function() state.released = state.released + 1 end,
	}
	local function snapshot(name)
		return { role = fields[name].role, active_scope = true, native_bus_name = ":1.7", native_object_path = "/field/" .. name }
	end
	local function handles(name)
		return { focus = fields[name], window = window, backend = backend, snapshot = snapshot(name) }
	end
	local focus = {
		_check_native_watch_focus = Focus._check_native_watch_focus,
		_release_native_watch_focus = Focus._release_native_watch_focus,
		_native_watch_selection_length = Focus._native_watch_selection_length,
		_native_watch_caret_offset = Focus._native_watch_caret_offset,
		_get_native_watch_snapshot = function()
			state.scans = state.scans + 1
			local captured = state.current
			local callback = state.during_scan; state.during_scan = nil
			if callback then callback() end
			return snapshot(captured), true, handles(captured)
		end,
	}
	local ffi = { C = {} }
	function ffi.cast(_, value) return value end
	function ffi.string(value, count) return type(value) == "table" and value.data:sub(1, count) or value end
	function ffi.new() return {} end
	function ffi.errno() return 11 end
	function ffi.C.read(_, buffer)
		local value = state.input or ""; state.input = nil; buffer.data = value; return #value
	end
	function ffi.C.getppid() return 1 end
	function ffi.C.write(_, text, count) state.messages[#state.messages + 1] = assert(Json.decode(text)); return count end
	local env = {
		FieldState = { role_of = function(node)
			state.role_reads = state.role_reads + 1
			if state.busy then return nil end
			return node.role
		end },
		ObjectName = { read = function(node) return node.name end },
		MAX_TITLE_BYTES = require("platform.focus.compositor_focus").MAX_TITLE_BYTES,
		Focus = focus, AtspiCaret = require("platform.focus.atspi_caret"), Json = Json, Monotonic = { now_ms = function() return state.now end }, ffi = ffi,
		glib = { g_idle_add = function(callback) state.scheduled, state.idle = true, callback; return 1 end },
		gobject = { g_boxed_free = function() state.events_freed = state.events_freed + 1 end },
		atspi = { atspi_event_get_type = function() return 1 end, atspi_get_a11y_bus = function() return {} end },
		dbus = { dbus_connection_get_is_connected = function() return 1 end }, state = state,
	}
	setmetatable(env, { __index = _G })
	local chunk = "local sequence,request,dirty=0,0,false\nlocal descriptor,control=1,2\nlocal parent_pid,heartbeat_ms,timeout_ms,timer,timer_callback=1,250,1000\n"
		.. "local idle_source,idle_callback,event_callback,control_callback,caret_source,caret_callback\n" .. emit .. "\n" .. publish
		.. "\nlocal function abort() state.failed=true end\n" .. schedule .. "\n" .. caret .. "\n" .. event .. "\n" .. control .. "\n" .. timer
		.. "\nreturn {seed=function(value)handles=value end,publish=publish,locate=publish_and_locate,focus=event_callback,control=control_callback,emit=emit,beat=timer_callback}\n"
	local compiled, reason
	if setfenv then
		compiled, reason = loadstring(chunk, "actual resident worker bodies"); if compiled then setfenv(compiled, env) end
	else compiled, reason = load(chunk, "actual resident worker bodies", "t", env) end
	assert(compiled, reason); api = compiled(); api.seed(handles("A"))
	function state.publish() api.publish() end
	--- Publishes the focused field as the worker's idle turn does, its caret included.
	function state.publish_and_locate() api.locate() end
	function state.clear_handles() api.seed(nil) end
	function state.focus(name)
		state.current = name
		api.focus({ type = "object:state-changed:focused", source = fields[name] })
	end
	function state.child_name() api.focus({ type = "object:property-change:accessible-name", source = fields.B }) end
	--- Gives the active window a new title, as an editor does at the first key,
	--- and sends its name event.
	function state.retitle(title)
		window.name = title
		api.focus({ type = "object:property-change:accessible-name", source = window })
	end
	--- Changes a control's role on the same native object, as GTK does when an
	--- entry is hidden into a password field, and sends its role event.
	function state.role_change(name, role)
		fields[name].role = role
		api.focus({ type = "object:property-change:accessible-role", source = fields[name] })
	end
	--- Changes a control's role and sends no event, as Chromium does when a page
	--- turns its field into a password field.
	function state.silent_role_change(name, role) fields[name].role = role end
	--- Runs the worker's heartbeat once, after `elapsed` milliseconds.
	function state.beat(elapsed) state.now = state.now + elapsed; api.beat() end
	function state.caret_moved(name, offset)
		fields[name].offset = offset or 0
		api.focus({ type = "object:text-caret-moved", source = fields[name], detail1 = fields[name].offset })
	end
	function state.announce_paste(number, length) state.input = "P" .. number .. ":" .. length .. "\n"; api.control() end
	--- Runs the last idle callback the worker scheduled, as GLib does.
	function state.run_idle() local callback = assert(state.idle, "no idle read is scheduled"); state.idle = nil; callback() end
	function state.request(number) state.input = "R" .. number .. "\n"; api.control() end
	function state.request_selection(number) state.input = "S" .. number .. "\n"; api.control() end
	function state.ready() api.emit("ready"); api.publish() end
	return state
end

return M
