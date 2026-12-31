--- platform/focus/browser_url_worker.lua

--- ==============================================================================
--- MODULE: Browser URL AT-SPI Worker (Linux)
--- DESCRIPTION:
--- A one-shot child process that reads the address of the web page shown in the
--- active window of a browser, through the accessibility bus (libatspi). It is
--- a child, never in-process: a D-Bus call into a hung application cannot block
--- the keyboard, because the parent (platform/focus/browser_url.lua) kills it at
--- one deadline.
---
--- WHAT IT READS:
--- The ACTIVE top-level window of an accessible application whose name is a
--- known browser, then the SHOWING `document web` object of that window, then
--- its `DocURL` document attribute. Firefox and the Chromium family (Chrome,
--- Chromium, Edge, Brave, Vivaldi, Opera) publish it; a Chromium browser
--- publishes its page tree only once a reader of the screen asks for it, as the focus
--- watcher does (atspi_focus.lua), which is why the answer can be "none".
---
--- ARGUMENTS: `<max_depth> <max_nodes>`, the walk limits of the timing registry
--- (the parent passes them; the child exits 2 on a missing or invalid one).
---
--- OUTPUT (one line on stdout):
---   URL:<address>        the address of the visible page
---   NONE:not_browser     the active window is not a known browser
---   NONE:no_document     a browser window is active but exposes no page address
---   NONE:no_bus          the accessibility bus is not running or refused
---   NONE:unsupported     libatspi cannot be loaded
---
--- Self-contained on purpose: no driver module is required, so the child starts
--- fast and cannot be affected by the daemon's module loader.
--- ==============================================================================

local ROLE_DOCUMENT_WEB = 95
local STATE_ACTIVE = 1
local STATE_SHOWING = 25

-- Lower-case fragments of the accessible application name of a browser.
local BROWSER_NAMES = {
	"firefox", "librewolf", "floorp", "waterfox", "zen", "chrom", "brave", "vivaldi",
	"opera", "edge", "epiphany", "falkon",
}

-- The document attributes that carry the address, in order of preference.
local ADDRESS_ATTRIBUTES = { "DocURL", "URI" }

local function finish(line)
	io.write(line, "\n")
	os.exit(0)
end

-- The walk limits come from the parent (the timing registry): a missing or
-- malformed one is a launch bug, never a default.
local MAX_DEPTH = tonumber(arg and arg[1])
local MAX_NODES = tonumber(arg and arg[2])
if not MAX_DEPTH or not MAX_NODES or MAX_DEPTH < 1 or MAX_NODES < 1 then
	io.stderr:write("browser_url_worker: usage: <max_depth> <max_nodes>\n")
	os.exit(2)
end

local ok_ffi, ffi = pcall(require, "ffi")
if not ok_ffi then finish("NONE:unsupported") end
local ok_cdef = pcall(ffi.cdef, [[
	typedef struct _AtspiAccessible AtspiAccessible;
	typedef struct _AtspiStateSet AtspiStateSet;
	int atspi_init(void);
	AtspiAccessible *atspi_get_desktop(int i);
	int atspi_accessible_get_child_count(AtspiAccessible *obj, void **error);
	AtspiAccessible *atspi_accessible_get_child_at_index(AtspiAccessible *obj, int child_index, void **error);
	AtspiStateSet *atspi_accessible_get_state_set(AtspiAccessible *obj);
	int atspi_state_set_contains(AtspiStateSet *set, int state);
	unsigned int atspi_accessible_get_role(AtspiAccessible *obj, void **error);
	char *atspi_accessible_get_name(AtspiAccessible *obj, void **error);
	void *atspi_accessible_get_document_iface(AtspiAccessible *obj);
	char *atspi_document_get_document_attribute_value(void *document, const char *attribute, void **error);
	void g_free(void *mem);
	void g_object_unref(void *object);
	void g_error_free(void *error);
]])
if not ok_cdef then finish("NONE:unsupported") end
local ok_atspi, atspi = pcall(ffi.load, "libatspi.so.0")
local ok_gobject, gobject = pcall(ffi.load, "libgobject-2.0.so.0")
local ok_glib, glib = pcall(ffi.load, "libglib-2.0.so.0")
if not (ok_atspi and ok_gobject and ok_glib) then finish("NONE:unsupported") end

--- Frees a GError slot; true when an error was set.
local function failed(slot)
	if slot[0] == nil then return false end
	glib.g_error_free(slot[0])
	slot[0] = nil
	return true
end

local function has_state(node, state)
	local set = atspi.atspi_accessible_get_state_set(node)
	if set == nil then return false end
	local present = atspi.atspi_state_set_contains(set, state) ~= 0
	gobject.g_object_unref(set)
	return present
end

local function name_of(node)
	local slot = ffi.new("void *[1]")
	local pointer = atspi.atspi_accessible_get_name(node, slot)
	if failed(slot) or pointer == nil then return "" end
	local text = ffi.string(pointer)
	glib.g_free(pointer)
	return text
end

--- The children of a node; the caller releases each.
local function children(node)
	local slot = ffi.new("void *[1]")
	-- A C int: -1 without an error lists nothing below.
	local count = atspi.atspi_accessible_get_child_count(node, slot)
	if failed(slot) then return {} end
	local list = {}
	for index = 0, count - 1 do
		local child_slot = ffi.new("void *[1]")
		local child = atspi.atspi_accessible_get_child_at_index(node, index, child_slot)
		if failed(child_slot) then
			if child ~= nil then gobject.g_object_unref(child) end
		elseif child ~= nil then
			list[#list + 1] = child
		end
	end
	return list
end

local function release(list)
	for _, node in ipairs(list) do gobject.g_object_unref(node) end
end

local function is_browser(name)
	local lowered = name:lower()
	for _, fragment in ipairs(BROWSER_NAMES) do
		if lowered:find(fragment, 1, true) then return true end
	end
	return false
end

--- The address attribute of a document node, or nil.
local function address_of(document)
	local iface = atspi.atspi_accessible_get_document_iface(document)
	if iface == nil then return nil end
	local found = nil
	for _, attribute in ipairs(ADDRESS_ATTRIBUTES) do
		local slot = ffi.new("void *[1]")
		local pointer = atspi.atspi_document_get_document_attribute_value(iface, attribute, slot)
		if not failed(slot) and pointer ~= nil then
			local text = ffi.string(pointer)
			glib.g_free(pointer)
			if text ~= "" then found = text; break end
		end
	end
	gobject.g_object_unref(iface)
	return found
end

local visited = 0

--- Depth-first search of a window for the visible web document.
local function find_address(node, depth)
	visited = visited + 1
	if visited > MAX_NODES or depth > MAX_DEPTH then return nil end
	local slot = ffi.new("void *[1]")
	local role = tonumber(atspi.atspi_accessible_get_role(node, slot))
	if failed(slot) then return nil end
	if role == ROLE_DOCUMENT_WEB then
		-- A hidden tab's document is not SHOWING: only the visible page counts.
		if has_state(node, STATE_SHOWING) then return address_of(node) end
		return nil
	end
	local list = children(node)
	local found = nil
	for _, child in ipairs(list) do
		found = find_address(child, depth + 1)
		if found then break end
	end
	release(list)
	return found
end

if atspi.atspi_init() > 1 then finish("NONE:no_bus") end
local desktop = atspi.atspi_get_desktop(0)
if desktop == nil then finish("NONE:no_bus") end

local outcome = "NONE:not_browser"
local applications = children(desktop)
for _, application in ipairs(applications) do
	if is_browser(name_of(application)) then
		local windows = children(application)
		for _, window in ipairs(windows) do
			if has_state(window, STATE_ACTIVE) then
				local address = find_address(window, 1)
				outcome = address and ("URL:" .. address:gsub("[%c]", "")) or "NONE:no_document"
				break
			end
		end
		release(windows)
		if outcome ~= "NONE:not_browser" then break end
	end
end
release(applications)
gobject.g_object_unref(desktop)
finish(outcome)
