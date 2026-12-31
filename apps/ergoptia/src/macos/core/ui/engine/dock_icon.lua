--- core/ui/engine/dock_icon.lua

--- ==============================================================================
--- MODULE: Dock Icon While a Window Is Open (macOS)
--- DESCRIPTION:
--- The native owner of `script.dock_icon_with_windows`, and the icon it governs.
--- The app lives in the menu bar and has no Dock icon; with the setting on, it
--- has one from the opening of a window to the closing of the last one, so
--- Cmd+Tab and the Dock reach that window like any other app's.
---
--- FEATURES & RATIONALE:
--- 1. Windows report their opening (core/ui/ui/reading_views.lua) but have no
---    common close event: each surface owns its webview's only callback. While
---    the icon shows, and only then, a slow timer looks for a window still open.
--- 2. The timer reads the setting too, so turning it off from any path (the
---    menu, the global clear) removes the icon.
--- 3. A reload closes every window but keeps the process, hence its icon:
---    start() removes a leftover one.
--- ==============================================================================

local ConfigKeys = require("settings._generated.keys")
local Logger = require("core.logger.engine.logger")
local Native = require("core.ui.adapters.dock_tile")
local TimerScheduler = require("core.events.timer_scheduler")

local LOG = "ui.dock_icon"

local M = require("settings.engine.scope.script_choice").new(
	ConfigKeys.KEY.SCRIPT_DOCK_ICON_WITH_WINDOWS, "core.ui.engine.dock_icon", {
	new_scope = require("settings.engine.scope.owner").new,
	find_entry = require("menu.engine.manifest_reader").find_entry_by_path,
	storage = function() return require("core.fs.adapters.storage") end,
	script_scope = function() return require("settings.engine.scope.script_scope") end,
})

-- Lists the webviews of the windows that reported their opening.
local _list_views = nil

-- The follow timer's handle; non-nil exactly while the icon shows.
local _timer = nil

--- The reported views whose window is still open. A deleted webview refuses
--- every call, which means closed.
--- @return table views Array.
local function open_views()
	local open = {}
	for _, view in ipairs(_list_views and _list_views() or {}) do
		local alive, is_open = pcall(Native.is_open, view)
		if alive and is_open then open[#open + 1] = view end
	end
	return open
end

--- Shows or removes the icon to match the setting and the open windows.
local function refresh()
	local wanted = M.get() == true and #open_views() > 0
	if wanted == (_timer ~= nil) then return end
	if wanted then
		local shown, err = pcall(Native.show)
		if not shown then
			Logger.error(LOG, "The Dock icon could not be shown: %s.", tostring(err))
			return
		end
		local handle, committed = TimerScheduler.every(
			require("core.timing.engine.timings").sec("ui", "dock_icon_follow_ms"), refresh)
		if committed ~= true then
			-- Nothing would remove it after the last window.
			pcall(Native.hide)
			Logger.error(LOG, "The Dock icon is not shown: its follow timer did not start.")
			return
		end
		_timer = handle
		Logger.info(LOG, "Dock icon shown: a window is open.")
		return
	end
	TimerScheduler.cancel(_timer)
	_timer = nil
	local hidden, err = pcall(Native.hide)
	if not hidden then
		Logger.error(LOG, "The Dock icon could not be removed: %s.", tostring(err))
		return
	end
	Logger.info(LOG, "Dock icon removed: no window is open, or the setting is off.")
end

--- Brings the open windows in front, on a click on the icon.
local function present_windows()
	Native.activate()
	for _, view in ipairs(open_views()) do
		local presented, err = pcall(Native.present, view)
		if not presented then Logger.warn(LOG, "A window did not come in front: %s.", tostring(err)) end
	end
end

--- Matches the icon to the windows now: called when one opens and when the
--- setting changes.
--- @param list_views function Returns the array of reported webviews.
function M.follow(list_views)
	_list_views = list_views
	refresh()
end

--- Removes the icon a reload left behind and takes over the clicks on it.
--- Called once at start.
function M.start()
	-- The icon is a convenience: a refusal is logged and never stops the boot.
	local ready, err = pcall(function()
		Native.on_click(present_windows)
		if _timer == nil and Native.visible() then
			Native.hide()
			Logger.info(LOG, "Dock icon of the previous run removed.")
		end
	end)
	if not ready then Logger.error(LOG, "The Dock icon could not be prepared: %s.", tostring(err)) end
end

return M
