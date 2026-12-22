--- _shared/updater/engine/last_check.lua

--- ==============================================================================
--- MODULE: About Last-Check Row Label (shared)
--- DESCRIPTION:
--- Formats the About row that says when the automatic update check last ran and
--- whether it failed, from the schedule's record (schedule.lua). It stays in the
--- menu whatever the outcome: without it, a check that never runs or always fails
--- looks like an application that is up to date.
---
--- FEATURES & RATIONALE:
--- 1. Three states: no check yet, a check GitHub answered, a check that failed.
---    Failed means the last check is newer than the last success.
--- 2. The date's order comes from the locale (menu.about.date_time) and its
---    fields from the host's clock, passed in: a native menu has no formatter
---    the three drivers share.
--- 3. Every port replays _shared/updater/data/last_check_vectors.json; the AHK
---    one is Updater_LastCheckRowLabel.
--- ==============================================================================

local M = {}

-- The locale key of each state's sentence, and the date's own.
local KEYS = {
	never = "menu.about.last_check_never",
	ok = "menu.about.last_check",
	failed = "menu.about.last_check_failed",
}
local DATE_KEY = "menu.about.date_time"

--- Substitutes every `{name}` of a template in one pass, values literally.
local function fill(template, values)
	return (template:gsub("{([%w_]+)}", function(name) return values[name] end))
end

--- The state of a schedule record.
--- @param record table|nil A sanitized record; nil when it cannot be read.
--- @return string state "never", "ok" or "failed".
--- @return number|nil at Epoch seconds of the last check.
local function state_of(record)
	local at = type(record) == "table" and record.last_check_at or nil
	if type(at) ~= "number" then return "never", nil end
	local success = record.last_success_at
	return type(success) == "number" and success >= at and "ok" or "failed", at
end

--- The row's label.
--- @param record table|nil A sanitized schedule record.
--- @param local_time function (epoch) -> { year, month, day, hour, min }.
--- @param translate function Locale lookup.
--- @return string label
function M.format(record, local_time, translate)
	local state, at = state_of(record)
	local template = translate(KEYS[state])
	if at == nil then return template end
	local time = local_time(at)
	return fill(template, { date = fill(translate(DATE_KEY), {
		year = string.format("%04d", time.year), month = string.format("%02d", time.month),
		day = string.format("%02d", time.day), hour = string.format("%02d", time.hour),
		minute = string.format("%02d", time.min),
	}) })
end

return M
