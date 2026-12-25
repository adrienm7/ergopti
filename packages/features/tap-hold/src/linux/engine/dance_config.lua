--- tap_hold/engine/dance_config.lua

--- ==============================================================================
--- MODULE: Tap-Dance Configuration (Linux)
--- DESCRIPTION:
--- What the loader (loader.lua) makes of the tap-dance slots of a key: reads
--- them, refuses the ones no dance counts, drops the shipped ones that no longer
--- fit, and warns of a key whose taps can add up by accident.
---
--- FEATURES & RATIONALE:
--- 1. A bad slot goes alone: the key keeps its tap, its hold and its other slots.
--- 2. The log says it at every load, the notice once per run.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local HoldOptions = require("tap_hold.engine.hold_options")
local DanceFields = require("tap_hold.engine.tap_dance_fields")

local LOG = "tap_hold.engine.dance_config"




-- ===========================
-- ===========================
-- ======= 1/ Notices ========
-- ===========================
-- ===========================

--- Tells the user that a field of their file counts more taps than a dance
--- can. The Windows loader tells the same notice (_TapHoldReportDanceLimit).
--- Replaced in tests.
--- @param key_id string Tap-hold key id.
--- @param field string The refused field, as written.
--- @param max_count integer The shared maximum.
--- @param translate function fn(locale_key) -> string.
function M.notify_limit(key_id, field, max_count, translate)
	require("tap_hold.engine.tap_dance_notice").notify_limit(key_id, field, max_count, "linux",
		{ level = "warning" }, translate, Logger, LOG)
end

-- The key and field pairs already told, as the loader's told_unknown_holds.
local told_dance_limits = {}

--- Tells the user that a tap dance is set on a key often pressed several times
--- in a row. Replaced in tests.
--- @param key_id string Tap-hold key id.
--- @param translate function See M.notify_limit.
function M.notify_risky(key_id, translate)
	require("tap_hold.engine.tap_dance_notice").notify_risky(key_id, "linux", { level = "warning" }, translate, Logger, LOG)
end

-- The keys already told, as the loader's told_unknown_holds.
local told_risky_dances = {}




-- ===========================
-- ===========================
-- ======= 2/ Slots ==========
-- ===========================
-- ===========================

--- The canonical form of a tap-dance hold: a hold-picker modifier combination,
--- else a layer, else the value as a tap action id (the manager warns of an
--- action this driver does not run).
--- @param value string
--- @param hold_picker table|nil The shared `[tap_hold.hold_picker]` catalogue.
--- @return string canonical, string kind "modifier", "layer" or "action"
local function canonical_hold(value, hold_picker)
	local modifier = HoldOptions.canonical_modifier(value, hold_picker)
	if modifier and modifier ~= "" then return modifier, "modifier" end
	local layer = HoldOptions.canonical_layer(value, hold_picker)
	if layer and layer ~= "" then return layer, "layer" end
	return require("core.text.engine.utils_core").trim(value), "action"
end

--- Checks the slots of a key, in place. One that is not a string is dropped;
--- an empty one is no slot.
--- @param key table The key's fields.
--- @param fields table See tap_hold.engine.tap_dance_fields M.parse.
--- @param hold_picker table|nil The shared `[tap_hold.hold_picker]` catalogue.
--- @param outdated function(field, reason) Reports a slot the file must repair.
function M.validate(key, fields, hold_picker, outdated)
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
--- @param merged table The shipped fields of the key, edited in place.
--- @param override table The user's fields.
--- @param fields table See M.validate.
--- @param behaviour table The names of the key's tap and hold fields.
function M.drop_inherited(merged, override, fields, behaviour)
	local changed = false
	for _, field in ipairs(behaviour) do
		if override[field] ~= nil and override[field] ~= (merged[field] or "") then changed = true end
	end
	if not changed then return end
	for _, field in ipairs(fields.all) do merged[field] = nil end
end

--- Refuses a field with the form of a slot that no dance counts, naming the
--- limit: the rest of the key applies.
--- @param user_file string The file, for the log.
--- @param key_id string Tap-hold key id.
--- @param field any A field no tap-hold key has.
--- @param fields table See M.validate.
--- @param translate function See M.notify_limit.
--- @return boolean refused False when the field is no slot at all.
function M.refuses(user_file, key_id, field, fields, translate)
	if not DanceFields.classify(fields, field) then return false end
	Logger.error(LOG, "'%s': [tap_hold.keys.%s] %s is refused — a tap dance counts at most %d taps, so this file may name %s.",
		user_file, key_id, field, fields.max_count, table.concat(fields.all, ", "))
	local told = key_id .. "|" .. field
	if not told_dance_limits[told] then
		told_dance_limits[told] = true
		M.notify_limit(key_id, field, fields.max_count, translate)
	end
	return true
end

--- Warns of a dance on a key whose taps can add up by accident.
--- @param user_file string The file, for the log.
--- @param key_id string Tap-hold key id.
--- @param key table The key's fields, checked.
--- @param fields table See M.validate.
--- @param translate function See M.notify_limit.
function M.warn_if_risky(user_file, key_id, key, fields, translate)
	if not fields.risky[key_id] or key.enabled == false or not DanceFields.has_slot(fields, key) then return end
	Logger.warn(LOG, "'%s': the tap dance of '%s' can run by accident — that key is often pressed several times in a row.",
		user_file, key_id)
	if told_risky_dances[key_id] then return end
	told_risky_dances[key_id] = true
	M.notify_risky(key_id, translate)
end

return M
