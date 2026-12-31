--- platform/focus/atspi_focus.lua

--- ==============================================================================
--- MODULE: AT-SPI Focus Query (Linux)
--- DESCRIPTION:
--- Queries the focused accessible through libatspi. The registry D-Bus interface
--- has no GetFocused method; focus is a state on accessible objects. This adapter
--- traverses the cached accessibility tree off the input path and returns the role
--- only when exactly one current focused object is found conclusively.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local ShellRunner = require("core.process.adapters.shell_runner")
local Timings = require("core.timing.engine.timings")
local Interpreter = require("core.process.interpreter")
local NamedField = require("platform.focus.atspi.named_field")
local NativeIdentity = require("platform.focus.atspi_native_identity")
local OwnedProcess = require("core.process.adapters.owned_process")
local Paths = require("core.fs.engine.paths")
local CaretText = require("platform.focus.atspi_caret_text")
local SelectionAnswer = require("platform.focus.atspi_selection_answer")
local ProcessLimits = require("ai.engine.policy.process_limits")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "platform.focus.atspi_focus"
local STATE_ACTIVE = 1
local STATE_FOCUSED = 12
-- AtspiCoordType: coordinates relative to the screen.
local ATSPI_COORD_TYPE_SCREEN = 0
local MAX_DEPTH = 64
local MAX_NODES = 4096

local _backend_for_test = nil
local _native_backend = nil
local _native_attempted = false
local _command_runner_for_test = nil
local _last_snapshot = nil





-- ===================================
-- ===================================
-- ======= 1/ Native Backend =========
-- ===================================
-- ===================================

local function load_native_backend()
	if _native_attempted then return _native_backend end
	_native_attempted = true

	local ok_ffi, ffi = pcall(require, "ffi")
	if not ok_ffi then return nil end
	local ok_cdef = pcall(ffi.cdef, [[
		typedef struct _AtspiAccessible AtspiAccessible;
		typedef struct _AtspiStateSet AtspiStateSet;
		typedef struct _GHashTable GHashTable;
		int atspi_init(void);
		int atspi_is_initialized(void);
		AtspiAccessible *atspi_get_desktop(int i);
		int atspi_accessible_get_child_count(AtspiAccessible *obj, void **error);
		AtspiAccessible *atspi_accessible_get_child_at_index(
			AtspiAccessible *obj, int child_index, void **error);
		AtspiStateSet *atspi_accessible_get_state_set(AtspiAccessible *obj);
		int atspi_state_set_contains(AtspiStateSet *set, int state);
		typedef struct { void *type; unsigned int references; void *data;
			AtspiAccessible *accessible; int64_t states; } ErgoptiAtspiStateSet;
		unsigned int atspi_accessible_get_role(AtspiAccessible *obj, void **error);
		unsigned int atspi_accessible_get_process_id(AtspiAccessible *obj, void **error);
		GHashTable *atspi_accessible_get_attributes(AtspiAccessible *obj, void **error);
		void *g_hash_table_lookup(GHashTable *hash_table, const void *key);
		void g_hash_table_unref(GHashTable *hash_table);
		void g_free(void *mem);
		void *g_object_ref(void *object);
		char *atspi_accessible_get_toolkit_name(void *object, void **error);
		void *atspi_accessible_get_parent(void *object, void **error);
		void g_object_unref(void *object);
		void atspi_accessible_clear_cache(AtspiAccessible *object);
		typedef struct { int start_offset; int end_offset; } ErgoptiAtspiSelectionRange;
		void *atspi_accessible_get_text_iface(AtspiAccessible *object);
		int atspi_text_get_n_selections(void *object, void **error);
		int atspi_text_get_caret_offset(void *object, void **error);
		int atspi_text_get_character_count(void *object, void **error);
		ErgoptiAtspiSelectionRange *atspi_text_get_selection(void *object, int index, void **error);
		char *atspi_text_get_text(void *object, int start_offset, int end_offset, void **error);
		typedef struct { int x; int y; int width; int height; } ErgoptiAtspiRect;
		ErgoptiAtspiRect *atspi_text_get_character_extents(void *object, int offset, int coord_type, void **error);
		void g_error_free(void *error);
	]])
	if not ok_cdef then return nil end

	local ok_atspi, atspi = pcall(ffi.load, "libatspi.so.0")
	local ok_gobject, gobject = pcall(ffi.load, "libgobject-2.0.so.0")
	local ok_glib, glib = pcall(ffi.load, "libglib-2.0.so.0")
	if not ok_atspi or not ok_gobject or not ok_glib then return nil end

	local function release_error(error_slot)
		if error_slot[0] ~= nil then
			glib.g_error_free(error_slot[0])
			error_slot[0] = nil
			return true
		end
		return false
	end

	local backend = {}
	function backend.root()
		if atspi.atspi_is_initialized() == 0 and atspi.atspi_init() ~= 0 then return nil end
		local root = atspi.atspi_get_desktop(0)
		return root ~= nil and root or nil
	end
	function backend.retain(node) return gobject.g_object_ref(node) end
	function backend.toolkit(node)
		local error_slot = ffi.new("void *[1]")
		local name = atspi.atspi_accessible_get_toolkit_name(node, error_slot)
		if release_error(error_slot) or name == nil then return nil end
		local text = ffi.string(name)
		glib.g_free(name)
		return text
	end
	function backend.parent(node)
		local error_slot = ffi.new("void *[1]")
		local parent = atspi.atspi_accessible_get_parent(node, error_slot)
		if release_error(error_slot) or parent == nil then return nil end
		return parent
	end
	function backend.clear(node) atspi.atspi_accessible_clear_cache(node) end
	function backend.clear_tree(node) atspi.atspi_accessible_clear_cache(node) end
	function backend.release(node)
		if node ~= nil then gobject.g_object_unref(node) end
	end
	--- Whether the application answers that a node has a state now, read from the
	--- set's public fields (atspi-stateset.h): atspi_state_set_contains() asks for
	--- the states just given once more. The set names the node it describes, so
	--- any other layout fails that check and asks again.
	--- @return boolean|nil nil when the application gave no answer.
	local function has_state(node, state)
		local states = atspi.atspi_accessible_get_state_set(node)
		if states == nil then return nil end
		local answered = ffi.cast("ErgoptiAtspiStateSet *", states)
		local present
		if answered.accessible == node then
			present = tonumber(answered.states % 2 ^ (state + 1)) >= 2 ^ state
		else
			present = atspi.atspi_state_set_contains(states, state) ~= 0
		end
		gobject.g_object_unref(states)
		return present
	end
	function backend.focused(node) return has_state(node, STATE_FOCUSED) end
	function backend.active(node) return has_state(node, STATE_ACTIVE) end
	function backend.field_state(field, window)
		return require("platform.focus.atspi.field_state").of_nodes(field, window,
			require("core.timing.engine.timings").ms("privacy", "atspi_probe_timeout_ms"))
	end
	function backend.role(node)
		local error_slot = ffi.new("void *[1]")
		local role = tonumber(atspi.atspi_accessible_get_role(node, error_slot))
		if release_error(error_slot) then return nil end
		return role
	end
	function backend.process_id(node)
		local error_slot = ffi.new("void *[1]")
		local pid = tonumber(atspi.atspi_accessible_get_process_id(node, error_slot))
		if release_error(error_slot) or not pid or pid <= 0 then return nil end
		return pid
	end
	function backend.identity(node)
		local identity = { name = "", attributes = {} }
		local native = NativeIdentity.capture and NativeIdentity.capture(node)
		if native then
			identity.native_bus_name = native.native_bus_name
			identity.native_object_path = native.native_object_path
		end
		identity.name = require("platform.focus.atspi.object_name").read(node)
		if identity.name == nil then return nil end

		local attrs_error = ffi.new("void *[1]")
		local attrs = atspi.atspi_accessible_get_attributes(node, attrs_error)
		if release_error(attrs_error) then return nil end
		if attrs ~= nil then
			for _, key in ipairs({ "id", "class", "placeholder-text", "xml-roles", "tag" }) do
				local value = glib.g_hash_table_lookup(attrs, key)
				if value ~= nil then identity.attributes[key] = ffi.string(value) end
			end
			glib.g_hash_table_unref(attrs)
		end
		return identity
	end
	function backend.selection(node, span)
		local text_object = atspi.atspi_accessible_get_text_iface(node)
		if text_object == nil then return nil, "selection_unavailable" end
		local function range()
			local slot = ffi.new("void *[1]")
			local count = tonumber(atspi.atspi_text_get_n_selections(text_object, slot))
			if release_error(slot) then return nil end
			if span then
				local caret = tonumber(atspi.atspi_text_get_caret_offset(text_object, slot))
				if release_error(slot) or count ~= 0 or caret ~= span.last then return nil end
				return { first = span.first, last = span.last }
			end
			if count ~= 1 then return nil, count == 0 and "no_selection" or "selection_unavailable" end
			local native = atspi.atspi_text_get_selection(text_object, 0, slot)
			local failed = release_error(slot)
			if native == nil then return nil end
			local first, last = tonumber(native.start_offset), tonumber(native.end_offset)
			glib.g_free(native)
			if failed or first < 0 or last <= first then return nil end
			if last - first > ProcessLimits.defaults().max_output_bytes then return nil, "too_long" end
			return { first = first, last = last }
		end
		local called, selected, reason = pcall(function()
			local before, why = range()
			if not before then return nil, why end
			local slot = ffi.new("void *[1]")
			local pointer = atspi.atspi_text_get_text(text_object, before.first, before.last, slot)
			local failed = release_error(slot)
			if pointer == nil then return nil end
			local text = ffi.string(pointer)
			glib.g_free(pointer)
			if failed or text == "" then return nil end
			local after = range()
			if not after or before.first ~= after.first or before.last ~= after.last then return nil end
			return { first = before.first, last = before.last, text = text }
		end)
		gobject.g_object_unref(text_object)
		if called and selected then return selected end
		return nil, called and reason or "selection_unavailable"
	end
	-- Only for an explicit action whose field holds no selection.
	function backend.caret_context(node, limit)
		return CaretText.read({ atspi = atspi, ffi = ffi, glib = glib, gobject = gobject, release_error = release_error }, node, limit)
	end
	--- Returns two results of `read` over a node's text interface, nil when it has none.
	local function with_text(node, read)
		local text_object = atspi.atspi_accessible_get_text_iface(node)
		if text_object == nil then return nil end
		local called, first, second = pcall(read, text_object, ffi.new("void *[1]"))
		gobject.g_object_unref(text_object)
		if called then return first, second end
	end
	local function caret_offset(text_object, slot)
		local offset = tonumber(atspi.atspi_text_get_caret_offset(text_object, slot))
		return not release_error(slot) and offset and offset >= 0 and offset or nil
	end
	-- Offsets only, never text: the resident privacy worker may ask them.
	function backend.caret_offset(node) return (with_text(node, caret_offset)) end
	function backend.selection_length(node)
		return (with_text(node, function(text_object, slot)
			local count = tonumber(atspi.atspi_text_get_n_selections(text_object, slot))
			if release_error(slot) or count == nil or count < 0 then return nil end
			if count == 0 then return 0 end
			local native = atspi.atspi_text_get_selection(text_object, 0, slot)
			local failed = release_error(slot)
			if native == nil then return nil end
			local first, last = tonumber(native.start_offset), tonumber(native.end_offset)
			glib.g_free(native)
			return not failed and first >= 0 and last >= first and last - first or nil
		end))
	end
	-- Geometry only, never text: the boxes of the characters after and before
	-- the caret, in screen coordinates (ATSPI_COORD_TYPE_SCREEN).
	function backend.caret_boxes(node)
		return with_text(node, function(text_object, slot)
			local offset = caret_offset(text_object, slot)
			if not offset then return nil end
			local function box(at)
				if at < 0 then return nil end
				local native = atspi.atspi_text_get_character_extents(text_object, at, ATSPI_COORD_TYPE_SCREEN, slot)
				local failed = release_error(slot)
				if native == nil then return nil end
				local rect = { x = tonumber(native.x), y = tonumber(native.y), w = tonumber(native.width), h = tonumber(native.height) }
				glib.g_free(native)
				return not failed and rect or nil
			end
			return box(offset), box(offset - 1)
		end)
	end
	function backend.children(node)
		local error_slot = ffi.new("void *[1]")
		local count = tonumber(atspi.atspi_accessible_get_child_count(node, error_slot))
		if release_error(error_slot) or not count or count < 0 then return nil end
		local children = {}
		for index = 0, count - 1 do
			local child_error = ffi.new("void *[1]")
			local child = atspi.atspi_accessible_get_child_at_index(node, index, child_error)
			if release_error(child_error) then
				for _, owned in ipairs(children) do backend.release(owned) end
				return nil
			end
			if child ~= nil then children[#children + 1] = child end
		end
		return children
	end

	_native_backend = backend
	return _native_backend
end





-- ===================================
-- ===================================
-- ======= 2/ Focus Traversal ========
-- ===================================
-- ===================================

-- The `tag` attribute Chrome gives to the root of a page.
local PAGE_TAG = "#document"

--- Finds the one focused field of the active window.
--- @param backend table The accessibility reads.
--- @param retain_focus boolean Whether the field and its window are kept.
--- @param named any The object of the last focus event, which answers without a walk when
---   it can (atspi/named_field.lua); nil when there is none.
local function traverse(backend, retain_focus, named)
	if not backend then return nil, false end
	local root = backend.root()
	if root == nil then return nil, false end

	local visited = 0
	local failed = false
	-- A web page that is focused as a whole is told from a field: since Chrome draws a
	-- part of its toolbar as a page, that page says it is focused whatever has the focus.
	local leaves = { field = { count = 0 }, page = { count = 0 } }
	local handles = retain_focus and { backend = backend } or nil

	local function visit(node, depth)
		if failed or depth > MAX_DEPTH then failed = true; return false end
		visited = visited + 1
		if visited > MAX_NODES then failed = true; return false end

		local focused = backend.focused(node)
		if focused == nil then failed = true; return false end
		local role = focused and backend.role(node) or nil
		if focused and type(role) ~= "number" then failed = true; return false end

		local children = backend.children(node)
		if type(children) ~= "table" then failed = true; return false end
		local focused_descendant = false
		for _, child in ipairs(children) do
			if visit(child, depth + 1) then focused_descendant = true end
			if backend.release then backend.release(child) end
		end
		-- WebKit marks its root pane, document and actual HTML input FOCUSED.
		-- Only a unique leaf identifies one destination; siblings still count
		-- separately. A password ancestor never authorizes an ordinary child.
		if focused and focused_descendant and role == 40 then failed = true end
		if focused and not focused_descendant then
			-- A failed read stays nil: it never passes for a field known to have no name.
			local identity = { name = "", attributes = {} }
			if type(backend.identity) == "function" then identity = backend.identity(node) end
			if type(identity) ~= "table" then failed = true; return false end
			local whole_page = identity.attributes and identity.attributes.tag == PAGE_TAG
			local leaf = whole_page and leaves.page or leaves.field
			leaf.count = leaf.count + 1
			leaf.role, leaf.identity = role, identity
			if handles and type(backend.retain) == "function" then
				if leaf.handle then backend.release(leaf.handle) end
				leaf.handle = backend.retain(node)
			end
		end
		return focused or focused_descendant
	end

	-- Only the ACTIVE top-level window, when the window manager says which one
	-- it is. Every application keeps FOCUSED on the widget it last focused, so a
	-- desktop-wide search found one focused field per open GTK application —
	-- measured with openbox and two windows: two FOCUSED text nodes, one ACTIVE
	-- frame — declared the answer ambiguous, and blocked every expansion as
	-- soon as a second application was open. It also walked every application's
	-- tree against a one-second deadline. Without a window manager nothing is
	-- ACTIVE and the whole desktop is searched, as before.
	local scoped, owned = {}, {}
	-- No ACTIVE frame among the listed applications: the focused window belongs
	-- to no application on the accessibility bus (a toolkit that registers only
	-- on demand, a terminal without accessibility). A positive answer, unlike a
	-- failed or ambiguous walk, so the resident watcher reports it as such.
	local no_active_frame = false
	if type(backend.active) == "function" then
		local apps = backend.children(root)
		no_active_frame = type(apps) == "table"
		if type(apps) == "table" then
			for _, app in ipairs(apps) do
				owned[#owned + 1] = app
				local windows = backend.children(app)
				if type(windows) == "table" then
					for _, window in ipairs(windows) do
						if backend.active(window) == true then
							scoped[#scoped + 1] = window
						else
							owned[#owned + 1] = window
						end
					end
				end
			end
		end
	end

	if handles and #scoped == 1 and type(backend.retain) == "function" then
		handles.window = backend.retain(scoped[1])
	end
	local function discard_handles()
		if not handles then return end
		for _, leaf in pairs(leaves) do
			if leaf.handle then backend.release(leaf.handle) end
		end
		if handles.window then backend.release(handles.window) end
	end
	local ok, traversal_error
	if #scoped > 0 then
		ok, traversal_error = pcall(function()
			local role, identity
			if named and #scoped == 1 then
				role, identity = NamedField.read(backend, named, scoped[1], { depth = MAX_DEPTH, nodes = MAX_NODES })
			end
			if role then
				leaves.field = { count = 1, role = role, identity = identity, handle = handles and backend.retain(named) }
				return
			end
			for _, window in ipairs(scoped) do visit(window, 2) end
			-- Chrome shows its window empty until something asks what only a reader of the
			-- screen asks. The attributes are such a question: the tree is there at the next walk.
			if visited == #scoped and not failed and type(backend.identity) == "function" then
				for _, window in ipairs(scoped) do backend.identity(window) end
			end
		end)
		for _, window in ipairs(scoped) do owned[#owned + 1] = window end
	else
		ok, traversal_error = pcall(visit, root, 0)
	end
	if backend.release then
		for _, node in ipairs(owned) do backend.release(node) end
		backend.release(root)
	end
	no_active_frame = no_active_frame and #scoped == 0
	if not ok then
		discard_handles()
		Logger.debug(LOG, "AT-SPI traversal failed — %s", tostring(traversal_error))
		return nil, false, nil, nil, no_active_frame
	end
	local chosen = leaves.field.count > 0 and leaves.field or leaves.page
	if failed or chosen.count ~= 1 then discard_handles(); return nil, false, nil, nil, no_active_frame end
	if handles then
		handles.focus, chosen.handle = chosen.handle, nil
		if leaves.page.handle then backend.release(leaves.page.handle) end
	end
	chosen.identity.active_scope = #scoped > 0
	return chosen.role, true, chosen.identity, handles, no_active_frame
end

--- Runs the native traversal in the current process.
--- Exported for the bounded helper process only; daemon callers use get_role().
--- @return number|nil role
--- @return boolean conclusive
function M._get_native_role()
	return traverse(load_native_backend())
end

--- Runs the native traversal and returns the focused accessible snapshot.
--- Exported only for the bounded helper process.
--- @return table|nil snapshot
--- @return boolean conclusive
function M._get_native_snapshot()
	local role, conclusive, identity = traverse(load_native_backend())
	if not conclusive then return nil, false end
	return {
		role = role,
		name = type(identity) == "table" and identity.name or "",
		attributes = type(identity) == "table" and identity.attributes or {},
		active_scope = type(identity) == "table" and identity.active_scope == true,
		native_bus_name = type(identity) == "table" and identity.native_bus_name or nil,
		native_object_path = type(identity) == "table" and identity.native_object_path or nil,
	}, true
end

--- Captures process metadata from the exact active frame owning the focused field.
--- Executed only in the bounded helper, never on the daemon's input path.
--- @return table|nil snapshot Native field/frame ownership and process metadata.
--- @return boolean conclusive
function M._get_native_context_snapshot()
	local backend = _backend_for_test or load_native_backend()
	local role, conclusive, identity, handles = traverse(backend, true)
	if not conclusive or not handles or not handles.window or not identity.active_scope then
		M._release_native_watch_focus(handles)
		return nil, false
	end
	local called, snapshot = pcall(function()
		local frame = backend.identity(handles.window)
		local pid = backend.process_id(handles.window)
		if not frame or type(pid) ~= "number" or pid <= 0 or pid % 1 ~= 0 then return nil end
		local file = io.open("/proc/" .. string.format("%d", pid) .. "/comm", "r")
		if not file then return nil end
		local read_ok, app = pcall(file.read, file, "*a")
		local close_ok, closed = pcall(file.close, file)
		if not read_ok or not close_ok or closed ~= true or type(app) ~= "string" then return nil end
		-- procfs appends one LF; any earlier LF belongs to the kernel task name.
		app = app:gsub("\n$", "")
		if app == "" then return nil end
		return { role = role, attributes = {}, active_scope = true,
			native_bus_name = identity.native_bus_name, native_object_path = identity.native_object_path,
			process_id = pid, app_id = app, window_title = frame.name,
			window_bus_name = frame.native_bus_name, window_object_path = frame.native_object_path }
	end)
	M._release_native_watch_focus(handles)
	return called and snapshot or nil, called and snapshot ~= nil
end

--- Captures one selected range only in the bounded explicit-action helper.
--- Native text is never read by the resident privacy worker.
--- @param expected table Original exact native field receipt.
--- @param span table|nil Immutable inserted span with a collapsed expected caret.
--- @param context_chars number|nil How much text to read around the caret when nothing is selected.
--- @return table|nil snapshot Exact field, offsets and selected text.
--- @return boolean conclusive
--- @return string|nil reason
--- @return table|nil around The text at the caret (caret_word.lua), when asked for.
function M._get_native_selection_snapshot(expected, span, context_chars)
	if type(expected) ~= "table" then return nil, false end
	if span and (type(span) ~= "table" or type(span.first) ~= "number" or span.first < 0 or span.first % 1 ~= 0
		or type(span.last) ~= "number" or span.last <= span.first or span.last % 1 ~= 0
		or span.last - span.first > ProcessLimits.defaults().max_output_bytes) then return nil, false end
	local backend = _backend_for_test or load_native_backend()
	local role, conclusive, identity, handles = traverse(backend, true)
	if not conclusive or not handles or not handles.focus or not handles.window or not identity.active_scope or role == 40
		or identity.native_bus_name ~= expected.bus or identity.native_object_path ~= expected.path or role ~= expected.role then
		M._release_native_watch_focus(handles)
		return nil, false
	end
	local called, selection, reason, around = pcall(function()
		local selected, why = backend.selection(handles.focus, span)
		local context = why == "no_selection" and context_chars and backend.caret_context(handles.focus, context_chars) or nil
		backend.clear(handles.focus)
		backend.clear(handles.window)
		if backend.focused(handles.focus) ~= true or backend.active(handles.window) ~= true or backend.role(handles.focus) ~= role then return nil end
		if not selected then return nil, why, context end
		return { role = role, bus = identity.native_bus_name, path = identity.native_object_path,
			first = selected.first, last = selected.last, text = selected.text }
	end)
	M._release_native_watch_focus(handles)
	return called and selection or nil, called, called and reason or "selection_unavailable", called and around or nil
end

--- Retains exact native control/frame references for one resident worker.
--- Each full scan discards libatspi's old tree cache first; daemon code never
--- receives native pointers or invokes this in the keyboard process.
--- @param named any|nil The object of the last focus event, kept by the caller.
--- @return table|nil snapshot
--- @return boolean conclusive
--- @return table|nil handles Worker-owned GObject references.
--- @return boolean absent True when no listed application owns the active
--- frame: the focused window is not on the accessibility bus at all.
function M._get_native_watch_snapshot(named)
	local backend = _backend_for_test or load_native_backend()
	if not backend then return nil, false, nil, false end
	local root = backend.root()
	if root == nil then return nil, false, nil, false end
	backend.clear_tree(root)
	backend.release(root)
	local role, conclusive, identity, handles, absent = traverse(backend, true, named)
	-- Absent only without a conclusive answer: with no window manager nothing
	-- is ACTIVE either, and a single focused field found desktop-wide stays
	-- the answer it always was.
	if not conclusive then return nil, false, nil, absent == true end
	local snapshot = { role = role, active_scope = identity.active_scope == true,
		native_bus_name = identity.native_bus_name, native_object_path = identity.native_object_path }
	if handles then handles.snapshot = snapshot end
	return snapshot, true, handles
end

--- Rechecks exact retained native state through fresh AT-SPI GetState calls.
--- Old focus or inactive frames withhold instead of walking an application's
--- complete tree on the input admission deadline.
--- @param handles table Worker-owned native references.
--- @return table|nil snapshot
--- @return boolean conclusive
function M._check_native_watch_focus(handles)
	if not handles or not handles.focus or not handles.window then return nil, false end
	local backend = handles.backend
	local answer = backend.field_state and backend.field_state(handles.focus, handles.window)
	if not answer then
		backend.clear(handles.focus)
		backend.clear(handles.window)
		answer = { focused = backend.focused(handles.focus), active = backend.active(handles.window) }
	end
	if answer.focused ~= true or answer.active ~= true then return nil, false end
	local role = answer.role or backend.role(handles.focus)
	if type(role) ~= "number" then return nil, false end
	return { role = role, active_scope = true, native_bus_name = handles.snapshot.native_bus_name,
		native_object_path = handles.snapshot.native_object_path }, true
end

--- Asks the retained focused field one count, nil when it has no readable text interface.
local function ask_count(handles, question)
	local ask = type(handles and handles.focus and handles.backend) == "table" and handles.backend[question]
	local count = type(ask) == "function" and ask(handles.focus)
	return type(count) == "number" and count >= 0 and count % 1 == 0 and count or nil
end

--- Counts the characters the retained focused field holds selected, through
--- the selection's offsets only: the resident worker never reads text. Asked
--- only when a replacement fires in a browser, whose address bar selects its
--- inline completion after the caret (inline_completion_erase.cases.json).
--- @param handles table|nil Worker-owned native references.
--- @return integer|nil length
function M._native_watch_selection_length(handles) return ask_count(handles, "selection_length") end

--- How many characters precede the caret of the retained focused field.
--- @param handles table|nil Worker-owned native references.
--- @return integer|nil offset
function M._native_watch_caret_offset(handles) return ask_count(handles, "caret_offset") end

--- Releases every GObject owned by the resident worker's exact focus receipt.
--- @param handles table|nil Worker-owned native references.
function M._release_native_watch_focus(handles)
	if not handles then return end
	for _, key in ipairs({ "focus", "window" }) do
		if handles[key] then handles.backend.release(handles[key]); handles[key] = nil end
	end
end

--- Returns the focused accessible role and whether the query was conclusive.
--- Production isolates libatspi in a hard-deadline helper: a wedged application
--- accessibility peer must not freeze the daemon's event loop. Tests with a tree
--- backend exercise the traversal directly.
--- @return number|nil role
--- @return boolean conclusive
function M.get_role()
	local snapshot, conclusive = M.get_snapshot()
	return snapshot and snapshot.role or nil, conclusive
end

--- Returns role plus stable accessible identity fields for the focused object.
--- The native call is isolated behind the same hard deadline as get_role().
--- @return table|nil snapshot { role, name, attributes }
--- @return boolean conclusive
local function read_snapshot(include_context)
	if _backend_for_test then
		local role, conclusive, identity = traverse(_backend_for_test)
		if not conclusive then return nil, false end
		return {
			role = role,
			name = type(identity) == "table" and identity.name or "",
			attributes = type(identity) == "table" and identity.attributes or {},
		active_scope = type(identity) == "table" and identity.active_scope == true,
		native_bus_name = type(identity) == "table" and identity.native_bus_name or nil,
		native_object_path = type(identity) == "table" and identity.native_object_path or nil,
		}, true
	end

	local executable = Interpreter.from_arguments(arg) or "luajit"
	local timeout_ms = Timings.ms("privacy", "atspi_probe_timeout_ms")
	local timeout_seconds = math.max(1, math.ceil(timeout_ms / 1000))
	local query = include_context and "_get_native_context_snapshot" or "_get_native_snapshot"
	local child_code = "local d=os.getenv('ERGOPTI_LITERAL_DRIVER_ROOT'); "
		.. "if d and d~='' then assert(loadfile(d..'/core/lifecycle/engine/literal_module_loader.lua'))().install(d,assert(os.getenv('ERGOPTI_LITERAL_SHARED_ROOT')),os.getenv('ERGOPTI_RUNTIME_PREFIX'),os.getenv('ERGOPTI_LITERAL_DIRECT')=='1' and 'child-direct' or (os.getenv('ERGOPTI_LITERAL_DAEMON')=='1' and 'daemon' or nil)) end; "
		-- The child is a process of its own: it owns its trusted command resolver.
		.. "local c=require('core.process.engine.system_commands'); c.init(c.production_deps()); "
		.. "local m=require('platform.focus.atspi_focus'); local j=require('core.text.engine.json'); "
		.. "local s,ok=m." .. query .. "(); if ok then io.write('FOCUS:'..j.encode(s)) else os.exit(2) end"
	local command = string.format("%s LUA_PATH=%s %s -s KILL %ds %s -e %s 2>/dev/null",
		SystemCommands.path("env"), ShellRunner.quote(package.path), SystemCommands.path("timeout"), timeout_seconds,
		ShellRunner.quote(executable), ShellRunner.quote(child_code))
	local runner = _command_runner_for_test or ShellRunner.exec_checked
	local ok, output = runner(command)
	if ok ~= true or type(output) ~= "string" then return nil, false end
	local encoded = output:match("FOCUS:(.-)%s*$")
	if not encoded then return nil, false end
	local ok_json, Json = pcall(require, "core.text.engine.json")
	if not ok_json then return nil, false end
	local ok_decode, snapshot = pcall(Json.decode, encoded)
	if not ok_decode or type(snapshot) ~= "table" or type(snapshot.role) ~= "number"
		or type(snapshot.attributes) ~= "table" then
		return nil, false
	end
	return snapshot, true
end


--- Copies admitted scalar identity fields without sharing caller-owned tables.
--- @param snapshot table Bounded helper result.
--- @return table copy Detached receipt.
local function copy_snapshot(snapshot)
	local attributes = {}
	for key, value in pairs(snapshot.attributes or {}) do
		if type(key) == "string" and type(value) == "string" then attributes[key] = value end
	end
	return { role = snapshot.role, name = snapshot.name, attributes = attributes,
		active_scope = snapshot.active_scope == true,
		native_bus_name = type(snapshot.native_bus_name) == "string" and snapshot.native_bus_name or nil,
		native_object_path = type(snapshot.native_object_path) == "string" and snapshot.native_object_path or nil }
end

--- Rechecks focus in the isolated helper, invalidating old receipts on failure.
--- @return table|nil snapshot
--- @return boolean conclusive
function M.get_snapshot()
	_last_snapshot = nil
	local snapshot, conclusive = read_snapshot()
	if conclusive ~= true then return nil, false end
	_last_snapshot = copy_snapshot(snapshot)
	return copy_snapshot(_last_snapshot), true
end

--- Returns fresh active-frame context without replacing the resident privacy cache.
--- @return table|nil snapshot Exact field/frame/process metadata from one helper.
--- @return boolean conclusive
function M.get_context_snapshot()
	local snapshot, conclusive = read_snapshot(true)
	if conclusive ~= true or type(snapshot) ~= "table" or snapshot.active_scope ~= true
		or type(snapshot.native_bus_name) ~= "string" or not snapshot.native_bus_name:match("^:%d+%.%d+$")
		or type(snapshot.native_object_path) ~= "string" or snapshot.native_object_path:sub(1, 1) ~= "/"
		or type(snapshot.window_bus_name) ~= "string" or not snapshot.window_bus_name:match("^:%d+%.%d+$")
		or type(snapshot.window_object_path) ~= "string" or snapshot.window_object_path:sub(1, 1) ~= "/"
		or type(snapshot.process_id) ~= "number" or snapshot.process_id <= 0 or snapshot.process_id % 1 ~= 0
		or type(snapshot.app_id) ~= "string" or snapshot.app_id == ""
		or type(snapshot.window_title) ~= "string" then return nil, false end
	return snapshot, true
end

--- Starts one direct context helper with private bounded output and one deadline.
--- The completion callback receives no raw helper output or native diagnostic.
--- @param field table Exact native bus/path/role receipt.
--- @param options table { owner, authorized } Generation ownership.
--- @param callback function Receives context or nil after physical settlement.
--- @return table|nil operation Owned native process operation.
function M.start_context_capture(field, options, callback)
	if type(field) ~= "table" or type(field.bus) ~= "string" or not field.bus:match("^:%d+%.%d+$")
		or type(field.path) ~= "string" or field.path:sub(1, 1) ~= "/" or field.path:find("\0", 1, true)
		or type(field.role) ~= "number" or field.role <= 0 or field.role % 1 ~= 0
		or type(options) ~= "table" or type(options.owner) ~= "string" or type(options.authorized) ~= "function"
		or type(callback) ~= "function" then return nil end
	local loaded, native = pcall(require, "luv")
	if not loaded or type(native.exepath) ~= "function" then return nil end
	local executable = native.exepath()
	if type(executable) ~= "string" or executable == "" then return nil end
	local expected = { bus = field.bus, path = field.path, role = field.role }
	local chunks, invalid_output = {}, false
	local operation = OwnedProcess.start(executable, { Paths.driver_root() .. "/platform/focus/atspi_context_worker.lua",
		expected.bus, expected.path, tostring(expected.role), Paths.shared_root(), tostring(native.os_getpid()) }, {
		owner = options.owner, authorized = options.authorized,
		timeout_ms = Timings.ms("privacy", "atspi_probe_timeout_ms"),
		max_output_bytes = ProcessLimits.defaults().max_output_bytes,
		capture_tail = false, capture_output = false,
		on_output = function(chunk, kind)
			if kind ~= "stdout" then invalid_output = true; return end
			chunks[#chunks + 1] = chunk
		end,
	}, function(result)
		local body = table.concat(chunks)
		chunks = {}
		local encoded = not invalid_output and result.ok == true and body:match("^CONTEXT:(.*)$") or nil
		local decoded, frame = pcall(function() return encoded and require("core.text.engine.json").decode(encoded) end)
		body = nil
		local receipt = decoded and type(frame) == "table" and frame.field or nil
		local context = decoded and type(frame) == "table" and frame.context or nil
		if type(receipt) ~= "table" or receipt.bus ~= expected.bus or receipt.path ~= expected.path or receipt.role ~= expected.role
			or type(context) ~= "table" or type(context.app_id) ~= "string" or context.app_id == ""
			or type(context.title) ~= "string" or type(context.native_identity) ~= "string" or context.native_identity == "" then
			callback(nil); return
		end
		callback({ app_id = context.app_id, title = context.title, native_identity = context.native_identity })
	end)
	operation:on_settled(function() chunks = {} end)
	return operation
end

--- Starts an explicit selection observation with the existing cold RPC deadline.
--- @param field table Original native field identity.
--- @param options table Exact owned lifetime and admission callback.
--- @param callback function Receives a snapshot only after native settlement, or
---   nil and, when the field itself answered, "no_selection" or "too_long", then
---   the text at the caret when options.context_chars asked for it.
--- @return table|nil operation
function M.start_selection_capture(field, options, callback)
	if type(field) ~= "table" or type(field.bus) ~= "string" or not field.bus:match("^:%d+%.%d+$")
		or type(field.path) ~= "string" or field.path:sub(1, 1) ~= "/" or field.path:find("\0", 1, true)
		or type(field.role) ~= "number" or field.role <= 0 or field.role % 1 ~= 0
		or type(options) ~= "table" or type(options.owner) ~= "string" or type(options.authorized) ~= "function"
		or type(callback) ~= "function" then return nil end
	local timeout = options.timeout_ms or Timings.ms("privacy", "atspi_probe_timeout_ms")
	if type(timeout) ~= "number" or timeout < 1 or timeout > Timings.ms("privacy", "atspi_probe_timeout_ms") then return nil end
	-- The owner uses a fractional monotonic clock; the native timer requires an
	-- integer. Rounding down never grants time beyond the original deadline.
	timeout = math.floor(timeout)
	local span = options.span
	if span and not SelectionAnswer.is_span(span, ProcessLimits.defaults().max_output_bytes) then return nil end
	local loaded, native = pcall(require, "luv")
	if not loaded or type(native.exepath) ~= "function" then return nil end
	local executable = native.exepath()
	if type(executable) ~= "string" or executable == "" then return nil end
	local expected = { bus = field.bus, path = field.path, role = field.role }
	local chunks, invalid = {}, false
	local argv = { Paths.driver_root() .. "/platform/focus/atspi_context_worker.lua",
		expected.bus, expected.path, tostring(expected.role), Paths.shared_root(), tostring(native.os_getpid()), span and "span" or "selection" }
	if span then argv[#argv + 1], argv[#argv + 2] = string.format("%.0f", span.first), string.format("%.0f", span.last)
	elseif options.context_chars then argv[#argv + 1] = string.format("%.0f", options.context_chars) end
	local operation = OwnedProcess.start(executable, argv, {
		owner = options.owner, authorized = options.authorized,
		timeout_ms = timeout,
		max_output_bytes = ProcessLimits.defaults().max_output_bytes,
		capture_tail = false, capture_output = false,
		on_output = function(chunk, kind)
			if kind ~= "stdout" then invalid = true; return end
			chunks[#chunks + 1] = chunk
		end,
	}, function(result)
		local body = table.concat(chunks)
		chunks = {}
		callback(SelectionAnswer.admit(not invalid and result.ok == true and body or "", expected, span))
	end)
	operation:on_settled(function() chunks = {} end)
	return operation
end

--- Reads only the receipt already obtained by the daemon's privacy probe.
--- @return table|nil snapshot Detached cached native focus identity.
function M.cached_snapshot()
	return _last_snapshot and copy_snapshot(_last_snapshot) or nil
end

--- Shares the resident privacy owner's admitted receipt with existing consumers.
--- Only scalar native identity is retained; text and accessible names are absent.
--- @param snapshot table|nil Exact active native worker receipt, or unknown.
function M._publish_resident_snapshot(snapshot)
	_last_snapshot = snapshot and copy_snapshot({ role = snapshot.role, active_scope = true,
		native_bus_name = snapshot.bus, native_object_path = snapshot.path, attributes = {} }) or nil
end

--- Installs an ownership-compatible tree backend for tests.
--- @param backend table|nil
function M._set_backend_for_test(backend)
	_backend_for_test = type(backend) == "table" and backend or nil
end

--- Installs a bounded-command runner for tests.
--- @param runner function|nil Receives the composed command.
function M._set_command_runner_for_test(runner)
	_command_runner_for_test = type(runner) == "function" and runner or nil
end

return M
