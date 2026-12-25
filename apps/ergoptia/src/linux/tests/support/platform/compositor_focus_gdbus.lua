--- tests/support/platform/compositor_focus_gdbus.lua

--- ==============================================================================
--- MODULE: GDBus and GLib Double for the Desktop Focus Worker
--- DESCRIPTION:
--- A session bus whose desktop is the test. Values are counted as GVariant
--- counts them: a new one floats until a tuple or a call takes it, a child or
--- a reply belongs to the caller, and memory is overwritten once released, so
--- a leak, a double release and a read after release are all seen.
--- ==============================================================================

local M = {}

local Native = require("tests.support.platform.compositor_focus_native")
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local ffi = require("ffi")

local WORKER = "platform.focus.compositor_focus_worker"
local GIO, GLIB = "libgio-2.0.so.0", "libglib-2.0.so.0"
local FREED_BYTE = 63




-- ======================================
-- ======================================
-- ======= 1/ Values ====================
-- ======================================
-- ======================================

--- Creates a value the caller owns.
--- @param world table
--- @param kind string The GVariant type string.
--- @param value any A leaf's value, a tuple's children or a dictionary.
--- @return table variant
function M.variant(world, kind, value)
	local variant = { kind = kind, value = value, refs = 1 }
	if type(value) == "string" then variant.text = ffi.new("char[?]", #value + 1, value) end
	world.variants[#world.variants + 1] = variant
	return variant
end

--- Creates a tuple of leaves, "(ssss)" and { "a", "b", "c", "d" }.
local function tuple(world, kind, values)
	local children, letters = {}, kind:match("^%((%a*)%)$")
	for index = 1, #(letters or "") do children[index] = M.variant(world, letters:sub(index, index), values[index]) end
	return M.variant(world, kind, letters and children or values)
end

--- Drops one reference; the last one frees the memory and the children.
local function release(variant)
	assert(variant.refs > 0, "a value is released twice")
	variant.refs = variant.refs - 1
	if variant.refs > 0 then return end
	if variant.text then ffi.fill(variant.text, #variant.value, FREED_BYTE) end
	if type(variant.value) == "table" then for _, child in pairs(variant.value) do release(child) end end
end

--- Lets a container or a call take a floating value.
local function sink(variant)
	assert(variant.floating, "only a new value can be given away")
	variant.floating = nil
	return variant
end

--- A value still held, read as one type.
local function read(world, pointer, kind)
	local variant = world.native.object(pointer)
	assert(variant.refs > 0, "a released value is read")
	assert(not kind or variant.kind == kind, "a " .. variant.kind .. " value is read as " .. tostring(kind))
	return variant
end

--- The types of the values nobody released.
local function leaked(world)
	local kinds = {}
	for _, variant in ipairs(world.variants) do if variant.refs > 0 then kinds[#kinds + 1] = variant.kind end end
	return kinds
end

--- The value functions of libgio's GLib.
local function value_symbols(world)
	local native = world.native
	local function floating(kind, value)
		local variant = M.variant(world, kind, value)
		variant.floating = true
		return native.pointer(variant)
	end
	local function borrow(variant)
		variant.refs = variant.refs + 1
		return native.pointer(variant)
	end
	return {
		g_variant_new_string = function(text) return floating("s", text) end,
		g_variant_new_uint32 = function(number) return floating("u", number) end,
		g_variant_new_tuple = function(array, count)
			local children, kinds = {}, {}
			for index = 1, count do
				children[index] = sink(read(world, array[index - 1]))
				kinds[index] = children[index].kind
			end
			return floating("(" .. table.concat(kinds) .. ")", children)
		end,
		g_variant_get_type_string = function(pointer) return read(world, pointer).kind end,
		g_variant_get_child_value = function(pointer, index)
			return borrow(assert(read(world, pointer).value[index + 1], "a value past the tuple's end is read"))
		end,
		g_variant_get_string = function(pointer, length)
			assert(length == nil)
			return read(world, pointer, "s").text
		end,
		g_variant_get_uint32 = function(pointer) return read(world, pointer, "u").value end,
		g_variant_get_boolean = function(pointer) return read(world, pointer, "b").value and 1 or 0 end,
		g_variant_get_double = function(pointer) return read(world, pointer, "d").value end,
		g_variant_lookup_value = function(pointer, key, expected)
			local found = read(world, pointer, "a{sv}").value[key]
			assert(expected == nil)
			return found and borrow(found) or native.pointer(nil)
		end,
		g_variant_unref = function(pointer) release(native.object(pointer)) end,
	}
end




-- ======================================
-- ======================================
-- ======= 2/ Bus and Main Loop =========
-- ======================================
-- ======================================

--- Reports a refusal through a GError slot, as GLib's functions do.
local function refuse(world, slot, message)
	local text = ffi.new("char[?]", #message + 1, message)
	local failure = ffi.new("struct { uint32_t domain; int code; char *message; }", { 1, 1, text })
	world.errors[#world.errors + 1] = { failure = failure, text = text }
	slot[0] = ffi.cast("void *", failure)
end

--- Answers one call of the worker with the test's service.
local function call_service(world, request, slot)
	world.calls[#world.calls + 1] = request
	local service = world.services[request.method]
	local kind, values
	if service then kind, values = service(world, unpack(request.arguments)) end
	if not kind then
		refuse(world, slot, "no answer")
		return nil
	end
	return tuple(world, kind, values)
end

--- The bus functions.
local function bus_symbols(world)
	local native = world.native
	local bus, node, interface = world.bus, world.node, {}
	return {
		g_bus_get_sync = function(bus_type, cancellable, slot)
			assert(bus_type == 2 and cancellable == nil, "the session bus is meant")
			if world.refuses == "bus" then refuse(world, slot, "no session bus"); return native.pointer(nil) end
			return native.pointer(world.refuses ~= "connection" and bus or nil)
		end,
		g_dbus_connection_call_sync = function(connection, name, path, iface, method, parameters, reply_type, flags,
			timeout, cancellable, slot)
			assert(native.object(connection) == bus and reply_type == nil and cancellable == nil)
			local given = parameters ~= nil and sink(read(world, parameters)) or nil
			local arguments = {}
			for index, child in ipairs(given and given.value or {}) do arguments[index] = child.value end
			local reply = call_service(world, { name = name, path = path, interface = iface, method = method,
				arguments = arguments, flags = flags, timeout = timeout, kind = given and given.kind }, slot)
			if given then release(given) end
			return native.pointer(reply)
		end,
		g_dbus_connection_is_closed = function(connection)
			assert(native.object(connection) == bus)
			return world.bus_closed and 1 or 0
		end,
		g_dbus_node_info_new_for_xml = function(xml, slot)
			if world.refuses == "xml" then refuse(world, slot, "bad XML"); return native.pointer(nil) end
			node.xml = xml
			return native.pointer(node)
		end,
		g_dbus_node_info_lookup_interface = function(info, name)
			assert(native.object(info) == node)
			world.interface = name
			local found = node.xml:find('<interface name="' .. name .. '">', 1, true)
			return native.pointer(found and world.refuses ~= "interface" and interface or nil)
		end,
		g_dbus_connection_register_object = function(connection, path, info, vtable, data, free_data, slot)
			assert(native.object(connection) == bus and native.object(info) == interface)
			assert(data == nil and free_data == nil)
			if world.refuses == "object" then refuse(world, slot, "already exported"); return 0 end
			if world.refuses == "registration" then return 0 end
			world.object_path, world.method_call = path, vtable.method_call
			return 1
		end,
		g_dbus_node_info_unref = function(info) native.object(info).released = (node.released or 0) + 1 end,
		g_object_unref = function(connection) native.object(connection).released = (bus.released or 0) + 1 end,
		g_error_free = function(failure)
			for _, known in ipairs(world.errors) do
				if native.address(known.failure) == native.address(failure) then
					assert(not known.freed, "an error is freed twice")
					known.freed = true
					ffi.fill(known.text, ffi.sizeof(known.text) - 1, FREED_BYTE)
				end
			end
		end,
		g_dbus_method_invocation_return_value = function(invocation, value)
			local call = native.object(invocation)
			assert(value == nil and call.answer == nil, "one empty answer per call")
			call.answer = "accepted"
		end,
		g_dbus_method_invocation_return_dbus_error = function(invocation, name, message)
			local call = native.object(invocation)
			assert(call.answer == nil, "one answer per call")
			call.answer = name .. ": " .. message
		end,
	}
end

--- The main loop: it runs the test's steps until the worker quits it.
local function loop_symbols(world)
	local native, loop = world.native, world.loop
	return {
		g_main_loop_new = function(context, running)
			assert(context == nil and running == 0)
			return native.pointer(world.refuses ~= "loop" and loop or nil)
		end,
		g_main_loop_run = function(pointer)
			assert(native.object(pointer) == loop)
			loop.running = true
			while loop.running do
				local step = assert(table.remove(world.steps, 1), "the worker waits for ever")
				step(world)
			end
		end,
		g_main_loop_quit = function(pointer)
			assert(native.object(pointer) == loop)
			loop.running = false
		end,
		g_main_loop_unref = function(pointer) native.object(pointer).released = (loop.released or 0) + 1 end,
		g_timeout_add = function(interval, callback, data)
			assert(data == nil)
			world.timers[#world.timers + 1] = { interval = interval, callback = callback }
			return #world.timers
		end,
	}
end




-- ======================================
-- ======================================
-- ======= 3/ Desktop ===================
-- ======================================
-- ======================================

--- Calls the worker's object as a client of the bus does.
--- @param world table
--- @param sender string|nil The caller's unique name.
--- @param method string
--- @param arguments table|nil Strings.
--- @param kind string|nil Their type, "(ssss)" by default for four strings.
--- @return string answer "accepted", or the error's name and message.
function M.report(world, sender, method, arguments, kind)
	arguments = arguments or {}
	local call = {}
	local parameters = tuple(world, kind or "(" .. ("s"):rep(#arguments) .. ")", arguments)
	world.method_call(world.native.pointer(world.bus), sender, world.object_path, world.interface, method,
		world.native.pointer(parameters), world.native.pointer(call), nil)
	release(parameters)
	return call.answer
end

--- Lets the timers of one interval fire once; one that answers 0 is over.
--- @param world table
--- @param interval number Milliseconds.
--- @return number fired
function M.elapse(world, interval)
	local fired, left = 0, {}
	for _, timer in ipairs(world.timers) do
		local again = true
		if timer.interval == interval then
			fired = fired + 1
			again = timer.callback(nil) ~= 0
		end
		if again then left[#left + 1] = timer end
	end
	world.timers = left
	return fired
end

--- Creates a session bus and its desktop.
--- @param options table { service, owner?, services?, steps?, refuses?, silence? }.
--- @return table world
function M.new(options)
	local world = { native = Native.new(), variants = {}, errors = {}, calls = {}, timers = {}, bus = {}, node = {},
		loop = {}, steps = options.steps or {}, refuses = options.refuses, owner = options.owner }
	world.services = {
		RequestName = function() return "(u)", { 1 } end,
		GetNameOwner = function() if world.owner then return "(s)", { world.owner } end end,
	}
	for method, service in pairs(options.services or {}) do world.services[method] = service end
	world.native.libraries[GIO] = function()
		local symbols = value_symbols(world)
		for name, symbol in pairs(bus_symbols(world)) do symbols[name] = symbol end
		return world.native.declared(symbols)
	end
	world.native.libraries[GLIB] = function() return world.native.declared(loop_symbols(world)) end

	--- Runs the worker in this process until it stops, then takes stock.
	--- @return table world With ok, result, records, leaked and unfreed_errors set.
	function world.run()
		world.ok, world.result = world.native.run(function()
			return helpers.fresh_module(WORKER).run(options.service, options.daemon_pid or world.native.parent_pid,
				options.silence or 5000)
		end)
		world.records = {}
		for line in world.native.stdout:gmatch("([^\n]*)\n") do world.records[#world.records + 1] = assert(Json.decode(line)) end
		world.leaked, world.unfreed_errors = leaked(world), 0
		for _, failure in ipairs(world.errors) do
			if not failure.freed then world.unfreed_errors = world.unfreed_errors + 1 end
		end
		return world
	end

	return world
end

return M
