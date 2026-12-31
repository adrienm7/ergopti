--- tests/hardware/menu/run_tray_icon.lua

--- ==============================================================================
--- MODULE: The Tray Icon Reaches a Real Panel Protocol
--- DESCRIPTION:
--- Shows the tray through the production adapter (tray/adapters/menu.lua →
--- tray/adapters/appindicator.lua → libayatana-appindicator) and keeps its GTK
--- loop pumping, so tests/hardware/menu/sni_host.py — a StatusNotifierWatcher, the
--- protocol every modern Linux panel speaks — can register the item and read
--- its icon and menu over D-Bus.
---
--- WHY A SEPARATE PROCESS FROM THE HOST:
--- The menu is served by THIS process's GTK loop. A host that inspected it from
--- inside the same loop would deadlock on its own GetLayout call, and one that
--- ran after this exited would find nothing — which is exactly the symptom
--- ("no icon") this test exists to tell apart from a working tray.
---
--- HOW TO RUN IT:
---   dbus-run-session -- sh -c 'python3 sni_host.py --ready-file R & …;
---     xvfb-run -a luajit tests/hardware/menu/run_tray_icon.lua 20'
--- Exit 0 = the icon was created and pumped, 1 = the adapter refused to create
--- it, 2 = the machine cannot host a tray at all (no library, no display).
--- ==============================================================================

-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local TrayMenu = require("tray.adapters.menu")
local Indicator = require("tray.adapters.appindicator")

local seconds = tonumber(arg and arg[1]) or 20

if not Indicator.is_available() then
	io.stderr:write("ENVIRONMENT: the tray backend cannot bind (library or display missing)\n")
	os.exit(2)
end

-- Warm the production pump with native events before its first Lua callback.
-- A cold pump conceals LuaJIT's forbidden compiled-FFI-to-Lua transition.
local ffi = require("ffi")
ffi.cdef[[
	typedef int (*ErgoptiProbeSource)(void*);
	void *g_idle_source_new(void);
	void g_source_set_callback(void*, ErgoptiProbeSource, void*, void*);
	unsigned int g_source_attach(void*, void*);
	unsigned int g_source_get_id(void*);
	void g_source_destroy(void*);
	void g_source_unref(void*);
	unsigned int g_idle_add(ErgoptiProbeSource, void*);
	typedef void (*ErgoptiTrayWeakNotify)(void*, void*);
	void g_object_weak_ref(void*, ErgoptiTrayWeakNotify, void*);
]]

local function check_native_lifecycle()
	-- PASSIVE only hides an item. A forgotten constructor reference leaves the
	-- indicator, its current menu and its D-Bus registration alive after teardown.
	-- Count native finalizers, not Lua collection or recorded unref calls.
	local native = assert(Indicator._set_binding_for_test(nil))
	local native_gtk, native_gobject, native_indicator = native.gtk, native.gobject, native.indicator
	local created, finalized = 0, 0
	local weak_notify = ffi.cast("ErgoptiTrayWeakNotify", function() finalized = finalized + 1 end)
	local function observe(pointer)
		assert(pointer ~= nil, "native tray object allocation must succeed")
		created = created + 1
		native_gobject.g_object_weak_ref(pointer, weak_notify, nil)
		return pointer
	end
	Indicator._set_binding_for_test({
		ffi = ffi, gobject = native_gobject,
		gtk = setmetatable({ gtk_menu_new = function() return observe(native_gtk.gtk_menu_new()) end }, {
			__index = function(_, key) return native_gtk[key] end,
		}),
		indicator = setmetatable({ app_indicator_new = function(...)
			return observe(native_indicator.app_indicator_new(...))
		end }, { __index = function(_, key) return native_indicator[key] end }),
	})
	for cycle = 1, 3 do
		assert(Indicator.create("ergopti-lifecycle-probe", "input-keyboard", "Lifecycle probe"))
		for revision = 1, 10 do
			assert(Indicator.set_menu({ { title = "Revision " .. revision, fn = function() end } }))
		end
		local extra = assert(Indicator.new_item("ergopti-extra-probe", "input-keyboard", {
			{ title = "Extra probe", fn = function() end },
		}))
		assert(Indicator.remove_item(extra))
		assert(Indicator.remove_item(extra), "repeated removal must not unref a finalized item")
		Indicator.destroy()
		Indicator.destroy()
		for _ = 1, 300 do
			Indicator.pump()
			if created == finalized then break end
			os.execute("sleep 0.01")
		end
		assert(created == finalized, string.format(
			"native tray teardown leaked objects after cycle %d: created=%d finalized=%d", cycle, created, finalized))
	end
	weak_notify:free()
	Indicator._set_binding_for_test(native)
	print("ok   native tray indicators and menus finalized across rebuilds and reloads")
end

if arg and arg[1] == "--lifecycle-only" then
	check_native_lifecycle()
	os.exit(0)
end

local glib = ffi.load("libglib-2.0.so.0")
local source = glib.g_idle_source_new()
-- A positive source ID keeps this entirely native callback pending.
glib.g_source_set_callback(source,
	ffi.cast("ErgoptiProbeSource", glib.g_source_get_id), source, nil)
assert(glib.g_source_attach(source, nil) > 0)
local function pump()
	Indicator.pump(32)
end
for _ = 1, 1000 do pump() end
glib.g_source_destroy(source)
glib.g_source_unref(source)
local called = 0
local callback = ffi.cast("ErgoptiProbeSource", function()
	called = called + 1
	return 0
end)
assert(glib.g_idle_add(callback, nil) > 0)
pump()
assert(called == 1, "GTK must enter Lua after the pump becomes hot")
callback:free()

assert(TrayMenu.start(), "the tray icon must come up")
-- The clickable row proves the whole click path: the panel's dbusmenu Event,
-- libdbusmenu's "activate", the shared dispatcher, and this row's function.
local click_file = os.getenv("ERGOPTI_TRAY_CLICK_FILE")
local rebuilds = 0
local function clicked()
	if click_file then
		local fh = assert(io.open(click_file, "w"))
		fh:write("clicked " .. tostring(rebuilds) .. "\n")
		fh:close()
	end
end
-- Row images reach the panel as dbusmenu icon-data: on a plain row, on a check
-- row (a language row keeps its tick), on a row of a submenu built when it is
-- opened, and not on a row whose file is missing, which is still shown.
local row_image = require("core.fs.engine.paths").shared("menu/_generated/row_icons/flags/fr.png")
local rows = {
	{ title = "Ergoptia tray probe" },
	{ title = "-" },
	{ title = "Parent probe", menu = {
		{ title = "Child probe", menu = {
			{ title = "Click probe", fn = clicked },
		} },
		{ title = "Child image probe", image = row_image, fn = function() end },
	} },
	{ title = "Image probe", image = row_image, fn = function() end },
	{ title = "Image check probe", checked = true, image = row_image, fn = function() end },
	{ title = "Missing image probe", image = "/nonexistent/ergopti-row-image.png", fn = function() end },
	{ title = "Checked probe", checked = true, menu = {
		{ title = "Checked child probe", fn = function() error("wrong nested callback") end },
	} },
	{ title = "Quit probe", fn = function() os.exit(0) end },
}
-- A toggle republishes a tree of the same shape with one check flipped: the
-- tray updates that row in place, so the host sees every row keep its id.
local toggle = { title = "Toggle probe", checked = false }
toggle.fn = function()
	toggle.checked = not toggle.checked
	TrayMenu.setMenu(rows)
end
table.insert(rows, #rows, toggle)
rows[#rows + 1] = { title = "Rebuild probe", fn = function()
	rebuilds = rebuilds + 1
	rows[#rows + 1] = { title = "Rebuilt marker" }
	TrayMenu.setMenu(rows)
end }
-- Rebuilt a few times first, as the daemon does at boot: the row's id must
-- still reach the function of the CURRENT menu.
for _ = 1, 3 do TrayMenu.setMenu(rows) end
if TrayMenu.getBackend() ~= "appindicator" then
	print("FAIL the adapter reports no live backend after start()")
	os.exit(1)
end
print("ok   tray icon created through the production adapter")

-- Pump without blocking, as the daemon's idle callback does, until the host
-- has had time to register and inspect the item.
local deadline = os.time() + seconds
while os.time() < deadline do
	TrayMenu.pump()
	os.execute("sleep 0.05")
end
TrayMenu.destroy()
check_native_lifecycle()
os.exit(0)
