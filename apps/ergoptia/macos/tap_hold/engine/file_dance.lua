--- tap_hold/engine/file_dance.lua

--- ==============================================================================
--- MODULE: Tap-Hold File — Tap Dance Warnings (macOS)
--- DESCRIPTION:
--- What the driver says of the tap-dance fields of tap_hold.toml: a field that
--- counts more taps than the shared maximum, and a dance on a key often pressed
--- several times in a row. Windows and Linux tell the same notices.
---
--- FEATURES & RATIONALE:
--- 1. The log names each problem at every load; the notice comes once per run.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")
local TapDanceFields = require("tap_hold.engine.tap_dance_fields")
local Notice = require("tap_hold.engine.tap_dance_notice")
local SharedFile = require("tap_hold.engine.shared_file")

local M = {}
local LOG = "karabiner"
local WARNING = { kind = "warn" }
-- The refused slots and the risky keys already told, so a reload does not
-- tell them again.
local told_limits, told_risky = {}, {}

--- Tells the user that a field of their file counts more taps than a tap dance
--- may. Replaced in tests.
--- @param key_id string Shared key id.
--- @param field string The refused field.
--- @param max_count number The most taps a dance counts.
function M.notify_limit(key_id, field, max_count)
	Notice.notify_limit(key_id, field, max_count, "macos", WARNING, Logger, LOG)
end

--- Tells the user that a tap dance is set on a key often pressed several times
--- in a row. Replaced in tests.
--- @param key_id string Shared key id.
function M.notify_risky(key_id)
	Notice.notify_risky(key_id, "macos", WARNING, Logger, LOG)
end

--- Runs a notice once for one subject.
local function tell_once(told, subject, notice, ...)
	if told[subject] then return end
	told[subject] = true
	notice(...)
end

--- Tells once of a field past the maximum.
--- @param path string The field's path in the file (tap_hold.keys.<key>.<field>).
--- @param field string
--- @param max_count number
function M.tell_limit(path, field, max_count)
	tell_once(told_limits, path, M.notify_limit, path:match("%.keys%.([^%.]+)%."), field, max_count)
end

--- Warns of every key of the file that has a tap dance and is often pressed
--- several times in a row ([tap_dance] risky_keys).
--- @param fields table The shared tap-dance fields.
--- @param document table The decoded file.
--- @param path string The file, for the log.
--- @param is_table function(value) -> boolean
function M.warn_risky(fields, document, path, is_table)
	local section = document[SharedFile.TAP_HOLD]
	local keys = is_table(section) and section.keys or nil
	if not is_table(keys) then return end
	for key_id, entry in pairs(keys) do
		if fields.risky[key_id] and is_table(entry) and entry.enabled ~= false and TapDanceFields.has_slot(fields, entry) then
			Logger.warn(LOG, "'%s': the tap dance of '%s' can run by accident — that key is often pressed several times in a row.",
				path, tostring(key_id))
			tell_once(told_risky, key_id, M.notify_risky, key_id)
		end
	end
end

--- Test seam: forgets what was told.
function M._reset_for_test() told_limits, told_risky = {}, {} end

return M
