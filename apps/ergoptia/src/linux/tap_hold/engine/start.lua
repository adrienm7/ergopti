--- tap_hold/engine/start.lua

--- ==============================================================================
--- MODULE: Tap-Hold Start (Linux)
--- DESCRIPTION:
--- Starts the tap-hold engine for the daemon, or lets the daemon go on without it:
--- as on macOS, an engine that cannot start costs the remapping, never the menu,
--- the hotstrings or the settings.
---
--- FEATURES & RATIONALE:
--- 1. Nothing half installed: what a refused start left in the keyboard hook is
---    taken out before the keyboard is read. A hook that keeps it is « stuck », and
---    the caller then refuses to capture the keyboard.
--- 2. The user is told: the menu grays what needs the engine
---    (tap_hold/ui/remap_capability.lua), and one notice says so at the start.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local I18n = require("core.i18n.engine.i18n")

local LOG = "tap_hold.engine.start"

--- Tells the user that the keyboard is not remapped.
local function tell(notify)
	local called, shown = pcall(notify, I18n.get("startup.remap_unavailable"),
		{ title = I18n.get("startup.remap_unavailable_title"), level = "error" })
	if not called or shown == false then
		Logger.error(LOG, "The missing-remapping notice was not shown: %s.", tostring(shown))
	end
end

--- Starts the engine and the writer of its files.
--- @param manager table The tap-hold manager.
--- @param options table What manager.init() takes.
--- @param notify function notify(text, { title, level }) -> whether it was shown.
--- @return string outcome "started", "absent" (the daemon goes on without it) or
---   "stuck" (the hook keeps what cannot run: the keyboard must not be captured).
function M.run(manager, options, notify)
	local called, started = pcall(manager.init, options)
	if called and started == true then
		require("tap_hold.engine.writer_start")(manager)
		return "started"
	end
	Logger.error(LOG, "The tap-hold engine did not start, tap-holds and key combinations are off: %s.",
		called and "the keyboard hook refused it" or tostring(started))
	local asked, withdrawn = pcall(manager.withdraw)
	if not asked or withdrawn ~= true then
		Logger.error(LOG, "The keyboard hook keeps the engine that did not start: %s.", tostring(withdrawn))
		return "stuck"
	end
	tell(notify)
	return "absent"
end

return M
