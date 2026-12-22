--- _shared/tap_hold/engine/tap_dance_fields.lua

--- ==============================================================================
--- MODULE: Tap-Dance Fields (shared)
--- DESCRIPTION:
--- Derives the tap-dance fields of a [tap_hold.keys.<id>] entry from
--- [tap_dance] of _shared/tap_hold/data/shared_file.toml: how many taps a dance
--- counts, the field of each count, and what a field name outside that range is.
---
--- FEATURES & RATIONALE:
--- 1. One number. max_tap_count is the only place the maximum is written, so
---    raising it adds the fields, the menu rows and the accepted configuration
---    together; no list of names is kept in step by hand.
--- 2. A field past the maximum is told apart from an unknown field, so the
---    loader names the limit instead of saying the field does not exist.
--- 3. Pure: the caller decodes the file. windows/tap_hold/engine/loader.ahk
---    ports it (TapDanceSpec).
--- ==============================================================================

local M = {}

-- The action of an empty slot, as every tap-hold file and picker writes it.
M.NO_ACTION = "none"

local PLACEHOLDER = "{n}"

--- The field of `taps` taps in a template.
local function field_name(template, taps)
	return (template:gsub("{n}", function() return tostring(taps) end))
end

--- The fixed text around the number of a template, checked.
local function split_template(section, name)
	local template = section[name]
	if type(template) ~= "string" or not template:match("^[a-z][a-z_]*_{n}$") then
		error("shared tap-hold file spec: [tap_dance] " .. name .. " needs a field name ending in " .. PLACEHOLDER, 0)
	end
	return template:sub(1, #template - #PLACEHOLDER)
end

--- A list of key ids as a set, checked.
local function key_set(section, name)
	local list = section[name]
	if type(list) ~= "table" then error("shared tap-hold file spec: [tap_dance] needs " .. name, 0) end
	local set = {}
	for _, key_id in ipairs(list) do
		if type(key_id) ~= "string" or key_id == "" or set[key_id] then
			error("shared tap-hold file spec: [tap_dance] " .. name .. " needs distinct key ids", 0)
		end
		set[key_id] = true
	end
	return set
end

--- [tap_dance.superseded_by] as sets, checked.
local function superseded_sets(section)
	if type(section.superseded_by) ~= "table" then
		error("shared tap-hold file spec: [tap_dance] needs superseded_by", 0)
	end
	local sets = {}
	for action in pairs(section.superseded_by) do sets[action] = key_set(section.superseded_by, action) end
	return sets
end

--- Validates [tap_dance] and derives its fields.
--- @param section table The decoded [tap_dance].
--- @return table fields `{ max_count, taps = { [n] = field }, holds = { [n] =
---   field }, all = { field }, prefixes = { tap, hold } }`. `taps[n]` is the
---   action of n taps; `holds[n]` is the hold of press n, after n - 1 taps.
---   Also `at_once`, the set of the key ids whose taps never wait, and
---   `risky`, the set of those often pressed several times in a row, and
---   `superseded_by`, for an action the set of the later ones that undo it.
function M.parse(section)
	if type(section) ~= "table" then error("shared tap-hold file spec: [tap_dance] is missing", 0) end
	local max_count = section.max_tap_count
	if type(max_count) ~= "number" or max_count % 1 ~= 0 or max_count < 2 then
		error("shared tap-hold file spec: [tap_dance] max_tap_count is a whole number from 2", 0)
	end
	local prefixes = { tap = split_template(section, "tap_field"), hold = split_template(section, "hold_field") }
	if prefixes.tap == prefixes.hold then
		error("shared tap-hold file spec: [tap_dance] needs two distinct field names", 0)
	end
	local fields = { max_count = max_count, taps = {}, holds = {}, all = {}, prefixes = prefixes,
		at_once = key_set(section, "at_once_keys"), risky = key_set(section, "risky_keys"),
		superseded_by = superseded_sets(section) }
	for count = 2, max_count do
		fields.taps[count] = field_name(section.tap_field, count)
		fields.all[#fields.all + 1] = fields.taps[count]
	end
	for count = 2, max_count do
		fields.holds[count] = field_name(section.hold_field, count - 1)
		fields.all[#fields.all + 1] = fields.holds[count]
	end
	return fields
end

--- What a field name is to a tap dance.
--- @param fields table See M.parse.
--- @param name any A field of a key entry.
--- @return string|nil kind "tap" or "hold" when the name has the form of a
---   tap-dance field, nil otherwise.
--- @return integer|nil count The press it configures, nil when no dance counts it.
--- @return string|nil digits The number as written.
function M.classify(fields, name)
	if type(name) ~= "string" then return nil end
	for _, kind in ipairs({ "tap", "hold" }) do
		local prefix = fields.prefixes[kind]
		local digits = name:sub(1, #prefix) == prefix and name:sub(#prefix + 1):match("^%d+$") or nil
		if digits then
			local slots = kind == "tap" and fields.taps or fields.holds
			local count = tonumber(digits) + (kind == "hold" and 1 or 0)
			return kind, slots[count] == name and count or nil, digits
		end
	end
	return nil
end

--- The counts whose tap runs as soon as it is made: every later count of the
--- dance has a tap that supersedes it. A hold that is not the key's ordinary one
--- takes the place of the taps before it, so a dance with one has none.
--- @param fields table See M.parse.
--- @param taps table The action of each count that has one, the single tap's at 1.
--- @param holds table The hold of each count that has one, equal values being the
---   same hold, the key's ordinary one at 1.
--- @return table early Set of counts.
function M.early_taps(fields, taps, holds)
	local early, last = {}, 1
	for count, hold in pairs(holds) do
		if hold ~= holds[1] then return early end
		last = math.max(last, count)
	end
	for count in pairs(taps) do last = math.max(last, count) end
	for count, action in pairs(taps) do
		local superseders, superseded = fields.superseded_by[action], count < last
		for later = count + 1, last do
			superseded = superseded and superseders ~= nil and superseders[taps[later]] == true
		end
		if superseded then early[count] = true end
	end
	return early
end

--- Whether a key entry has a tap-dance slot.
--- @param fields table See M.parse.
--- @param entry table A key's fields.
--- @return boolean
function M.has_slot(fields, entry)
	for _, field in ipairs(fields.all) do
		if type(entry[field]) == "string" and entry[field] ~= "" then return true end
	end
	return false
end

return M
