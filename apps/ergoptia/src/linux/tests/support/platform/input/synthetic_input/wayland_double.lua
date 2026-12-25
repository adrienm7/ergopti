--- tests/support/platform/input/synthetic_input/wayland_double.lua

--- ==============================================================================
--- MODULE: Wayland Compositor Double
--- DESCRIPTION:
--- The libwayland-client calls the clipboard owner makes, over a compositor the
--- case scripts: the globals it announces, the objects it makes and the events
--- each dispatch delivers. Every request is kept with its arguments read as its
--- own signature says.
--- ==============================================================================

local M = {}

local real = require("ffi")
local Native = require("tests.support.platform.input.synthetic_input.native_double")

M.SONAME = "wayland-double"
M.CONNECTION = 6

--- A numbered object, as the pointer the library hands out.
local function object(id) return real.cast("void *", id) end

--- The name behind a pointer.
local function id_of(pointer) return tonumber(real.cast("intptr_t", pointer)) end

--- The messages of one interface side: { { name, signature, type names }, ... }.
--- @param messages cdata
--- @param count integer
--- @return table
local function messages_of(messages, count)
	local list = {}
	for index = 0, count - 1 do
		local message = messages[index]
		local signature, kinds = real.string(message.signature), {}
		local arguments = select(2, signature:gsub("%a", ""))
		for argument = 0, arguments - 1 do
			local kind = message.types[argument]
			kinds[argument + 1] = kind ~= nil and real.string(kind.name) or "-"
		end
		list[index + 1] = real.string(message.name) .. " " .. signature .. " " .. table.concat(kinds, ",")
	end
	return list
end

--- An interface the owner described itself.
--- @param interface cdata
--- @return table { name, version, requests, events }
function M.describe(interface)
	return { name = real.string(interface.name), version = interface.version,
		requests = messages_of(interface.methods, interface.method_count), events = messages_of(interface.events, interface.event_count) }
end

--- A scripted compositor.
--- @param changes table|nil Fields replaced for the case: globals { { id, interface, version } },
---   missing (object name that is never made), roundtrips (answers), dispatches (functions).
--- @return table compositor; compositor.library(world) answers its library.
function M.new(changes)
	local compositor = { globals = { { 3, "wl_seat", 8 }, { 4, "ext_data_control_manager_v1", 1 } }, objects = {}, requests = {},
		interfaces = {}, roundtrips = {}, dispatches = {}, listeners = {}, disconnected = false }
	for name, value in pairs(changes or {}) do compositor[name] = value end
	local names = { [1] = "display" }

	--- Makes an object unless the case refuses it.
	local function make(name)
		compositor.objects[#compositor.objects + 1] = name
		if compositor.missing == name then return object(0) end
		local id = #names + 1
		names[id] = name
		return object(id)
	end
	--- The object of an earlier request, by name.
	function compositor.name_of(pointer) return names[id_of(pointer)] end

	function compositor.library(world)
		local wl = { wl_registry_interface = real.new("struct wl_interface[1]"), wl_seat_interface = real.new("struct wl_interface[1]") }
		compositor.seat_name = real.new("char[8]", "wl_seat")
		wl.wl_seat_interface[0].name = compositor.seat_name
		world.anchors[1] = wl
		function wl.wl_display_connect(name)
			assert(name == nil, "the session's own display")
			return object(compositor.no_display and 0 or 1)
		end
		function wl.wl_proxy_get_version(proxy) return id_of(proxy) == 1 and 1 or error("another proxy", 0) end
		function wl.wl_display_get_fd() return M.CONNECTION end
		function wl.wl_proxy_marshal_array_constructor_versioned(proxy, opcode, arguments, interface, version)
			local from = names[id_of(proxy)]
			if from == "display" then
				assert(opcode == 1 and version == 1, "get_registry")
				return make("registry")
			end
			if from == "registry" then
				assert(opcode == 0, "bind")
				local bound = real.string(arguments[1].s)
				compositor.requests[#compositor.requests + 1] = { "bind", arguments[0].u, bound, arguments[2].u, arguments[3].n, version }
				if bound ~= "wl_seat" then compositor.interfaces.manager = M.describe(interface) end
				return make(bound == "wl_seat" and "seat" or "manager")
			end
			local kind = assert(({ [0] = "source", [1] = "device" })[opcode], "a request of the manager")
			compositor.interfaces[kind] = M.describe(interface)
			if kind == "device" then compositor.interfaces.offer = M.describe(interface.events[0].types[0]) end
			compositor.requests[#compositor.requests + 1] = { from .. "." .. kind, arguments[0].n,
				kind == "device" and names[id_of(arguments[1].o)] or nil, version }
			return make(kind)
		end
		function wl.wl_proxy_marshal_array(proxy, opcode, arguments)
			local from = names[id_of(proxy)]
			compositor.requests[#compositor.requests + 1] = { from, opcode,
				from == "source" and real.string(arguments[0].s) or names[id_of(arguments[0].o)] }
		end
		function wl.wl_proxy_add_listener(proxy, listener, data)
			assert(data == nil, "a listener without data")
			compositor.listeners[names[id_of(proxy)]] = { Native.callback(world, listener[0]), Native.callback(world, listener[1]) }
		end
		function wl.wl_display_roundtrip()
			local registry = compositor.listeners.registry
			for _, global in ipairs(registry and not compositor.announced and compositor.globals or {}) do
				registry[1](nil, nil, global[1], global[2], global[3])
			end
			compositor.announced = true
			registry[2](nil, nil, 99)
			local answer = table.remove(compositor.roundtrips, 1)
			if type(answer) == "function" then answer = answer(compositor) end
			return answer or 0
		end
		function wl.wl_display_dispatch()
			local deliver = table.remove(compositor.dispatches, 1)
			if not deliver then error("the owner waits for an event that never comes", 0) end
			return deliver(compositor) or 0
		end
		return wl
	end
	return compositor
end

return M
