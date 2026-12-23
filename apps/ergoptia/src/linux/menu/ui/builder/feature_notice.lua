--- menu/ui/builder/feature_notice.lua

--- ==============================================================================
--- MODULE: Feature And Refusal Notices (Linux)
--- DESCRIPTION:
--- Binds the shared feature_notice behaviour (the one the macOS menu uses) to the
--- freedesktop notifier and the central logger. The menu builder calls it after
--- every committed feature switch and when the daemon refuses Quit; the login
--- startup toggle calls it once the new state is read back.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local SharedNotice = require("menu.engine.feature_notice")

local LOG = "menu.ui.builder.feature_notice"

-- The ports the shared behaviour injects: the notifier is required at call time
-- so a daemon without notify-send only logs, and the logger lines carry this
-- module's tag.
local PORTS = {
	send = function(text, level) return require("platform.system.notifier").send(text, { level = level }) end,
	info = function(fmt, ...) Logger.info(LOG, fmt, ...) end,
	warn = function(fmt, ...) Logger.warn(LOG, fmt, ...) end,
}

--- Announces that a menu feature was switched on or off.
--- @param label string Already-localised feature name.
--- @param enabled boolean New state.
function M.feature(label, enabled)
	SharedNotice.feature(PORTS, label, enabled)
end

--- Tells the user that start at login was switched and confirmed.
--- @param translate function Locale lookup: key -> localized text.
--- @param enabled boolean Confirmed new state.
function M.start_at_login(translate, enabled)
	SharedNotice.start_at_login(PORTS, translate, enabled)
end

--- Tells the user that Quit was refused because a shutdown already runs.
--- @param translate function Locale lookup: key -> localized text.
function M.quit_refused(translate)
	SharedNotice.quit_refused(PORTS, translate)
end

return M
