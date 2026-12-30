--- tests/support/platform/focus_windows/accessible_desktop.lua

--- ==============================================================================
--- MODULE: Scripted Accessible Desktop (Linux tests)
--- DESCRIPTION:
--- libatspi, GObject and GLib as Lua tables over a tree of windows, and one run
--- of the browser address worker against them, as the child process it is.
---
--- FEATURES & RATIONALE:
--- 1. Each object handed over is a reference of its own, each text and error an
---    allocation of its own: what the run did not release is reported.
--- ==============================================================================

local ffi = require("ffi")
local NativeLibrary = require("tests.support.platform.focus_windows.native_library")
local Session = require("tests.support.platform.focus_windows.session")

local M = {}

local PREFIXES = { "atspi_", "Atspi", "_Atspi", "g_" }
local NULL = ffi.cast("void *", nil)

--- The names a run needs to be told apart from the objects.
--- @param box table
--- @return table memory { object(node, kind), node_of(pointer), text(value), failure(node, request, slot) }
local function new_memory(box)
	local nodes, memory = {}, {}

	--- A new reference to one scripted object, NULL for none.
	function memory.object(node, kind)
		if node == nil then return NULL end
		local pointer = box.heap.own(ffi.new("uint8_t[1]"), kind or "object")
		nodes[box.address_of(pointer)] = node
		return pointer
	end
	function memory.node_of(pointer)
		return nodes[box.address_of(pointer)] or error("not an object of this desktop", 0)
	end
	function memory.text(value)
		if value == nil then return NULL end
		return ffi.cast("char *", box.heap.own(ffi.new("char[?]", #value + 1, value), "text"))
	end
	--- Sets the caller's error when this request is scripted to fail.
	function memory.failure(node, request, slot)
		if not (node.failing and node.failing[request]) then return false end
		slot[0] = box.heap.own(ffi.new("uint8_t[1]"), "error")
		return true
	end
	return memory
end

--- libatspi over the tree.
--- @param desktop table
--- @param memory table
--- @return table symbols
local function atspi_symbols(desktop, memory)
	local lib = {}
	function lib.atspi_init() return desktop.init or 0 end
	function lib.atspi_get_desktop(index) return memory.object(index == 0 and desktop.root or nil) end
	function lib.atspi_accessible_get_child_count(pointer, slot)
		local node = memory.node_of(pointer)
		if memory.failure(node, "count", slot) then return node.failing.count end
		return #(node.children or {})
	end
	function lib.atspi_accessible_get_child_at_index(pointer, index, slot)
		local child = memory.node_of(pointer).children[index + 1]
		if memory.failure(child, "reach", slot) then return child.failing.reach == "partly" and memory.object(child) or NULL end
		return memory.object(not child.gone and child or nil)
	end
	function lib.atspi_accessible_get_state_set(pointer)
		return memory.object(memory.node_of(pointer).states, "object")
	end
	function lib.atspi_state_set_contains(set, state)
		for _, held in ipairs(memory.node_of(set)) do if held == state then return 1 end end
		return 0
	end
	function lib.atspi_accessible_get_role(pointer, slot)
		local node = memory.node_of(pointer)
		memory.failure(node, "role", slot)
		return node.role or 0
	end
	function lib.atspi_accessible_get_name(pointer, slot)
		local node = memory.node_of(pointer)
		if memory.failure(node, "name", slot) then return node.failing.name end
		return memory.text(node.name)
	end
	function lib.atspi_accessible_get_document_iface(pointer)
		return memory.object(memory.node_of(pointer).document, "object")
	end
	function lib.atspi_document_get_document_attribute_value(document, attribute, slot)
		local held = memory.node_of(document)
		if memory.failure(held, attribute, slot) then return NULL end
		return memory.text(held[attribute])
	end
	return lib
end

--- Runs a body with the process's own output and exit replaced.
--- @param arguments table
--- @param body function
--- @return table result { output, errors, status }
local function as_process(arguments, body)
	local result = { output = "", errors = "" }
	local exited = {}
	local own_arg, own_exit, own_write, own_stderr = arg, os.exit, io.write, io.stderr
	arg = arguments
	os.exit = function(status) result.status = status; error(exited, 0) end
	io.write = function(...) result.output = result.output .. table.concat({ ... }) end
	io.stderr = { write = function(_, text) result.errors = result.errors .. text end }
	local ok, detail = pcall(body)
	arg, os.exit, io.write, io.stderr = own_arg, own_exit, own_write, own_stderr
	if not ok and detail ~= exited then error(detail, 0) end
	return result
end

--- Runs the worker once on a scripted desktop.
--- @param desktop table { root = node|nil, init, arguments, without = { [library] = true }, ffi = false|nil, cdef = function|nil }
---   A node is { role, name, states = { number }, children, document = { [attribute] = text }, failing, gone }.
--- @return table result { output, errors, status, balance }
function M.run_browser_worker(desktop)
	local libraries = {}
	local box = NativeLibrary.new(PREFIXES, libraries)
	local memory = new_memory(box)
	libraries["libatspi.so.0"] = atspi_symbols(desktop, memory)
	libraries["libgobject-2.0.so.0"] = { g_object_unref = function(pointer) box.heap.release(pointer, "object") end }
	libraries["libglib-2.0.so.0"] = {
		g_free = function(pointer) box.heap.release(pointer, "text") end,
		g_error_free = function(pointer) box.heap.release(pointer, "error") end,
	}
	for name in pairs(desktop.without or {}) do libraries[name] = nil end
	box.cdef_hook = desktop.cdef
	local result = as_process(desktop.arguments == nil and { "10", "100" } or desktop.arguments, function()
		Session.load("platform.focus.browser_url_worker", { ffi = desktop.ffi == nil and box.ffi })
	end)
	result.balance = box.heap.balance()
	return result
end

return M
