--- _shared/tap_hold/engine/tap_dance_notice.lua

--- ==============================================================================
--- MODULE: Tap-Dance Notices (shared)
--- DESCRIPTION:
--- Tells the user about a tap-dance setting of their tap-hold file that is
--- refused, or that can run by accident. What reaches only the log looks like a
--- key that does nothing (unknown_hold_notice.lua beside this file has the field
--- report). The Windows loader tells the same notices (_TapHoldReportDanceLimit,
--- _TapHoldReportRiskyDance).
--- ==============================================================================

local M = {}

--- Sends a translated notice; {1} is the key's label, the values follow.
local function send(message_key, key_id, values, driver, send_options, logger, log_tag)
	local i18n = require("core.i18n.engine.i18n")
	local ok_label, label = pcall(require("platform.input.keycodes.key_names").label, key_id, driver, i18n.get)
	if not ok_label or type(label) ~= "string" then label = key_id end
	local message = i18n.get(message_key):gsub("{1}", function() return label end)
	for index, value in ipairs(values) do
		message = message:gsub("{" .. (index + 1) .. "}", function() return tostring(value) end)
	end
	local ok, Notifier = pcall(require, "platform.system.notifier")
	if not ok or type(Notifier.send) ~= "function" or Notifier.send(message, send_options) ~= true then
		logger.warn(log_tag, "The tap-dance notice for '%s' was not shown.", key_id)
	end
end

--- A field that counts more taps than a dance can.
--- @param key_id string Tap-hold key id, e.g. "caps_lock".
--- @param field string The refused field, as written.
--- @param max_count integer The shared maximum (shared_file.toml [tap_dance]).
--- @param driver string Driver whose key label is shown ("macos" or "linux").
--- @param send_options table The driver notifier's options for a warning.
--- @param logger table The driver logger, warned when the notice is not shown.
--- @param log_tag string The caller's log tag.
function M.notify_limit(key_id, field, max_count, driver, send_options, logger, log_tag)
	send("notify.tap_dance_too_many_taps", key_id, { field, max_count }, driver, send_options, logger, log_tag)
end

--- A tap dance on a key often pressed several times in a row.
--- @param key_id string Tap-hold key id, e.g. "space".
--- @param driver string See M.notify_limit, and the next three.
function M.notify_risky(key_id, driver, send_options, logger, log_tag)
	send("notify.tap_dance_risky_key", key_id, {}, driver, send_options, logger, log_tag)
end

return M
