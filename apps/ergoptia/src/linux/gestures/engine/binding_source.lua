--- gestures/engine/binding_source.lua

--- ==============================================================================
--- MODULE: Binding Source (Linux)
--- DESCRIPTION:
--- Reads back from the canonical configuration what a binding runs. The gestures
--- manager checks it before it starts a user program or a window switch, so
--- neither runs for a binding the user has just changed.
--- ==============================================================================

local M = {}

--- The action the canonical document stores for a binding's slot: [gestures],
--- a [shortcuts] section, or a chord's [mod_combos.config.<pair>] combo.
--- @param config table Decoded configuration.
--- @param section string
--- @param id string The binding's slot in its section.
--- @return string|nil action
local function stored_action(config, section, id)
	if section == "gestures" then return type(config.gestures) == "table" and config.gestures[id] or nil end
	if section == "key_combination_chords" then
		local combos = type(config.mod_combos) == "table" and config.mod_combos.config or nil
		local row = type(combos) == "table" and combos[id] or nil
		return type(row) == "table" and row.combo or nil
	end
	local actions = type(config.shortcuts) == "table" and config.shortcuts[section] or nil
	return type(actions) == "table" and actions[id] or nil
end

--- Whether the document stores an action for a binding, with its value.
--- @param config table Decoded configuration.
--- @param slot table { section, id }; no section for a workflow step, which
---   names its action itself and stores nothing.
--- @param action string
--- @param parameter table|nil { section, key, value } of a parameterized action.
--- @return boolean
function M.stores(config, slot, action, parameter)
	if slot.section == nil then return true end
	if stored_action(config, slot.section, slot.id) ~= action then return false end
	if parameter == nil then return true end
	local parameters = config[parameter.section]
	return type(parameters) == "table" and parameters[parameter.key] == parameter.value
end

return M
