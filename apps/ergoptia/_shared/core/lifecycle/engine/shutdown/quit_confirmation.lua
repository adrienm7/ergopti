--- _shared/core/lifecycle/engine/shutdown/quit_confirmation.lua

--- ==============================================================================
--- MODULE: Quit Confirmation (Shared)
--- DESCRIPTION:
--- The native owner of `script.confirm_quit` on macOS and Linux, and the question
--- the menu's Quit row asks when it is on. Windows mirrors it in
--- core/lifecycle/engine/shutdown/quit_confirmation.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Only the menu's Quit row calls run(). The script_quit shortcut and gesture,
---    a logoff, a shutdown, an update, a reload and a second launch ask nothing:
---    a question there would hold a session or an update open.
--- 2. One question at a time: a second click while it is open is ignored.
--- 3. A dialog that could not open is not a refusal: the user asked to quit, so
---    the quit goes on, with an error in the log.
--- ==============================================================================

local ConfigKeys = require("settings.engine.keys")
local Logger = require("core.logger.engine.shim")

local LOG = "lifecycle.quit_confirmation"

local M = require("settings.engine.scope.script_choice").new(
	ConfigKeys.KEY.SCRIPT_CONFIRM_QUIT, "core.lifecycle.engine.shutdown.quit_confirmation", {
	new_scope = require("settings.engine.scope.owner").new,
	find_entry = require("menu.engine.manifest_reader").find_entry_by_path,
	storage = function() return require("core.fs.adapters.storage") end,
	script_scope = function() return require("settings.engine.scope.script_scope") end,
})

-- True while the question is open.
local _asking = false

--- Quits from the menu row, after the question when the setting is on.
--- @param ports table {
---   ask = function(title, text, quit_label, cancel_label) -> true to quit, false
---     to keep running, nil when no dialog could open;
---   get = i18n accessor;
---   quit = function() the driver's own quit request.
--- }
--- @return any What quit() answered, or nil when the user kept the application
---   running or a question is already open.
function M.run(ports)
	assert(type(ports) == "table" and type(ports.ask) == "function" and type(ports.get) == "function"
		and type(ports.quit) == "function", "the quit confirmation needs its ask, get and quit ports")
	if M.get() ~= true then return ports.quit() end
	if _asking then return nil end
	_asking = true
	local title = ports.get("dialog.quit.title")
	local called, answer = pcall(ports.ask, title, ports.get("dialog.quit.question"), title, ports.get("common.cancel"))
	_asking = false
	if not called or answer == nil then
		Logger.error(LOG, "The question before quitting could not open; the quit goes on: %s.",
			called and "no dialog" or tostring(answer))
	elseif answer ~= true then
		Logger.info(LOG, "Quit cancelled by the user; the application keeps running.")
		return nil
	end
	return ports.quit()
end

return M
