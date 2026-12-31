--- tests/support/platform/atspi_watch/glib.lua

--- ==============================================================================
--- MODULE: Controlled GLib Main Loop And Session Bus
--- DESCRIPTION:
--- The parts of GLib the resident focus worker runs on: a main loop on a virtual
--- clock, with GLib's priorities (a timeout or a descriptor before an idle), and
--- the session bus with the org.a11y.Status switch. Every reference handed out
--- is counted, so that a test can ask what was never given back.
--- ==============================================================================

local M = {}

local PRIORITY_DEFAULT, PRIORITY_DEFAULT_IDLE = 0, 200
local IO_IN = 1
local _, native_ffi = pcall(require, "ffi")
local SESSION_BUS = 2
local NO_AUTO_START = 1
local MAX_DISPATCHES = 5000

--- Counts native references by object, with a name for the report.
--- @return table ledger { take(name, object) -> object, drop(name, object), owed() -> string[] }
function M.ledger()
	local counts, names = {}, {}
	local ledger = {}
	function ledger.take(name, object)
		counts[object], names[object] = (counts[object] or 0) + 1, name
		return object
	end
	function ledger.drop(name, object)
		if object == nil or (counts[object] or 0) == 0 then error(name .. " given back without being owned", 3) end
		counts[object] = counts[object] - 1
	end
	function ledger.owed()
		local owed = {}
		for object, count in pairs(counts) do
			if count > 0 then owed[#owed + 1] = names[object] .. " x" .. count end
		end
		table.sort(owed)
		return owed
	end
	return ledger
end





-- ================================
-- ================================
-- ======= 1/ The Main Loop =======
-- ================================
-- ================================

--- The source GLib dispatches next, nil when none is ready.
local function next_ready(loop, world)
	local best = nil
	for _, source in ipairs(loop.sources) do
		-- As in GLib, a source is never dispatched from inside its own callback.
		local ready = not source.running and (source.due and source.due <= world.now or source.ready and source.ready())
		if ready and (not best or source.priority < best.priority) then best = source end
	end
	return best
end

--- The earliest due time after now, nil without a timer.
local function next_due(loop)
	local due = nil
	for _, source in ipairs(loop.sources) do
		if source.due and not source.running and (not due or source.due < due) then due = source.due end
	end
	return due
end

--- Adds the main loop's symbols.
--- @param world table The shared state; reads and moves world.now.
--- @param symbols table The library's symbols, completed here.
--- @return table loop { sources, quits, dispatch(), advance(ms) }
local function main_loop(world, symbols)
	local loop = { sources = {}, quits = 0, last_id = 0 }
	local function add(name, source)
		if world.answers[name] then return world.answers[name] end
		loop.last_id = loop.last_id + 1
		source.id = loop.last_id
		loop.sources[#loop.sources + 1] = source
		return source.id
	end
	local function remove(id)
		if id == 0 then return 0 end -- GLib only warns: 0 is no source.
		for index, source in ipairs(loop.sources) do
			if source.id == id then table.remove(loop.sources, index); return 1 end
		end
		error("source " .. tostring(id) .. " was not found when attempting to remove it", 2)
	end
	symbols.g_source_remove = remove
	function symbols.g_idle_add(callback)
		return add("g_idle_add", { priority = PRIORITY_DEFAULT_IDLE, run = callback, ready = function() return true end })
	end
	function symbols.g_timeout_add(interval, callback)
		if interval < 0 or interval % 1 ~= 0 then error("a timeout takes whole milliseconds", 2) end
		return add("g_timeout_add", { priority = PRIORITY_DEFAULT, run = callback, interval = interval, due = world.now + interval })
	end
	function symbols.g_unix_fd_add(descriptor, conditions, callback)
		return add("g_unix_fd_add", { priority = PRIORITY_DEFAULT, run = function() return callback(descriptor, conditions, nil) end,
			ready = function() return conditions == IO_IN and world.readable(descriptor) end })
	end
	function symbols.g_main_loop_new()
		-- A NULL pointer is a true value in LuaJIT, unlike nil.
		if world.answers.main_loop == false then return native_ffi.new("void *") end
		return world.ledger.take("main loop", loop)
	end
	function symbols.g_main_loop_unref(owned) world.ledger.drop("main loop", owned) end
	function symbols.g_main_loop_quit(owned)
		if owned ~= loop then error("a main loop is required", 2) end
		loop.quits = loop.quits + 1
	end
	function symbols.g_main_loop_run(owned)
		if owned ~= loop then error("a main loop is required", 2) end
		if world.script then world.script(world) end
	end
	--- Runs every ready source, as one wake of the loop does.
	function loop.dispatch()
		for _ = 1, MAX_DISPATCHES do
			local source = loop.quits == 0 and next_ready(loop, world)
			if not source then return end
			if source.due then source.due = world.now + source.interval end
			source.running = true
			local kept = source.run(nil)
			source.running = false
			if kept == 0 then remove(source.id) end
		end
		error("the main loop never sleeps", 0)
	end
	--- Lets the clock run, waking the loop at each timer.
	function loop.advance(elapsed)
		local target = world.now + elapsed
		loop.dispatch()
		while loop.quits == 0 do
			local due = next_due(loop)
			if not due or due > target then break end
			world.now = math.max(world.now, due)
			loop.dispatch()
		end
		world.now = math.max(world.now, target)
	end
	return loop
end





-- ==================================
-- ==================================
-- ======= 2/ The Session Bus =======
-- ==================================
-- ==================================

--- Adds the variant constructors and readers.
local function variants(world, glib)
	local function owned(value) return world.ledger.take("variant", value) end
	function glib.g_variant_new_string(value) return { type = "s", value = assert(value) } end
	function glib.g_variant_new_boolean(value)
		if value ~= 0 and value ~= 1 then error("a gboolean is TRUE or FALSE", 2) end
		return { type = "b", value = value }
	end
	function glib.g_variant_new_variant(value) return { type = "v", value = assert(value) } end
	function glib.g_variant_new_tuple(children, count)
		local tuple = { type = "(", items = {} }
		for index = 0, count - 1 do
			tuple.items[index + 1] = assert(children[index], "a tuple holds no NULL child")
			tuple.type = tuple.type .. children[index].type
		end
		tuple.type = tuple.type .. ")"
		return tuple
	end
	function glib.g_variant_get_child_value(value, index)
		return owned(assert(value.items and value.items[index + 1], "no such child"))
	end
	function glib.g_variant_get_variant(value)
		assert(value.type == "v", "not a boxed variant")
		return owned(value.value)
	end
	function glib.g_variant_get_boolean(value)
		assert(value.type == "b", "not a boolean variant")
		return value.value
	end
	function glib.g_variant_get_type_string(value) return value.type end
	function glib.g_variant_unref(value) world.ledger.drop("variant", value) end
end

--- Answers one call of the accessibility launcher's properties, nil to refuse it.
local function status_service(bus, method, parameters)
	local items = parameters.items
	if items[1].value ~= "org.a11y.Status" or items[2].value ~= "IsEnabled" then return nil end
	if method == "Get" and parameters.type == "(ss)" then
		return bus.reply or { type = "(v)", items = { { type = "v", value = { type = "b", value = bus.enabled and 1 or 0 } } } }
	end
	if method == "Set" and parameters.type == "(ssv)" and not bus.read_only then
		bus.enabled = items[3].value.value == 1
		return { type = "()", items = {} }
	end
	return nil
end

--- Adds the session bus: org.a11y.Bus owns the switch, started on demand.
--- @return table bus { enabled, timeouts, absent?, dormant?, read_only?, reply? }
local function session_bus(world, glib, gio)
	local bus = { enabled = true, timeouts = {} }
	local connection = {}
	function gio.g_bus_get_sync(kind, _, slot)
		if bus.absent or kind ~= SESSION_BUS then slot[0] = world.ledger.take("error", {}); return nil end
		return world.ledger.take("bus connection", connection)
	end
	function gio.g_dbus_connection_call_sync(on, name, path, iface, method, parameters, _, flags, timeout_ms, _, slot)
		assert(on == connection, "a bus connection is required")
		bus.timeouts[#bus.timeouts + 1] = timeout_ms
		local reply = nil
		if name == "org.a11y.Bus" and path == "/org/a11y/bus" and iface == "org.freedesktop.DBus.Properties"
			and not (bus.dormant and flags == NO_AUTO_START) then
			reply = status_service(bus, method, parameters)
		end
		if not reply then slot[0] = world.ledger.take("error", {}); return nil end
		return world.ledger.take("variant", reply)
	end
	variants(world, glib)
	return bus
end

--- Builds the three GLib libraries over one shared state.
--- @param world table { now, answers, ledger, readable(fd) }; receives loop and bus.
--- @return table libraries File name to symbols.
function M.libraries(world)
	local glib, gobject, gio = {}, {}, {}
	world.loop = main_loop(world, glib)
	world.bus = session_bus(world, glib, gio)
	function glib.g_error_free(owned) world.ledger.drop("error", owned) end
	-- The objects of the accessibility tree the worker keeps for itself.
	local kept = {}
	function gobject.g_object_ref(object)
		kept[object] = world.ledger.take("object", {})
		return object
	end
	function gobject.g_object_unref(owned)
		if kept[owned] then
			world.ledger.drop("object", kept[owned])
			kept[owned] = nil
			return
		end
		world.ledger.drop(owned and owned.registered and "listener" or "bus connection", owned)
	end
	return { ["libglib-2.0.so.0"] = glib, ["libgobject-2.0.so.0"] = gobject, ["libgio-2.0.so.0"] = gio }
end

return M
