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

local NONE = require("tap_hold.engine.tap_dance_fields").NONE

--- The shipped defaults in force, read at each use: one owner holds them, and
--- a copy kept here would outlive its reload.
local function defaults()
	return require("keyboard.engine.runtime.defaults")
end

--- The tap-dance fields of a binding.
local function dance_fields()
	return defaults().tap_dance_fields.all
end

--- Every field that holds an action, the tap and the hold first.
--- @return table fields
function M.action_fields()
	local out = { "tap", "hold" }
	for _, field in ipairs(dance_fields()) do out[#out + 1] = field end
	return out
end

--- Every field of a binding.
--- @return table fields
function M.fields()
	local out = M.action_fields()
	out[#out + 1] = "timeout_ms"
	return out
end

--- Whether a field is a tap-dance slot.
--- @param field any
--- @return boolean
function M.is_dance_field(field)
	for _, name in ipairs(dance_fields()) do
		if name == field then return true end
	end
	return false
end

--- Whether a binding has a tap-dance slot.
--- @param cfg table|nil
--- @return boolean
function M.has_dance(cfg)
	for _, field in ipairs(dance_fields()) do
		if M.action(cfg, field) ~= NONE then return true end
	end
	return false
end

--- A delay in the whole milliseconds Karabiner takes and the menus show: the
--- nearest one, halves up, as Linux and Windows round theirs, and never none. A
--- value that is no positive delay comes back as it is.
--- @param ms any
--- @return any ms
function M.whole_ms(ms)
	if type(ms) ~= "number" or not (ms > 0) then return ms end
	return math.max(1, math.floor(ms + 0.5))
end

--- A detached copy, its tap and hold filled in.
--- @param cfg table|nil
--- @return table binding
function M.copy(cfg)
	local out = {}
	for _, field in ipairs(M.fields()) do out[field] = (cfg or {})[field] end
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
	local preset = defaults().tap_hold[key_id] or {}
	local out = M.copy({ tap = preset[1], hold = preset[2] })
	for _, field in ipairs(dance_fields()) do out[field] = preset[field] end
	return out
end

--- Whether two bindings run the same actions.
--- @param left table|nil
--- @param right table|nil
--- @return boolean
function M.same_actions(left, right)
	for _, field in ipairs(M.action_fields()) do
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

--- Whether a tap of the key is the binding's to run: it has a tap action or a
--- tap-dance slot. A hold alone leaves the tap to the key itself.
--- @param cfg table|nil
--- @return boolean
function M.claims_tap(cfg)
	return M.action(cfg, "tap") ~= NONE or M.has_dance(cfg)
end

--- A binding with one field changed.
--- @param key_id string Key id of tap_hold_keys.json.
--- @param cfg table|nil The binding in force.
--- @param field string One of M.fields().
--- @param value any The new value; nil or "none" clears a tap-dance slot.
--- @return table binding
function M.with(key_id, cfg, field, value)
	local out = M.copy(cfg)
	if (field == "tap" or field == "hold") and out[field] ~= value then
		local shipped, inherited = M.recommended(key_id), true
		for _, name in ipairs(dance_fields()) do
			if M.action(out, name) ~= M.action(shipped, name) then inherited = false end
		end
		if inherited then for _, name in ipairs(dance_fields()) do out[name] = nil end end
	end
	if M.is_dance_field(field) and value == NONE then value = nil end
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
