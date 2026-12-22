--- keyboard/engine/runtime/key_binding.lua

--- ==============================================================================
--- MODULE: Key Binding (macOS)
--- DESCRIPTION:
--- One tap-hold key's binding in the Karabiner settings: its tap, its hold, its
--- own delay and its tap-dance slots, under the file's own field names
--- (_shared/tap_hold/data/shared_file.toml [tap_dance]). Every edit of a binding
--- goes through here, so none forgets a slot.
---
--- FEATURES & RATIONALE:
--- 1. Pure: every function returns a fresh binding and changes nothing.
--- 2. A shipped tap dance goes with the shipped tap and hold: changing either
---    one drops it, as Windows and Linux do for a key laid over the shipped one.
---    A dance the user set themself stays.
--- ==============================================================================

local M = {}

local Defaults = require("keyboard.engine.runtime.defaults")

local NONE = "none"

--- Every field that holds an action, the tap and the hold first.
M.ACTION_FIELDS = { "tap", "hold" }
for _, field in ipairs(Defaults.tap_dance_fields.all) do M.ACTION_FIELDS[#M.ACTION_FIELDS + 1] = field end

--- Every field of a binding.
M.FIELDS = { "timeout_ms" }
for index, field in ipairs(M.ACTION_FIELDS) do table.insert(M.FIELDS, index, field) end

local DANCE = {}
for _, field in ipairs(Defaults.tap_dance_fields.all) do DANCE[field] = true end

--- Whether a field is a tap-dance slot.
--- @param field any
--- @return boolean
function M.is_dance_field(field)
	return DANCE[field] == true
end

--- A detached copy, its tap and hold filled in.
--- @param cfg table|nil
--- @return table binding
function M.copy(cfg)
	local out = {}
	for _, field in ipairs(M.FIELDS) do out[field] = (cfg or {})[field] end
	out.tap, out.hold = out.tap or NONE, out.hold or NONE
	return out
end

--- The action of one field, "none" when it has none.
--- @param cfg table|nil
--- @param field string
--- @return string action_id
function M.action(cfg, field)
	return type(cfg) == "table" and cfg[field] or NONE
end

--- The shipped binding of a key; one with no recommendation holds nothing.
--- @param key_id string Key id of tap_hold_keys.json.
--- @return table binding
function M.recommended(key_id)
	local preset = Defaults.tap_hold[key_id] or {}
	local out = M.copy({ tap = preset[1], hold = preset[2] })
	for field in pairs(DANCE) do out[field] = preset[field] end
	return out
end

--- Whether two bindings run the same actions.
--- @param left table|nil
--- @param right table|nil
--- @return boolean
function M.same_actions(left, right)
	for _, field in ipairs(M.ACTION_FIELDS) do
		if M.action(left, field) ~= M.action(right, field) then return false end
	end
	return true
end

--- Whether a binding runs anything.
--- @param cfg table|nil
--- @return boolean
function M.is_bound(cfg)
	return not M.same_actions(cfg, nil)
end

--- A binding with one field changed.
--- @param key_id string Key id of tap_hold_keys.json.
--- @param cfg table|nil The binding in force.
--- @param field string One of M.FIELDS.
--- @param value any The new value; nil or "none" clears a tap-dance slot.
--- @return table binding
function M.with(key_id, cfg, field, value)
	local out = M.copy(cfg)
	if (field == "tap" or field == "hold") and out[field] ~= value then
		local shipped, inherited = M.recommended(key_id), true
		for name in pairs(DANCE) do
			if M.action(out, name) ~= M.action(shipped, name) then inherited = false end
		end
		if inherited then for name in pairs(DANCE) do out[name] = nil end end
	end
	if DANCE[field] and value == NONE then value = nil end
	out[field] = value
	return out
end

--- A binding with every action cleared; its own delay stays.
--- @param cfg table|nil
--- @return table binding
function M.cleared(cfg)
	return M.copy({ timeout_ms = (cfg or {}).timeout_ms })
end

return M
