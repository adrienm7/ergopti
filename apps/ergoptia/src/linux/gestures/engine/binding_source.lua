--- gestures/engine/binding_source.lua

--- ==============================================================================
--- MODULE: Binding Source (Linux)
--- DESCRIPTION:
--- Where the canonical configuration stores the action of a binding, and the
--- guard of a key combination's own owner. The gestures manager checks both
--- before it starts a user program or a window switch, so neither runs for a
--- binding the user has just changed.
--- ==============================================================================

local M = {}

--- The action the canonical document stores for a binding's slot: [gestures],
--- a [shortcuts] section, or a chord's [mod_combos.config.<pair>] combo.
--- @param config table Decoded configuration.
--- @param section string
--- @param id string The binding's slot in its section.
--- @return string|nil action
function M.stored_action(config, section, id)
	if section == "gestures" then return type(config.gestures) == "table" and config.gestures[id] or nil end
	if section == "key_combination_chords" then
		local combos = type(config.mod_combos) == "table" and config.mod_combos.config or nil
		local row = type(combos) == "table" and combos[id] or nil
		return type(row) == "table" and row.combo or nil
	end
	local actions = type(config.shortcuts) == "table" and config.shortcuts[section] or nil
	return type(actions) == "table" and actions[id] or nil
end

--- The owner guard of a key combination's tap or chord, nil for another binding.
--- @param binding string
--- @param section string
--- @param action string
--- @return function|nil guard
function M.combination_guard(binding, section, action)
	local KeyCombinations = require("shortcuts.engine.key_combinations")
	if section == "key_combination_taps" then return KeyCombinations.capture_action(binding, action) end
	if section == "key_combination_chords" then return KeyCombinations.capture_chord(binding, action) end
	return nil
end

return M
