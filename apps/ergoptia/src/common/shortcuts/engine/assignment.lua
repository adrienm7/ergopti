--- common/shortcuts/engine/assignment.lua

--- Keeps explicit ordinary keyboard assignments distinct from neutral absence.
--- Scope clear/restoration and fresh templates retain their sparse semantics.
local ConfigKeys = require("settings._generated.keys")
local ConfigOutdated = require("settings.engine.migration.outdated")
local PhysicalSlots = require("shortcuts.engine.physical_slots")

local M = {}

M.INTENT = "keyboard_assignment"

--- Builds one user assignment after the actual host validates both catalogues.
--- @param slot_id string Stable ordinary owned slot, contextual slots included.
--- @param action_id string Assignable action, including explicit "none".
--- @param is_owned function Exact native ordinary-slot catalogue predicate.
--- @param is_assignable function Exact native assignable-action predicate.
--- @return table operation Nondelete row for the existing acknowledged writer.
function M.operation(slot_id, action_id, is_owned, is_assignable)
	assert(type(slot_id) == "string" and slot_id ~= "" and type(action_id) == "string"
		and type(is_owned) == "function" and type(is_assignable) == "function",
		"keyboard assignment requires its actual slot and action owners")
	assert(is_owned(slot_id) == true, "keyboard assignment slot is not owned")
	assert(is_assignable(action_id) == true, "keyboard assignment action is not assignable")
	return { section = ConfigKeys.KEY.SHORTCUTS_KEYBOARD, key = slot_id, value = action_id, intent = M.INTENT }
end

--- Recognizes only the closed keyboard assignment intent at the writer boundary.
--- @param row table Writer operation before neutral projection.
--- @return boolean intentional Whether sparse normalization must preserve value.
function M.is_intentional(row)
	if row.intent == nil then return false end
	assert(row.intent == M.INTENT and row.section == ConfigKeys.KEY.SHORTCUTS_KEYBOARD
		and type(row.key) == "string" and row.key ~= ""
		and row.delete == nil and type(row.value) == "string",
		"keyboard assignment intent requires an exact nondelete ordinary action row")
	return true
end

--- The default action of every ordinary keyboard slot the feature manifest
--- declares.
--- @param features table The manifest's feature rows.
--- @return table defaults slot id -> default action id.
function M.manifest_defaults(features)
	local defaults = {}
	for _, entry in ipairs(features) do
		if entry.section == ConfigKeys.KEY.SHORTCUTS_KEYBOARD and type(entry.id) == "string"
			and type(entry.default) == "string" then
			defaults[entry.id] = entry.default
		end
	end
	return defaults
end

--- Walks the [shortcuts.keyboard] assignments of a decoded configuration: an
--- owned slot reaches consume, a physical slot is refused in a candidate and
--- otherwise reported, and any other key is reported once as unknown.
--- @param decoded table The decoded configuration.
--- @param consume function consume(slot, action) for each owned slot.
--- @param owns_slot function The driver's ordinary-slot predicate.
--- @param candidate boolean|nil True for a candidate about to be written.
--- @param logger table The driver's logger, for the reports.
function M.walk(decoded, consume, owns_slot, candidate, logger)
	local shortcuts = ConfigOutdated.settings_table(decoded.shortcuts, { "shortcuts" }, logger)
	if shortcuts == nil then return end
	local assignments = ConfigOutdated.settings_table(shortcuts.keyboard, { "shortcuts", "keyboard" }, logger)
	if assignments == nil then return end
	for slot, action in pairs(assignments) do
		if owns_slot(slot) then consume(slot, action)
		elseif PhysicalSlots.is_namespace(slot) then
			assert(not candidate, "physical keyboard candidate contains an invalid slot")
			ConfigOutdated.report({ "shortcuts", "keyboard", slot }, "invalid physical shortcut identity", logger)
		else
			-- A key no slot owns (an id a past build used, a typo) used to vanish
			-- without a word. It is named once and offered by the cleanup.
			ConfigOutdated.report({ "shortcuts", "keyboard", slot }, ConfigOutdated.UNKNOWN_SLOT, logger)
		end
	end
end

--- The explicit physical-slot assignments, sorted by slot id.
--- @param explicit table slot id -> action id of the explicit assignments.
--- @param label_of function label_of(slot) -> the slot's label.
--- @return table rows Array of { id, label, action }.
function M.physical_rows(explicit, label_of)
	local slots, result = {}, {}
	for slot in pairs(explicit) do
		if PhysicalSlots.is_namespace(slot) then slots[#slots + 1] = slot end
	end
	table.sort(slots)
	for _, slot in ipairs(slots) do result[#result + 1] = { id = slot, label = label_of(slot), action = explicit[slot] } end
	return result
end

return M
