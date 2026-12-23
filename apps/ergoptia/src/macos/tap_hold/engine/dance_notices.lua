--- tap_hold/engine/dance_notices.lua

--- ==============================================================================
--- MODULE: Tap-Dance Notices (macOS)
--- DESCRIPTION:
--- Tells the user, once per run, of a tap dance their tap_hold.toml cannot have
--- (more taps than a dance counts) or that may run by accident (a key often
--- pressed several times in a row). Windows and Linux tell the same notices.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local SharedFile = require("tap_hold.engine.shared_file")
local TapDanceFields = require("tap_hold.engine.tap_dance_fields")

local LOG = "karabiner"

--- Tells the user that a field of their file counts more taps than a tap dance
--- may. Windows and Linux tell the same notice. Replaced in tests.
--- @param key_id string Shared key id.
--- @param field string The refused field.
--- @param max_count number The most taps a dance counts.
function M.notify_limit(key_id, field, max_count)
	require("tap_hold.engine.tap_dance_notice").notify_limit(key_id, field, max_count, "macos", { kind = "warn" },
		require("core.i18n.engine.i18n").get, Logger, LOG)
end

--- Tells the user that a tap dance is set on a key often pressed several times
--- in a row. Windows and Linux tell the same notice. Replaced in tests.
--- @param key_id string Shared key id.
function M.notify_risky(key_id)
	require("tap_hold.engine.tap_dance_notice").notify_risky(key_id, "macos", { kind = "warn" },
		require("core.i18n.engine.i18n").get, Logger, LOG)
end

-- The refused slots and the risky keys already told, so a reload does not
-- tell them again.
local told_dance_limits, told_risky_dances = {}, {}

--- Runs a notice once for one subject.
local function tell_once(told, subject, notice, ...)
	if told[subject] then return end
	told[subject] = true
	notice(...)
end

--- Tells the user of a slot the reader refused, when that is what a note says.
--- @param note table One note of tap_hold.engine.shared_file to_model.
--- @param fields table See tap_hold.engine.tap_dance_fields M.parse.
function M.tell_limit(note, fields)
	if not note.dance_limit then return end
	tell_once(told_dance_limits, note.path, M.notify_limit, note.path:match("%.keys%.([^%.]+)%."),
		note.dance_limit, fields.max_count)
end

--- Warns of every key of the file that has a tap dance and is often pressed
--- several times in a row ([tap_dance] risky_keys).
--- @param document table Decoded shared file.
--- @param path string Its path, for the log.
--- @param is_table function Whether a decoded value is a table, not an array.
--- @param fields table See tap_hold.engine.tap_dance_fields M.parse.
function M.warn_risky(document, path, is_table, fields)
	local section = document[SharedFile.TAP_HOLD]
	local keys = is_table(section) and section.keys or nil
	if not is_table(keys) then return end
	for key_id, entry in pairs(keys) do
		if fields.risky[key_id] and is_table(entry) and entry.enabled ~= false and TapDanceFields.has_slot(fields, entry) then
			Logger.warn(LOG, "'%s': the tap dance of '%s' can run by accident — that key is often pressed several times in a row.",
				path, tostring(key_id))
			tell_once(told_risky_dances, key_id, M.notify_risky, key_id)
		end
	end
end

--- Forgets what was told (test seam).
function M.forget()
	told_dance_limits, told_risky_dances = {}, {}
end

return M
