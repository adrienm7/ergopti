--- gestures/engine/desktop_state_actions.lua

--- ==============================================================================
--- MODULE: Desktop State Actions (Linux)
--- DESCRIPTION:
--- Reads the selection aloud, switches « do not disturb » and shows or hides the
--- hidden files. gestures/engine/system_actions.lua registers these handlers with
--- its own and hands each its `deps`.
---
--- FEATURES & RATIONALE:
--- 1. The voice is Speech Dispatcher's, the service the desktops' own screen
---    readers speak through: the text never leaves the computer.
--- 2. Each desktop keeps « do not disturb » in a setting of its own, so the
---    running desktop is named first. A setting of another desktop can exist
---    here and change nothing.
--- 3. Ctrl+H reaches a known file manager only: in a terminal it erases a
---    character, in a browser it opens the history.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local SystemCommands = require("core.process.engine.system_commands")
local quote = require("core.text.engine.utils_core").shell_quote

local LOG = "gestures.engine.desktop_state_actions"

-- Held as long as a text is being read (install/launch.sh creates the folder).
local SPEECH_LOCK = '"${XDG_RUNTIME_DIR:-$HOME/.cache}/'
	.. require("core.fs._generated.app_dirs").linux.folder_name .. '/speech.lock"'

--- Shell text that reads `text`, or stops the reading in progress: the first
--- reading holds the lock until its last word, so the second finds it taken.
--- The programs are named before the text joins: « @{…} » in it is text.
--- @param text string
--- @return string
function M.speech_command(text)
	-- The shell alone keeps the lock: a speech service the reading starts would
	-- outlive it. BusyBox's flock has no option to tell a taken lock by its status.
	return SystemCommands.fill("{ if @{flock} -n 9; then @{spd-say} --wait -- ") .. quote(text)
		.. SystemCommands.fill(" 9>&-; else @{spd-say} --cancel; fi; } 9>" .. SPEECH_LOCK)
end

--- Shell text that switches one boolean of GSettings.
--- @param schema string
--- @param key string
--- @return string
local function toggle_gsetting(schema, key)
	local target = schema .. " " .. key
	return 'case "$(@{gsettings} get ' .. target .. ' 2>/dev/null)" in true) @{gsettings} set ' .. target
		.. " false;; false) @{gsettings} set " .. target .. " true;; *) false;; esac"
end

--- Plasma's « do not disturb » is a date in its settings: on until then. Its own
--- « until I turn it off » writes a date a year ahead; `--notify` tells the shell.
--- @param version string "5" or "6", the KDE Frameworks the tools belong to.
--- @return string
local function toggle_plasma(version)
	local target = " --file plasmanotifyrc --group DoNotDisturb --key Until"
	local write = "@{kwriteconfig" .. version .. "} --notify" .. target
	return "until=$(@{kreadconfig" .. version .. "}" .. target .. ") && at=$(IFS=,; set -- $until;"
		.. " printf '%04d%02d%02d%02d%02d' \"${1:-0}\" \"${2:-0}\" \"${3:-0}\" \"${4:-0}\" \"${5:-0}\")"
		.. ' && if [ "$at" -gt "$(@{date} +%Y%m%d%H%M)" ]; then ' .. write .. " --delete;"
		.. " else " .. write .. " \"$(@{date} -d '+1 year' +%Y,%-m,%-d,%-H,%-M,%-S)\"; fi"
end

--- The desktops of XDG_CURRENT_DESKTOP that keep the setting themselves.
local DO_NOT_DISTURB = {
	{ desktops = { "GNOME", "Unity", "Budgie" }, program = "gsettings",
		command = toggle_gsetting("org.gnome.desktop.notifications", "show-banners") },
	{ desktops = { "X-Cinnamon", "Cinnamon" }, program = "gsettings",
		command = toggle_gsetting("org.cinnamon.desktop.notifications", "display-notifications") },
	{ desktops = { "MATE" }, program = "gsettings",
		command = toggle_gsetting("org.mate.NotificationDaemon", "do-not-disturb") },
	{ desktops = { "KDE" }, program = "kwriteconfig6", command = toggle_plasma("6") },
	{ desktops = { "KDE" }, program = "kwriteconfig5", command = toggle_plasma("5") },
	-- Created on the first use: the property does not exist until it is switched.
	{ desktops = { "XFCE" }, program = "xfconf-query",
		command = "@{xfconf-query} -c xfce4-notifyd -p /do-not-disturb --toggle 2>/dev/null"
			.. " || @{xfconf-query} -c xfce4-notifyd -p /do-not-disturb --create --type bool --set true" },
}

--- The notification daemons a session without such a desktop runs. mako is left
--- out: its mode does nothing unless the user configured it.
local DO_NOT_DISTURB_CLIENTS = {
	{ program = "dunstctl", command = "@{dunstctl} set-paused toggle" },
	{ program = "swaync-client", command = "@{swaync-client} --toggle-dnd --skip-wait" },
}

--- The command that switches « do not disturb » in a session.
--- @param session string|nil XDG_CURRENT_DESKTOP, names separated by colons.
--- @param has_command function fn(program) -> boolean
--- @return string|nil command Nil when nothing here offers the switch.
function M.do_not_disturb_command(session, has_command)
	local running = {}
	for name in (session or ""):gmatch("[^:]+") do running[name] = true end
	for _, choice in ipairs(DO_NOT_DISTURB) do
		for _, desktop in ipairs(choice.desktops) do
			if running[desktop] and has_command(choice.program) then return choice.command end
		end
	end
	local commands = {}
	for _, client in ipairs(DO_NOT_DISTURB_CLIENTS) do
		if has_command(client.program) then commands[#commands + 1] = client.command .. " 2>/dev/null" end
	end
	-- Several can be installed; only the running one answers.
	return commands[1] and table.concat(commands, " || ") or nil
end

--- Every handler, by action id: fn(deps) with deps.run_background, .notify,
--- .emit_combo, .clipboard, .capture_file_manager, .has_command
--- and .timings.
M.HANDLERS = {
	speak_selection = function(deps)
		local ok, text = deps.clipboard.read_primary()
		if ok ~= true or type(text) ~= "string" or not text:find("%S") then
			Logger.info(LOG, "speak_selection: nothing is selected.")
			deps.notify("system_actions.speak_no_selection")
			return
		end
		local longest = deps.timings.count("gestures", "speech_max_bytes")
		if #text > longest then
			Logger.warn(LOG, "speak_selection: the selection holds %d bytes; the first %d are read.",
				#text, longest)
			-- Cut before a whole character: a continuation byte is 10xxxxxx.
			local last = longest
			while last > 0 and text:byte(last + 1) >= 0x80 and text:byte(last + 1) < 0xC0 do last = last - 1 end
			text = text:sub(1, last)
		end
		Logger.info(LOG, "speak_selection: reading %d byte(s), or stopping the reading.", #text)
		deps.run_background("{ " .. M.speech_command(text) .. "; }")
	end,
	do_not_disturb_toggle = function(deps)
		local command = M.do_not_disturb_command(os.getenv("XDG_CURRENT_DESKTOP"), deps.has_command)
		if not command then
			Logger.warn(LOG, "do_not_disturb_toggle: this desktop offers no such setting.")
			deps.notify("system_actions.do_not_disturb_unavailable")
			return
		end
		Logger.info(LOG, "Switching do not disturb.")
		deps.run_background("{ " .. SystemCommands.fill(command) .. "; }")
	end,
	hidden_files_toggle = function(deps)
		local still_focused = deps.capture_file_manager()
		if not still_focused or not still_focused() then
			Logger.info(LOG, "hidden_files_toggle: no file manager is focused.")
			deps.notify("system_actions.no_folder")
			return
		end
		if deps.emit_combo("ctrl+h") ~= true then
			Logger.error(LOG, "hidden_files_toggle: Ctrl+H could not be pressed.")
		end
	end,
}

return M
