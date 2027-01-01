--- tests/hardware/desktop/run_status_speech.lua

--- ==============================================================================
--- MODULE: Status Messages For The Screen Reader (real GTK, WebKit and ATK)
--- DESCRIPTION:
--- Opens a real page through webview_manager.lua, lets the page write in its
--- status line, and listens to the window's accessible object as a screen reader
--- does. The unit tests replace WebKit and ATK, so only this script proves that a
--- message leaves the page and arrives: Orca heard none of them.
---
--- HOW TO RUN IT: tests/hardware/desktop/run_status_speech.sh.
--- Exit 0 = every assertion held. 1 = a failure. 2 = no environment.
--- ==============================================================================

local WAIT_ATTEMPTS = 200
local WAIT_MS = 50
local APP = "changelog"
local ACTION = "open_changelog"
-- Enough to show a memory fault of the emission, which came at the second message.
local MESSAGES = 50

local ok_lgi, lgi = pcall(require, "lgi")
if not ok_lgi then
	io.stderr:write("ENVIRONMENT: lgi is not installed.\n")
	os.exit(2)
end
local uv = require("luv")
local Gtk = lgi.require("Gtk", "3.0")
local WebKit2 = lgi.require("WebKit2", "4.1")
require("tests.support.core.system_commands_init")
require("core.lifecycle.engine.compat.utf8").install()

local EventLoop = require("core.events.loop")
local Gestures = require("gestures.engine.manager")
local Manager = require("core.ui.ui.webview_manager")

--- Runs the daemon's idle turns until `predicate` holds or the wait runs out.
local function pump_until(predicate)
	for _ = 1, WAIT_ATTEMPTS do
		for _ = 1, 50 do EventLoop._run_idle_tick() end
		if predicate() then return true end
		uv.sleep(WAIT_MS)
	end
	return predicate()
end

--- The window of the page and its WebKit view.
local function page_window()
	for _, window in ipairs(Gtk.Window.list_toplevels()) do
		local child = window:get_child()
		if child and WebKit2.WebView:is_type_of(child) then return window, child end
	end
	return nil
end

Manager.init()
Gestures.init({ enabled = true, persist = false })
assert(Gestures.execute_action(ACTION, "proof") == true, "the page is asked for")
local window, view
assert(pump_until(function()
	window, view = page_window()
	return view ~= nil and view.is_loading == false
end), "the page loads")

local heard = {}
window:get_accessible().on_notification = function(_, text, level) heard[#heard + 1] = text .. " " .. tostring(level) end
view:run_javascript("document.body.insertAdjacentHTML('beforeend','<p id=proof role=alert></p>')", nil, nil, nil)
for index = 1, MESSAGES do
	view:run_javascript("document.getElementById('proof').textContent = 'Réponse " .. index .. "'", nil, nil, nil)
	local expected = "Réponse " .. index .. " "
	assert(pump_until(function() return heard[#heard] ~= nil and heard[#heard]:sub(1, #expected) == expected end),
		"message " .. index .. " arrives, heard " .. tostring(heard[#heard]))
end
assert(#heard >= MESSAGES, "each message once")
print("status speech: " .. MESSAGES .. " messages of a real page reached the screen reader's side.")
assert(Manager.is_visible(APP), "it is the same window")
pcall(Manager.shutdown)
os.exit(0)
