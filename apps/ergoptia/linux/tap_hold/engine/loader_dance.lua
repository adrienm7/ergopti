--- tap_hold/engine/loader_dance.lua

--- ==============================================================================
--- MODULE: Tap-Hold Loader — Tap Dance Fields (Linux)
--- DESCRIPTION:
--- What the loader does with the tap-dance fields of a key (shared_file.toml
--- [tap_dance]): reads each slot, drops the shipped dance of a key the user
--- changed, refuses a field past the shared maximum and warns of a dance on a
--- key often pressed several times in a row.
---
--- FEATURES & RATIONALE:
--- 1. The log names each problem at every load; the notice comes once per run,
---    as for the loader's other refusals.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local DanceFields = require("tap_hold.engine.tap_dance_fields")
local HoldOptions = require("tap_hold.engine.hold_options")
local Notice = require("tap_hold.engine.tap_dance_notice")

local M = {}
local LOG = "tap_hold.engine.loader"
-- The key and field pairs, and the keys, already told: a reload does not tell
-- them again.
local told_limits, told_risky = {}, {}

--- The canonical form of a tap-dance hold: a hold-picker modifier combination,
--- else a layer, else the value as a tap action id (the manager warns of an
--- action this driver does not run).
local function canonical_hold(value, hold_picker)
	local modifier = HoldOptions.canonical_modifier(value, hold_picker)
	if modifier and modifier ~= "" then return modifier end
	local layer = HoldOptions.canonical_layer(value, hold_picker)
	if layer and layer ~= "" then return layer end
	return require("core.text.engine.utils_core").trim(value)
end

--- Reads the slots of one key in place. A slot that is not a string goes alone:
--- the key keeps its tap and its hold. An empty one is no slot.
--- @param fields table The loader's tap_dance_fields().
--- @param key table The key's fields.
--- @param hold_picker table|nil The shared `[tap_hold.hold_picker]` catalogue.
--- @param outdated function (field, why) Reports an entry that no longer fits.
function M.clean_slots(fields, key, hold_picker, outdated)
	for _, field in ipairs(fields.all) do
		if key[field] ~= nil and type(key[field]) ~= "string" then
			outdated(field, "it must be a string; this tap-dance slot is ignored")
			key[field] = nil
		elseif key[field] == "" then
			key[field] = nil
		end
	end
	for _, field in pairs(fields.holds) do
		if key[field] then key[field] = canonical_hold(key[field], hold_picker) end
	end
end

--- Drops the shipped tap dance of a key whose tap or hold the user changed: it
--- was chosen for the shipped ones, so a Left Shift that types Enter on a tap
--- does not cut on two.
--- @param fields table The loader's tap_dance_fields().
--- @param merged table The shipped fields of the key, edited in place.
--- @param override table The user's fields.
--- @param behaviour table The fields that hold a tap or a hold.
function M.drop_inherited(fields, merged, override, behaviour)
	local changed = false
	for _, field in ipairs(behaviour) do
		if override[field] ~= nil and override[field] ~= (merged[field] or "") then changed = true end
	end
	if not changed then return end
	for _, field in ipairs(fields.all) do merged[field] = nil end
end

--- Tells the user that a field of their file counts more taps than a dance
--- can. The Windows loader tells the same notice (_TapHoldReportDanceLimit).
--- Replaced in tests.
--- @param key_id string Tap-hold key id.
--- @param field string The refused field, as written.
--- @param max_count integer The shared maximum.
function M.notify_limit(key_id, field, max_count)
	Notice.notify_limit(key_id, field, max_count, "linux", { level = "warning" }, Logger, LOG)
end

--- Refuses a tap-dance field no dance counts, naming the limit: the rest of
--- the key applies.
--- @param fields table The loader's tap_dance_fields().
--- @param user_file string
--- @param key_id string
--- @param field any A field no tap-hold key has.
--- @return boolean refused Whether it was a tap-dance field.
function M.refuse(fields, user_file, key_id, field)
	if not DanceFields.classify(fields, field) then return false end
	Logger.error(LOG, "'%s': [tap_hold.keys.%s] %s is refused — a tap dance counts at most %d taps, so this file may name %s.",
		user_file, key_id, field, fields.max_count, table.concat(fields.all, ", "))
	local told = key_id .. "|" .. field
	if not told_limits[told] then
		told_limits[told] = true
		M.notify_limit(key_id, field, fields.max_count)
	end
	return true
end

--- Tells the user that a tap dance is set on a key often pressed several times
--- in a row. Replaced in tests.
--- @param key_id string Tap-hold key id.
function M.notify_risky(key_id)
	Notice.notify_risky(key_id, "linux", { level = "warning" }, Logger, LOG)
end

--- Warns of a key whose taps can add up by accident.
--- @param fields table The loader's tap_dance_fields().
--- @param file string
--- @param key_id string
--- @param key table The key's fields in force.
function M.warn_risky(fields, file, key_id, key)
	if not fields.risky[key_id] or key.enabled == false or not DanceFields.has_slot(fields, key) then return end
	Logger.warn(LOG, "'%s': the tap dance of '%s' can run by accident — that key is often pressed several times in a row.",
		file, key_id)
	if told_risky[key_id] then return end
	told_risky[key_id] = true
	M.notify_risky(key_id)
end

return M
