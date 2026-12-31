--- tests/support/platform/atspi_watch/worker.lua

--- ==============================================================================
--- MODULE: Controlled Resident Focus Worker Process
--- DESCRIPTION:
--- Runs the real resident worker from its first call to its last against a
--- controlled desktop: libc, GLib, libatspi and the accessible fields are
--- doubles, the worker's own code is never copied or read. A test scripts what
--- happens while the main loop runs, then reads the frames the daemon gets.
--- ==============================================================================

local M = {}
local Ffi = require("tests.support.platform.atspi_watch.ffi")
local Glib = require("tests.support.platform.atspi_watch.glib")
local Scope = require("tests.support.platform.atspi_watch.scope")
local Json = require("core.text.engine.json")

M.HEARTBEAT_MS = 250
local PARENT_PID = 4242
local EVENTS_PATH, CONTROL_PATH = "/private/events", "/private/control"
local EVENT_TYPE = 77
local ACCESS_MODES = { [0] = "read", [1] = "write", [2] = "both" }
local O_NONBLOCK, O_CLOEXEC = 2048, 524288
local PR_SET_PDEATHSIG = 1





-- ====================================
-- ====================================
-- ======= 1/ The C Library ===========
-- ====================================
-- ====================================

--- Reads open()'s flags back into what they ask for.
local function open_mode(flags)
	local mode = { access = ACCESS_MODES[flags % 4] }
	local rest = flags - flags % 4
	if rest >= O_CLOEXEC then mode.cloexec, rest = true, rest - O_CLOEXEC end
	if rest >= O_NONBLOCK then mode.nonblock, rest = true, rest - O_NONBLOCK end
	mode.unknown = rest
	return mode
end

--- The descriptor calls, with the two private pipes as the only files.
local function files(world, symbols)
	function symbols.open(path, flags)
		local descriptor = world.descriptors[path]
		if not descriptor or descriptor < 0 then return -1 end
		world.opened[path], world.paths[descriptor] = open_mode(flags), path
		world.ledger.take("descriptor", path)
		return descriptor
	end
	function symbols.close(descriptor)
		local path = world.paths[descriptor]
		world.ledger.drop("descriptor", path)
		return world.close_refused == path and -1 or 0
	end
	function symbols.write(descriptor, text, count)
		assert(world.paths[descriptor] == EVENTS_PATH and count == #text, "a frame goes whole to the daemon's pipe")
		if world.write_result then return world.write_result end
		world.frames[#world.frames + 1] = assert(Json.decode((assert(text:match("^([^\n]+)\n$"), "one frame is one line"))))
		world.frames[#world.frames].written_at = world.now
		return count
	end
	function symbols.read(descriptor, buffer, count)
		assert(world.paths[descriptor] == CONTROL_PATH, "only the request pipe is read")
		assert(count <= buffer.size, "a read past the buffer")
		if world.read_errno then
			world.ffi.errno, world.read_errno = world.read_errno, nil
			return -1
		end
		local input = world.input or ""
		buffer.data = input:sub(1, count)
		world.input = #input > count and input:sub(count + 1) or nil
		return #buffer.data
	end
end

local function c_library(world)
	local symbols = {}
	files(world, symbols)
	function symbols.prctl(option, signal)
		if world.answers.prctl then return world.answers.prctl end
		if option ~= PR_SET_PDEATHSIG or type(signal) ~= "table" then return -1 end
		world.death_signal = signal.unsigned_long
		return 0
	end
	function symbols.getppid() return world.parent end
	return symbols
end





-- ================================
-- ================================
-- ======= 2/ The Desktop =========
-- ================================
-- ================================

--- libatspi: one listener, and the events it was registered for.
local function atspi_library(world)
	local symbols = {}
	function symbols.atspi_set_timeout(call_ms, startup_ms) world.atspi_timeouts = { call_ms, startup_ms } end
	function symbols.atspi_init()
		if world.answers.atspi_init then return world.answers.atspi_init end
		world.initialized = true
		world.ledger.take("accessibility session", world.desktop)
		return 0
	end
	function symbols.atspi_exit()
		world.exits = world.exits + 1
		if world.initialized then world.ledger.drop("accessibility session", world.desktop) end
	end
	function symbols.atspi_get_a11y_bus() return world.a11y_bus end
	function symbols.atspi_event_get_type() return EVENT_TYPE end
	function symbols.atspi_event_listener_new(callback)
		if world.answers.listener == false then return nil end
		world.listener = world.ledger.take("listener", { registered = {}, callback = callback })
		return world.listener
	end
	function symbols.atspi_event_listener_register(listener, kind, slot)
		if world.refused_event == kind then
			if world.refusal_error then slot[0] = world.ledger.take("error", {}) end
			return world.refusal_error == "only" and 1 or 0
		end
		listener.registered[kind] = world.ledger.take("subscription", "subscription to " .. kind)
		return 1
	end
	function symbols.atspi_event_listener_deregister(listener, kind, slot)
		world.ledger.drop("subscription", listener.registered[kind])
		listener.registered[kind] = nil
		if world.deregister_error then slot[0] = world.ledger.take("error", {}) end
		return 1
	end
	return symbols
end

--- The worker's reads of the focused field, over the scripted desktop.
local function focus_reader(world)
	local desktop = world.desktop
	local function during(name)
		local callback = world[name]
		world[name] = nil
		if callback then callback() end
	end
	local function describe(field)
		return { role = field.role, active_scope = true, native_bus_name = ":1.7", native_object_path = field.path }
	end
	return {
		_get_native_watch_snapshot = function(named)
			world.scans, world.named = world.scans + 1, named
			local field = desktop.focused
			during("during_scan")
			if world.scan_error then error(world.scan_error, 0) end
			if not field then return nil, false, nil, desktop.absent == true end
			local handles = { focus = field, window = desktop.window, snapshot = describe(field) }
			world.ledger.take("field", handles)
			return describe(field), true, handles
		end,
		_check_native_watch_focus = function(handles)
			world.checks = world.checks + 1
			local held = handles.focus
			during("during_check")
			-- A field may keep saying it has the focus for a while after it lost it.
			if desktop.focused ~= held and not held.lingers then return nil, false end
			return describe(held), true
		end,
		_release_native_watch_focus = function(handles)
			if handles and handles.focus then
				handles.focus, handles.window = nil, nil
				world.ledger.drop("field", handles)
			end
		end,
		_native_watch_caret_offset = function(handles)
			world.offset_reads = world.offset_reads + 1
			return handles and handles.focus.offset
		end,
		_native_watch_selection_length = function(handles)
			world.selection_reads = world.selection_reads + 1
			during("during_selection")
			return handles.focus.selected
		end,
	}
end

--- The modules the worker loads, answered by the scripted desktop.
local function modules(world)
	return {
		jit = { off = function() world.interpreted = true end },
		ffi = world.ffi.api,
		["core.logger.engine.monotonic"] = { now_ms = function() return world.now end },
		["platform.focus.atspi_focus"] = focus_reader(world),
		["platform.focus.atspi_caret"] = { native_rect = function(handles)
			world.caret_reads[#world.caret_reads + 1] = world.now
			return handles.focus.caret
		end },
		["platform.focus.atspi.field_state"] = { role_of = function(field, timeout_ms)
			world.role_reads[#world.role_reads + 1] = { at = world.now, timeout_ms = timeout_ms }
			if field.busy then return nil end
			return field.role
		end },
		["platform.focus.atspi.object_name"] = { read = function(node)
			local rename = world.during_name
			world.during_name = nil
			if rename then rename() end
			return node.name
		end },
		["platform.system.session_signals"] = { watch = function(_, _, on_end)
			if world.session_signals == "broken" then error("no system bus") end
			world.leave_session = on_end
			return world.session_signals
		end },
	}
end





-- ================================
-- ================================
-- ======= 3/ One Process =========
-- ================================
-- ================================

--- What a script and a test can ask of the process.
local function controls(world)
	--- Lets time pass while the main loop runs.
	function world.advance(elapsed) world.loop.advance(elapsed) end
	--- Sends one accessibility event, then lets the loop answer it.
	function world.event(kind, source, detail)
		if world.listener.registered[kind or "window:activate"] then
			world.listener.callback(world.ledger.take("event", { type = kind, source = source, detail1 = detail }), nil)
		end
	end
	--- Writes to the request pipe and wakes the loop.
	function world.request(text) world.input = (world.input or "") .. text; world.loop.dispatch() end
	--- The kinds of the frames written after an index.
	function world.kinds(after)
		local kinds = {}
		for index = (after or 0) + 1, #world.frames do kinds[#kinds + 1] = world.frames[index].kind end
		return kinds
	end
	function world.last() return world.frames[#world.frames] end
	--- What the process still held when it returned.
	function world.owed()
		local owed = world.ledger.owed()
		for _, native in ipairs(world.ffi.callbacks) do
			if not native.freed then owed[#owed + 1] = "callback" end
		end
		if #world.loop.sources > 0 then owed[#owed + 1] = "main loop sources x" .. #world.loop.sources end
		return owed
	end
end

--- Creates one worker process on a desktop with a focused text field.
--- @return table world { desktop, frames, answers, modules, … }; run() starts the worker.
function M.new()
	-- Loaded before the doubles are in place: these keep the modules they were loaded with.
	require("platform.focus.compositor_focus")
	require("core.timing.engine.timings")
	local world = { now = 1000, parent = PARENT_PID, answers = {}, frames = {}, opened = {}, paths = {}, exits = 0,
		descriptors = { [EVENTS_PATH] = 5, [CONTROL_PATH] = 6 }, ledger = Glib.ledger(), a11y_bus = { connected = 1 },
		scans = 0, checks = 0, selection_reads = 0, offset_reads = 0, caret_reads = {}, role_reads = {}, session_signals = true }
	local field = { role = 61, path = "/field/one", caret = { x = 10, y = 20, w = 0, h = 14 } }
	world.desktop = { window = { name = "Document" }, focused = field, field = field }
	function world.readable(descriptor) return world.paths[descriptor] == CONTROL_PATH and (world.input or world.read_errno) ~= nil end
	local libraries = Glib.libraries(world)
	libraries["libatspi.so.0"] = atspi_library(world)
	libraries["libdbus-1.so.3"] = { dbus_connection_get_is_connected = function(bus) return bus.connected end }
	libraries["libgobject-2.0.so.0"].g_boxed_free = function(kind, event)
		assert(kind == EVENT_TYPE, "an event is freed as an event")
		world.ledger.drop("event", event)
	end
	world.libraries = libraries
	world.ffi = Ffi.new(c_library(world), libraries)
	controls(world)
	world.modules = modules(world)
	--- Runs the worker until its loop ends or the script returns.
	--- @param script function|nil fn(world), called while the main loop runs.
	--- @return boolean|nil completed
	--- @return string|nil failure
	function world.run(script)
		world.script = script
		local worker = require("platform.focus.atspi_focus_watch_worker")
		return Scope.run({ modules = world.modules }, function()
			local ok, result = pcall(worker.run, EVENTS_PATH, PARENT_PID, M.HEARTBEAT_MS, CONTROL_PATH)
			if ok then return result end
			return nil, result
		end)
	end
	return world
end

--- The arguments the daemon starts the worker's file with.
--- @param shared_lua string|nil The shared Lua folder.
--- @return table arguments
function M.arguments(shared_lua)
	return { EVENTS_PATH, tostring(PARENT_PID), tostring(M.HEARTBEAT_MS), CONTROL_PATH, shared_lua }
end

return M
