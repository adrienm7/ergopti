--- _shared/tap_hold/engine/unknown_hold_notice.lua

--- ==============================================================================
--- MODULE: Unknown Hold Modifier Notice (shared)
--- DESCRIPTION:
--- Tells the user that a hold_modifier of their tap-hold file names no
--- modifier. The outdated-entry warning reached only the log: a tester who
--- wrote the menu's French label (« Maj ») for AltGr's hold saw it do nothing
--- and no reason anywhere (field report 2026-12-15). The Windows loader tells
--- the same notice (_TapHoldReportUnknownHold); both Lua drivers send it here.
--- ==============================================================================

local M = {}

--- Sends the translated notice naming the key and the refused value.
--- @param key_id string Tap-hold key id, e.g. "alt_gr".
--- @param value string The refused value, as written.
--- @param driver string Driver whose key label is shown ("macos" or "linux").
--- @param send_options table The driver notifier's options for a warning.
--- @param logger table The driver logger, warned when the notice is not shown.
--- @param log_tag string The caller's log tag.
function M.notify(key_id, value, driver, send_options, logger, log_tag)
	local i18n = require("core.i18n.engine.i18n")
	local ok_label, label = pcall(require("platform.input.keycodes.key_names").label, key_id, driver, i18n.get)
	if not ok_label or type(label) ~= "string" then label = key_id end
	local message = i18n.get("notify.tap_hold_unknown_hold_modifier")
		:gsub("{1}", function() return label end)
		:gsub("{2}", function() return value end)
	local ok, Notifier = pcall(require, "platform.system.notifier")
	if not ok or type(Notifier.send) ~= "function" or Notifier.send(message, send_options) ~= true then
		logger.warn(log_tag, "The unknown hold notice for '%s' was not shown.", key_id)
	end
end

return M
