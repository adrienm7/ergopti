--- tests/hardware/desktop/run_system_appearance.lua

--- ==============================================================================
--- MODULE: Windows in the Desktop's Appearance (real GTK, WebKit and D-Bus)
--- DESCRIPTION:
--- Opens a real page through webview_manager.lua on a dark desktop, then changes
--- the desktop to light while the page is open. The unit tests replace GTK and
--- the bus, so only this script proves that WebKit follows: every window stayed
--- light on a dark GNOME.
---
--- WHAT IT PINS:
--- 1. The page is dark from its first answer, and its window waited in the
---    page's dark canvas.
--- 2. The open page turns light with the desktop, without a reload.
---
--- HOW TO RUN IT: tests/hardware/desktop/run_system_appearance.sh.
--- Exit 0 = every assertion held. 1 = a failure. 2 = no environment.
--- ==============================================================================

local WAIT_ATTEMPTS = 100
local WAIT_SECONDS = 0.05
local PAGE = "changelog"
local ACTION = "open_changelog"

if not os.getenv("DISPLAY") then
	io.stderr:write("ENVIRONMENT: no display server.\n")
	os.exit(2)
end
local ok_lgi, lgi = pcall(require, "lgi")
if not ok_lgi then
	io.stderr:write("ENVIRONMENT: lgi is not installed.\n")
	os.exit(2)
end
local Gtk = lgi.require("Gtk", "3.0")
local WebKit2 = lgi.require("WebKit2", "4.1")
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()

local portal_pid = assert(arg[1], "the settings portal's pid")
local Appearance = require("core.ui.adapters.system_appearance")
local Canvas = require("_generated.page_canvas")
local EventLoop = require("core.events.loop")
local Gestures = require("gestures.engine.manager")
local Manager = require("core.ui.ui.webview_manager")

--- Runs the daemon's idle turns until `predicate` holds or the wait runs out.
local function pump_until(predicate)
	for _ = 1, WAIT_ATTEMPTS do
		for _ = 1, 50 do EventLoop._run_idle_tick() end
		if predicate() then return true end
		os.execute("sleep " .. WAIT_SECONDS)
	end
	return predicate()
end

--- The page's WebKit view.
local function page_view()
	for _, window in ipairs(Gtk.Window.list_toplevels()) do
		local child = window:get_child()
		if child and WebKit2.WebView:is_type_of(child) then return child end
	end
	return nil
end

--- What the page itself says of its appearance: « dark » or « light ».
local function page_appearance(view)
	local answer = nil
	view:run_javascript("matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'", nil, function(_, result)
		answer = view:run_javascript_finish(result):get_js_value():to_string()
	end)
	pump_until(function() return answer ~= nil end)
	return answer
end

Manager.init()
Gestures.init({ enabled = true, persist = false })
assert(pump_until(function() return Appearance.canvas() == Canvas.dark end), "the desktop's choice arrives at the boot")
assert(Gestures.execute_action(ACTION, "proof") == true, "the page is asked for")
local view
assert(pump_until(function()
	view = page_view()
	return view ~= nil and view.is_loading == false
end), "the page loads")
local canvas = view:get_background_color()
assert(math.floor(canvas.red * 255 + 0.5) == tonumber(Canvas.dark:sub(2, 3), 16), "the view's first colour is the canvas")
assert(page_appearance(view) == "dark", "the page is dark on a dark desktop")

os.execute("kill -USR1 " .. portal_pid)
assert(pump_until(function() return Appearance.canvas() == Canvas.light end), "the change arrives")
assert(page_appearance(view) == "light", "the open page follows the desktop")
assert(Manager.is_visible(PAGE), "it is the same window")
print("system appearance: a real page was dark on a dark desktop, then light with it.")
pcall(Manager.shutdown)
os.exit(0)
