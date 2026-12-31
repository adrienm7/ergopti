--- tap_hold/ui/without_remapping.lua

--- ==============================================================================
--- MODULE: Session Without Remapping (Linux)
--- DESCRIPTION:
--- What a daemon whose tap-hold engine never started does about it: the menu
--- grays what needs the engine and the user is told once. Typing, the menu, the
--- settings and the updates go on, as on macOS when its remap engine is absent.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "tap_hold.ui.without_remapping"

--- Shows the notice. Raises with why it could not be shown.
local function tell(notifier, i18n)
	if not notifier or not i18n then error("no notifier or translations", 0) end
	local shown = notifier.send(i18n.get("startup.remap_unavailable"),
		{ title = i18n.get("startup.remap_unavailable_title"), level = "error" })
	if shown ~= true then error("the notifier refused the notice", 0) end
end

--- Goes on without the tap-hold engine for the whole session.
--- @param notifier table|nil platform.focus.application_notifier, nil when it is unavailable.
--- @param i18n table|nil core.i18n.engine.i18n, nil when it is unavailable.
function M.start(notifier, i18n)
	require("tap_hold.ui.remap_capability").withdraw()
	local told, reason = pcall(tell, notifier, i18n)
	if not told then
		Logger.error(LOG, "The keyboard is not remapped and the user could not be told: %s.", tostring(reason))
	end
end

return M
