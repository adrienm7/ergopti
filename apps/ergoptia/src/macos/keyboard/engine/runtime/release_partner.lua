--- keyboard/engine/runtime/release_partner.lua

--- ==============================================================================
--- MODULE: Release Partner Rules (macOS)
--- DESCRIPTION:
--- Two modifier keys can be bound to their release together (ADR 013: left Ctrl
--- and left Shift open the hotstring search). Karabiner runs the taps of those
--- keys, so the key pressed under its partner needs a manipulator of its own that
--- only holds: the shortcut then runs and no tap does.
---
--- FEATURES & RATIONALE:
--- 1. The first key needs nothing: Karabiner drops its to_if_alone at the next
---    key-down.
--- 2. The variant is the key's own press without its tap, first in its rule and
---    conditioned on the partner's ke_held_ variable, so the hold, the physical
---    tracking and the heatmap ledger stay those of the key.
--- ==============================================================================

local TapDanceRules = require("keyboard.engine.runtime.tap_dance_rules")
local deep_copy = require("core.text.engine.table_util").deep_copy_with_keys

local M = {}

-- The Karabiner key codes of the ids a release names (shortcut_sequences.json).
local KEY_CODE_OF_ID = { left_ctrl = "left_control", left_shift = "left_shift", right_shift = "right_shift" }

--- The partners of each key.
--- @param pairs_bound table|nil Array of { id, id }.
--- @return table partners { [key_code] = { key_code } }
function M.partners(pairs_bound)
	local partners = {}
	for _, pair in ipairs(pairs_bound or {}) do
		for index, id in ipairs(pair) do
			local code = assert(KEY_CODE_OF_ID[id], "release partner: no key code for " .. tostring(id))
			partners[code] = partners[code] or {}
			partners[code][#partners[code] + 1] = KEY_CODE_OF_ID[pair[3 - index]]
		end
	end
	return partners
end

--- The key's press without its tap, taken while its partner is held.
local function holding_press(press, key_def, held_var_name, partner)
	local copy = deep_copy(press)
	copy.from = deep_copy(key_def.from)
	copy.to_if_alone, copy.to_if_held_down, copy.to_delayed_action, copy.parameters = nil, nil, nil, nil
	copy.conditions = copy.conditions or {}
	table.insert(copy.conditions, { type = "variable_if", name = held_var_name(partner), value = 1 })
	copy.to = TapDanceRules.uncounted(copy.to, TapDanceRules.names(held_var_name(key_def.from.key_code)))
	return copy
end

--- Adds to a key's rule the presses taken under its partners.
--- @param rule table Karabiner rule, changed in place.
--- @param key_def table Entry from TAP_HOLD_KEYS.
--- @param partners table From M.partners.
--- @param held_var_name function (key_code) -> its ke_held_ variable.
function M.apply(rule, key_def, partners, held_var_name)
	local press = rule.manipulators[#rule.manipulators]
	-- A key that only holds has no tap to keep quiet.
	if press.to_if_alone == nil and press.to_delayed_action == nil then return end
	for _, partner in ipairs(partners[key_def.from.key_code] or {}) do
		table.insert(rule.manipulators, 1, holding_press(press, key_def, held_var_name, partner))
	end
end

return M
