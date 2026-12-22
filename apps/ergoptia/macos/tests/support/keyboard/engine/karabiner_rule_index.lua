--- tests/support/keyboard/engine/karabiner_rule_index.lua

--- ==============================================================================
--- MODULE: Karabiner Rule Index (test support)
--- DESCRIPTION:
--- The manipulators of a rule graph by physical key, in rule order, for the
--- pinned Karabiner model (tests/support/karabiner_model.lua).
--- ==============================================================================

local M = {}

-- Manipulators by physical key, in rule order, for each rule graph, so find()
-- scans only one key's candidates, and the place of each manipulator in that
-- order. Weak keys release an index with its graph.
local KEY_INDEX = setmetatable({}, { __mode = "k" })
local PLACES = setmetatable({}, { __mode = "k" })

--- Returns the per-key manipulator index of one rule graph.
--- @param rules table The profile's complex_modifications rules.
--- @return table index Key code → manipulators, in rule order.
--- @return table places Manipulator → its place in rule order.
function M.of(rules)
	local index = KEY_INDEX[rules]
	if index ~= nil then return index, PLACES[rules] end
	index = {}
	local places, place = {}, 0
	for _, rule in ipairs(rules) do
		for _, manipulator in ipairs(rule.manipulators or {}) do
			place = place + 1
			places[manipulator] = place
			local from = manipulator.from or {}
			if from.key_code ~= nil and from.simultaneous == nil then
				local list = index[from.key_code] or {}
				list[#list + 1] = manipulator
				index[from.key_code] = list
			end
		end
	end
	KEY_INDEX[rules], PLACES[rules] = index, places
	return index, places
end

return M
