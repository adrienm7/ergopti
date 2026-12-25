--- tests/support/platform/compositor_focus_wayland.lua

--- ==============================================================================
--- MODULE: Wayland Client Library Double for the COSMIC Worker
--- DESCRIPTION:
--- A libwayland-client whose compositor is the test. It reads the interface
--- tables the worker built the way the real library does: an event finds its
--- slot by the table's order, its arguments by the table's signature, and a
--- new object gets the interface the table's types name.
--- ==============================================================================

local M = {}

local Native = require("tests.support.platform.compositor_focus_native")
local helpers = require("tests.helpers")
local ffi = require("ffi")

local WORKER = "platform.focus.cosmic_toplevel_worker"
local LIBRARY = "libwayland-client.so.0"
-- Calls on a lost connection a worker may make before the test calls it stuck.
local LOST_CALLS = 5
-- The state an activated window reports.
local ACTIVATED = 2
local POINTER_BYTES = ffi.sizeof("void *")
local C_TYPES = { n = "void *", o = "void *", s = "const char *", a = "struct wl_array *", u = "uint32_t",
	i = "int32_t" }
-- The library's own registry interface, as wayland.xml declares it.
local REGISTRY = { name = "wl_registry", events = { { "global", "usu" }, { "global_remove", "u" } } }




-- ======================================
-- ======================================
-- ======= 1/ Interface Tables ==========
-- ======================================
-- ======================================

--- Splits a signature into its first version and its argument letters.
local function signature_of(text)
	local since, letters = text:match("^(%d*)(%a*)$")
	return tonumber(since) or 1, letters
end

--- Reads one message table of an interface.
local function read_messages(native, array, count)
	local messages = {}
	if count > 0 then native.readable(array, count * ffi.sizeof("struct wl_message")) end
	for index = 0, count - 1 do
		local message = array[index]
		local signature = native.text(message.signature)
		local types = {}
		local _, letters = signature_of(signature)
		if #letters > 0 then native.readable(message.types, #letters * POINTER_BYTES) end
		for position = 1, #letters do types[position] = message.types[position - 1] end
		messages[index + 1] = { native.text(message.name), signature, types }
	end
	return messages
end

--- Reads an interface the worker built.
--- @return table description { name, version, methods, events }
local function read_interface(native, pointer)
	native.readable(pointer, ffi.sizeof("struct wl_interface"))
	return { name = native.text(pointer.name), version = pointer.version,
		methods = read_messages(native, pointer.methods, pointer.method_count),
		events = read_messages(native, pointer.events, pointer.event_count) }
end

--- An interface's messages with each object type named, for a comparison.
--- @param native table
--- @param messages table
--- @return table Array of { name, signature, type names }.
local function named_messages(native, messages)
	local named = {}
	for index, message in ipairs(messages) do
		local types = {}
		for position in ipairs({ message[2]:gsub("%d", ""):byte(1, -1) }) do
			local pointer = message[3][position]
			types[position] = pointer ~= nil and native.text(pointer.name) or "-"
		end
		named[index] = { message[1], message[2], table.concat(types, ",") }
	end
	return named
end




-- ======================================
-- ======================================
-- ======= 2/ Requests ==================
-- ======================================
-- ======================================

--- Creates a proxy, the client's end of one protocol object.
local function new_proxy(world, interface, version)
	local proxy = { interface = interface, version = version }
	world.proxies[#world.proxies + 1] = proxy
	world.native.pointer(proxy)
	return proxy
end

--- Reads the registry's bind request.
local function read_bind(world, args, created)
	local bind = { global = args[0].u, interface = world.native.text(args[1].s), version = args[2].u, id = args[3].n }
	world.binds[#world.binds + 1] = bind
	assert(created.name == bind.interface, "the bound object has another interface than the request names")
end

--- Reads a constructor of the info object: the COSMIC handle of a window.
local function read_extension(world, proxy, opcode, args, interface)
	local request = assert(proxy.interface.methods[opcode + 1], "no such request")
	local since, letters = signature_of(request[2])
	assert(letters == "no" and since <= proxy.version, request[1] .. " creates no object in this version")
	assert(request[3][1] == interface, "the request creates another interface")
	assert(args[0].n == 0, "a new object's id is the library's to give")
	local extended = world.native.object(args[1].o)
	assert(world.native.text(request[3][2].name) == extended.interface.name, "the request takes another interface")
	return extended
end

--- Answers a request that creates an object; NULL when the test refuses it.
local function construct(world, proxy, opcode, args, interface, version)
	local parent = proxy.interface.name
	if parent == "wl_display" then
		assert(opcode == 1 and args[0].n == 0 and world.native.address(interface) == world.registry_interface,
			"the display creates a registry only")
		world.registry = new_proxy(world, REGISTRY, version)
		return world.refuses ~= "wl_registry" and world.registry or nil
	end
	local created = read_interface(world.native, interface)
	local extended = nil
	if parent == "wl_registry" then
		assert(opcode == 0, "the registry binds only")
		read_bind(world, args, created)
	else
		extended = read_extension(world, proxy, opcode, args, interface)
	end
	if world.refuses == created.name then return nil end
	local child = new_proxy(world, created, version)
	child.extends = extended
	world.objects[created.name] = child
	return child
end

--- One step of the script, or a lost connection once it is over.
local function advance(world, steps)
	if world.collects then collectgarbage() end
	local step = table.remove(steps, 1)
	if not step then
		world.lost = world.lost + 1
		assert(world.lost <= LOST_CALLS, "the worker keeps reading a lost connection")
		return -1
	end
	local status = step(world)
	return type(status) == "number" and status or 0
end

--- The library the worker loads.
local function new_library(world)
	local native = world.native
	local registry = ffi.new("struct wl_interface[1]")
	world.registry_interface = native.address(registry)
	local display = { interface = { name = "wl_display" }, version = world.display_version }
	local wl = { wl_registry_interface = registry }
	function wl.wl_display_connect(name)
		assert(name == nil, "the session's own display is meant")
		return native.pointer(world.refuses ~= "wl_display" and display or nil)
	end
	function wl.wl_display_disconnect(pointer)
		assert(native.object(pointer) == display)
		world.disconnected = world.disconnected + 1
	end
	function wl.wl_display_roundtrip(pointer)
		assert(native.object(pointer) == display)
		world.round_trips = world.round_trips + 1
		-- A compositor with nothing more to say still answers.
		return #world.first > 0 and advance(world, world.first) or 0
	end
	function wl.wl_display_dispatch(pointer)
		assert(native.object(pointer) == display)
		return advance(world, world.dispatches)
	end
	function wl.wl_proxy_get_version(pointer) return native.object(pointer).version end
	function wl.wl_proxy_marshal_array_constructor_versioned(pointer, opcode, args, interface, version)
		return native.pointer(construct(world, native.object(pointer), opcode, args, interface, version))
	end
	function wl.wl_proxy_add_listener(pointer, implementation, data)
		local proxy = native.object(pointer)
		assert(data == nil and proxy.listener == nil, "one listener per object")
		if world.refuses_listener == proxy.interface.name then return -1 end
		-- The library keeps the address alone: the worker owns the memory behind it.
		proxy.listener_address = native.address(implementation)
		proxy.listener = ffi.cast("void **", proxy.listener_address)
		return 0
	end
	function wl.wl_proxy_marshal_array(pointer, opcode, args)
		local proxy = native.object(pointer)
		assert(not proxy.destroyed and args == nil, "a request on a destroyed object")
		proxy.requests = (proxy.requests or "") .. proxy.interface.methods[opcode + 1][1]
	end
	function wl.wl_proxy_destroy(pointer)
		local proxy = native.object(pointer)
		assert(not proxy.destroyed, "an object is destroyed twice")
		proxy.destroyed = true
	end
	return native.declared(wl)
end




-- ======================================
-- ======================================
-- ======= 3/ Compositor ================
-- ======================================
-- ======================================

--- Turns an event's argument into what the C listener receives.
--- @return any value, table|nil created The object a new id names.
local function event_argument(world, proxy, letter, type_pointer, value)
	if letter == "n" then
		local created = new_proxy(world, read_interface(world.native, type_pointer), proxy.version)
		return world.native.pointer(created), created
	end
	if letter == "o" then return world.native.pointer(value) end
	if letter == "a" then
		-- What lies past the array's size is not the event's: every word of it would say « activated ».
		local words = (#value + 1) * 16
		local data = ffi.new("uint32_t[?]", words)
		for index = 0, words - 1 do data[index] = value[index + 1] or ACTIVATED end
		return ffi.new("struct wl_array", { #value * 4, #value * 4, data }), nil, data
	end
	return value
end

--- Sends one event of the compositor to the worker, as libwayland dispatches it.
--- @param world table
--- @param proxy table The object the event belongs to.
--- @param name string The event's name in the protocol.
--- @return table|nil created The object the event creates.
function M.send(world, proxy, name, ...)
	local events = proxy.interface.events
	local position = nil
	for index, event in ipairs(events) do if event[1] == name then position = index end end
	assert(position, proxy.interface.name .. " declares no event " .. name)
	local since, letters = signature_of(events[position][2])
	assert(since <= proxy.version, name .. " belongs to a later version")
	assert(#letters == select("#", ...), name .. " takes " .. #letters .. " arguments")
	-- The library drops the events of an object the client destroyed.
	if proxy.destroyed or not proxy.listener then return nil end
	local kinds, values, created, kept = { "void *", "void *" }, {}, nil, {}
	for index = 1, #letters do
		local letter = letters:sub(index, index)
		local made
		values[index], made, kept[index] = event_argument(world, proxy, letter, (events[position][3] or {})[index],
			(select(index, ...)))
		created = made or created
		kinds[#kinds + 1] = C_TYPES[letter]
	end
	world.native.readable(proxy.listener, position * POINTER_BYTES)
	local handler = ffi.cast("void (*)(" .. table.concat(kinds, ", ") .. ")", proxy.listener[position - 1])
	assert(handler ~= nil, name .. " has no callback")
	handler(nil, world.native.pointer(proxy), unpack(values, 1, #letters))
	return created
end

--- Announces a window with its first title, app_id and states, uncommitted.
--- @param world table
--- @param title string
--- @param app_id string
--- @param states table
--- @return table handle, table|nil states_handle The object its states come
---   from, nil when the worker asked for none.
function M.announce(world, title, app_id, states)
	local list = world.objects[M.LIST]
	local handle = M.send(world, list or world.objects[M.INFO], "toplevel", 0)
	local extension = not list and handle or nil
	for _, proxy in ipairs(world.proxies) do if proxy.extends == handle then extension = proxy end end
	M.send(world, handle, "title", title)
	M.send(world, handle, "app_id", app_id)
	if extension then M.send(world, extension, "state", states) end
	return handle, extension
end

M.INFO = "zcosmic_toplevel_info_v1"
M.LIST = "ext_foreign_toplevel_list_v1"

--- The interface of an object as the worker described it, types named.
--- @param world table
--- @param proxy table
--- @return table { name, version, methods, events }
function M.describe(world, proxy)
	local interface = proxy.interface
	return { name = interface.name, version = interface.version,
		methods = named_messages(world.native, interface.methods),
		events = named_messages(world.native, interface.events) }
end

--- Creates a compositor.
--- @param options table { globals = { { name, interface, version } }, first = { step },
---   dispatches = { step }, refuses?, refuses_listener?, collects?, stdout_after? }.
---   A step gets the world and may return the library's status.
--- @return table world
function M.new(options)
	local world = { native = Native.new(), proxies = {}, binds = {}, objects = {}, records = {}, disconnected = 0,
		lost = 0, round_trips = 0, display_version = 1, dispatches = options.dispatches or {}, refuses = options.refuses,
		refuses_listener = options.refuses_listener, collects = options.collects }
	world.first = { function()
		for _, global in ipairs(options.globals) do M.send(world, world.registry, "global", unpack(global)) end
	end }
	for _, step in ipairs(options.first or {}) do world.first[#world.first + 1] = step end
	world.native.libraries[LIBRARY] = function() return new_library(world) end

	--- Runs the worker in this process until it stops.
	--- @return table world With ok, detail and parent_gone set.
	function world.run()
		world.ok, world.detail, world.parent_gone = world.native.run(function()
			return helpers.fresh_module(WORKER).run(LIBRARY, options.daemon_pid or world.native.parent_pid, function(record)
				world.records[#world.records + 1] = record
				return #world.records ~= options.stdout_closes_at
			end)
		end)
		return world
	end

	return world
end

return M
