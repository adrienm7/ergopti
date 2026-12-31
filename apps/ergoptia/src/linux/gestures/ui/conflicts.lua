--- gestures/ui/conflicts.lua

--- ==============================================================================
--- MODULE: Desktop Gesture Status
--- DESCRIPTION:
--- Reports the actual evdev reader and potential compositor overlap. Desktop
--- gestures cannot be queried portably, so an unknown policy is never called clean.
--- Dialogs release the keyboard grab and settings open only on an explicit click.
--- ==============================================================================

local M = {}
local WindowTitles = require("core.ui._generated.window_titles")
local I18n = require("core.i18n.engine.i18n")
local Storage = require("core.fs.adapters.storage")
local Shell = require("core.process.adapters.shell_runner")
local Logger = require("core.logger.engine.shim")
local ManifestMenu = require("menu.engine.manifest_menu")
local TableUtil = require("core.text.engine.table_util")
local ConfigKeys = require("settings._generated.keys")
local LOG = "gesture_conflicts"
local boot_notified = false

--- Groups assignments without guessing the desktop's native gesture policy.
--- @param gestures table Live gesture manager.
--- @return table groups Sorted potential conflicts.
function M.groups(gestures)
	local groups = {}
	if not gestures.is_enabled() then return groups end
	local seen = {}
	local slots = TableUtil.sorted_keys(gestures.DEFAULT_GESTURES)
	for _, slot in ipairs(slots) do
		local action = gestures.get_action(slot)
		local group = slot:match("^(%a+_%d+)")
		if group and type(action) == "string" and action ~= "none" and action:match("%S") and not seen[group] then
			seen[group] = true
			groups[#groups + 1] = { key = group, slot = slot }
		end
	end
	table.sort(groups, function(a, b) return a.key < b.key end)
	return groups
end

--- Selects the current desktop's touchpad panel, without subprocess probing.
--- @param desktop string Desktop environment identifier.
--- @return string|nil command
function M.settings_command(desktop)
	desktop = tostring(desktop):lower()
	if desktop:find("gnome", 1, true) or desktop:find("unity", 1, true) then return "gnome-control-center mouse" end
	if desktop:find("kde", 1, true) then return "systemsettings kcm_touchpad" end
	if desktop:find("xfce", 1, true) then return "xfce4-mouse-settings" end
	if desktop:find("cinnamon", 1, true) then return "cinnamon-settings mouse" end
	if desktop:find("mate", 1, true) then return "mate-mouse-properties" end
	return nil
end

--- Opens a supported desktop panel; never guesses an unrelated settings app.
--- @return boolean started
function M.open_settings()
	local command = M.settings_command(os.getenv("XDG_CURRENT_DESKTOP") or os.getenv("DESKTOP_SESSION"))
	if not command then
		Logger.warn(LOG, "The current desktop exposes no supported touchpad settings command.")
		return false
	end
	if not Shell.has_command(command:match("^%S+")) then
		Logger.error(LOG, "The desktop touchpad settings executable is unavailable.")
		return false
	end
	local started = Shell.run(command .. " >/dev/null 2>&1 &")
	if not started then Logger.error(LOG, "The touchpad settings process could not start.") end
	return started
end

--- Defers a warning and remembers only an explicit dismissal.
--- @param group table { key, slot }.
--- @return boolean queued
function M.show(group)
	local key = "gesture_conflict_dismissed." .. group.key
	if Storage.get(key, false) == true then return true end
	return require("core.events.loop").defer(function()
		if Storage.get(key, false) == true then return end
		local title = WindowTitles.compose(I18n.get("menu.gestures.conflict_title"))
		local message = I18n.get("gesture.slots." .. group.slot) .. "\n" .. I18n.get("gestures.system.warning")
		local settings = I18n.get("menu.gestures.open_settings")
		local dismiss = I18n.get("gestures.system.dismiss")
		local command = require("core.ui.ui.native_dialog").command() .. " --list --hide-header --no-markup --column=" .. Shell.quote(I18n.get("dialog.action_picker.label"))
			.. " --title=" .. Shell.quote(title)
			.. " --text=" .. Shell.quote(message)
			.. " -- " .. Shell.quote(settings) .. " " .. Shell.quote(dismiss)
		local accepted, selected = require("core.ui.ui.modal").run(function() return Shell.exec_checked(command) end)
		if not accepted then return end
		selected = selected:gsub("[\r\n]+$", "")
		if selected == settings then M.open_settings()
		elseif selected == dismiss then
			if Storage.set(key, true) ~= true then
				Logger.error(LOG, "Gesture conflict dismissal could not be saved.")
			end
		end
	end, 0)
end

--- Announces active overlap once after the daemon's event loop starts.
--- @param gestures table Live gesture manager.
function M.notify_boot(gestures)
	if boot_notified then return end
	boot_notified = true
	for _, group in ipairs(M.groups(gestures)) do M.show(group) end
end

--- Returns renderer data without probing the desktop or touching the keyboard.
--- @param gestures table Live gesture manager.
--- @return table rows
function M.rows(gestures)
	local reading = gestures.is_reading()
	local overlap = {}
	local open_settings = M.open_settings
	for _, group in ipairs(M.groups(gestures)) do
		local rows = ManifestMenu.template_rows("gesture_system_slot_linux_frame", {
			[ConfigKeys.COMMAND.GESTURE_SYSTEM_OPEN_UNKNOWN_SLOT] = function(...) return open_settings(...) end,
		}, {
			["gesture_system_slot_caption"] = function() return I18n.get("gesture.slots." .. group.slot) end,
		}, {})
		if type(rows) ~= "table" or #rows ~= 1 then return {} end
		overlap[#overlap + 1] = rows[1]
	end
	local supported = M.settings_command(os.getenv("XDG_CURRENT_DESKTOP") or os.getenv("DESKTOP_SESSION")) ~= nil
	local children = ManifestMenu.template_rows("gesture_system_linux_children", {}, {
		["gesture_system_reader_active"] = function() return not not reading end,
		["gesture_system_reader_inactive"] = function() return not reading end,
		["gesture_system_settings_unavailable"] = function() return not supported end,
	}, {
		["gesture_system_cached_overlap"] = function() return overlap end,
	})
	if type(children) ~= "table" then return {} end
	local rows = ManifestMenu.template_rows("gesture_system_status_linux_frame", {}, {}, {
		["gesture_system_unknown_children"] = function() return children end,
	})
	if type(rows) ~= "table" or #rows ~= 1 then return {} end
	return rows
end

return M
