--- tests/support/platform/atspi_answers_library.lua

--- ==============================================================================
--- MODULE: Scripted Accessibility Library
--- DESCRIPTION:
--- The part of libatspi, GObject and GLib the focus adapters call, over a tree
--- of nodes a test describes. Ownership follows the documented transfer rules:
--- children, state sets, text interfaces, names and ranges belong to the caller.
--- ==============================================================================

local M = {}

local Native = require("tests.support.platform.atspi_answers_native")

-- AtspiStateType.
local ACTIVE, FOCUSED = 1, 12
-- What the two runtime type functions answer, and the kind each one accepts.
local TYPES = { [11] = "accessible", [22] = "application" }

--- Builds one accessible node.
--- @param fields table { name, role, focused, active, states, bus, path, text, attributes, pid, opaque_states } then its children.
--- @return table node
function M.node(fields)
	local node = { kind = "accessible", children = {}, app = { kind = "application", bus_name = fields.bus or ":1.7" },
		path = fields.path or "/node" }
	for key, value in pairs(fields) do
		if type(key) == "number" then node.children[key] = value else node[key] = value end
	end
	if node.text then node.text.kind = "text" end
	node.states = fields.states or (fields.focused and 2 ^ FOCUSED or 0) + (fields.active and 2 ^ ACTIVE or 0)
	return node
end

--- The questions about one accessible.
local function accessible_functions(native, functions)
	local held = native.held
	function functions.atspi_accessible_get_child_count(node) return #held(node).children end
	function functions.atspi_accessible_get_child_at_index(node, index)
		return native.lend(held(node).children[index + 1] or nil)
	end
	function functions.atspi_accessible_get_state_set(node)
		held(node)
		return native.lend({ kind = "state set", accessible = not node.opaque_states and node or nil,
			states = node.states, node = node })
	end
	function functions.atspi_state_set_contains(set, state)
		return held(set).node.states % 2 ^ (state + 1) >= 2 ^ state and 1 or 0
	end
	function functions.atspi_accessible_get_role(node) return held(node).role or 0 end
	function functions.atspi_accessible_get_process_id(node) return held(node).pid or 0 end
	function functions.atspi_accessible_get_name(node)
		return held(node).name and native.allocate({ text = node.name })
	end
	function functions.atspi_accessible_get_attributes(node)
		return held(node).attributes and native.lend({ kind = "attributes", values = node.attributes })
	end
	function functions.atspi_accessible_get_text_iface(node) return native.lend(held(node).text) end
	function functions.atspi_accessible_clear_cache(node) native.cleared[#native.cleared + 1] = held(node) end
end

--- The questions about one text interface.
local function text_functions(native, functions)
	local held = native.held
	function functions.atspi_text_get_n_selections(text) return held(text).count or #(text.selections or {}) end
	function functions.atspi_text_get_caret_offset(text) return held(text).caret end
	function functions.atspi_text_get_character_count(text) return #held(text).content end
	function functions.atspi_text_get_selection(text, index)
		local range = held(text).selections[index + 1]
		return range and native.allocate({ start_offset = range[1], end_offset = range[2] }) or Native.null("atspi_text_get_selection")
	end
	function functions.atspi_text_get_text(text, first, last)
		return native.allocate({ text = held(text).content:sub(first + 1, last) })
	end
	-- Coordinate type 0 is the screen; any other one is offset from it.
	function functions.atspi_text_get_character_extents(text, offset, coordinates)
		local box = held(text).boxes[offset]
		return box and native.allocate({ x = box[1] + 1000 * coordinates, y = box[2], width = box[3], height = box[4] })
			or Native.null("atspi_text_get_character_extents")
	end
end

--- Builds the stand-in of the three libraries over a desktop.
--- @param desktop table|nil Root node; nil when the library has none to give.
--- @return table native As the native stand-in, with `cleared`, `initialized` and `init_code`.
function M.new(desktop)
	local native = Native.new()
	native.cleared, native.initialized, native.init_code = {}, 1, 0
	local functions = {
		atspi_is_initialized = function() return native.initialized end,
		atspi_init = function() return native.init_code end,
		atspi_get_desktop = function(index) return index == 0 and native.lend(desktop) or nil end,
		atspi_object_get_type = function() return 11 end,
		atspi_application_get_type = function() return 22 end,
	}
	accessible_functions(native, functions)
	text_functions(native, functions)
	native.define("libatspi.so.0", functions)
	native.define("libgobject-2.0.so.0", {
		g_object_ref = function(object) return native.lend(native.held(object)) end,
		g_object_unref = native.give_back,
		g_type_check_instance_is_a = function(object, kind) return object ~= nil and object.kind == TYPES[kind] and 1 or 0 end,
	})
	native.define("libglib-2.0.so.0", {
		g_free = native.free, g_error_free = native.free,
		g_hash_table_lookup = function(attributes, key) return native.held(attributes).values[key] end,
		g_hash_table_unref = native.give_back,
	})
	return native
end

--- Builds a desktop whose one active window holds a field.
--- @param field table From node().
--- @param window_fields table|nil Fields of the window, over an active frame.
--- @return table desktop
--- @return table window
function M.desktop(field, window_fields)
	local fields = { name = "Window", role = 23, active = true, bus = ":1.8", path = "/window", field }
	for key, value in pairs(window_fields or {}) do fields[key] = value end
	local window = M.node(fields)
	return M.node({ role = 14, M.node({ role = 75, window }) }), window
end

--- Runs a body with a fresh focus adapter over a desktop.
--- @param desktop table|nil Root node.
--- @param body function Receives the adapter and the stand-in.
function M.with_focus(desktop, body)
	local native = M.new(desktop)
	Native.with(native, function() body(require("platform.focus.atspi_focus"), native) end)
end

--- Runs a body with the native reader and the retained focused field of a desktop.
--- @param fields table Fields of the focused field, over an ordinary text field.
--- @param body function Receives the reader, the retained field, the stand-in and the retained window.
function M.with_field(fields, body)
	local field = M.node({ role = 61, focused = true, path = "/field", text = fields.text, name = fields.name, pid = fields.pid })
	M.with_focus(M.desktop(field), function(Focus, native)
		local _, conclusive, handles = Focus._get_native_watch_snapshot()
		assert(conclusive, "the scripted field is found")
		body(handles.backend, handles.focus, native, handles.window)
		Focus._release_native_watch_focus(handles)
	end)
end

return M
