--- keyboard/engine/runtime/capsword_rule.lua

--- ==============================================================================
--- MODULE: Deployed CapsWord Rule (Karabiner)
--- DESCRIPTION:
--- What of keyboard/data/capsword.json the generator deploys, and where: the
--- settings own every exit but Caps Lock, the key pairs own every start, and
--- the rule stands behind the pairs.
--- ==============================================================================

local M = {}

-- The CapsWord exits [shortcuts.caps_word] decides: every one of capsword.json
-- but Caps Lock itself. keyboard/engine/runtime/watchers.lua ends CapsWord on the
-- character typed, the key that comes out and the pointer kind the user checked;
-- a Karabiner exit would end it on the physical key whatever they chose, and
-- missed the arrow a layer key or a tap-hold sends. capsword.json keeps every
-- exit: it is the historical anchor each released graph was built from.

--- Whether one CapsWord manipulator is an exit the settings own.
--- @param manipulator table Karabiner manipulator.
--- @return boolean
local function is_capsword_setting_exit(manipulator)
	local from = type(manipulator) == "table" and manipulator.from or nil
	if type(from) ~= "table" or from.key_code == "caps_lock" then return false end
	for _, condition in ipairs(manipulator.conditions or {}) do
		if condition.name == "capsword" and condition.type == "variable_if" and condition.value == 1 then return true end
	end
	return false
end

--- Whether one CapsWord manipulator turns CapsWord on. The two of capsword.json
--- fire for any key holding right Option or the layer, whatever that key's own
--- pair with Caps Lock was set to: they are not deployed, so the pair decides.
--- @param manipulator table Karabiner manipulator.
--- @return boolean
local function is_capsword_start(manipulator)
	for _, event in ipairs(manipulator.to or {}) do
		local variable = event.set_variable
		if variable and variable.name == "capsword" and variable.value == 1 then return true end
	end
	return false
end

--- The deployed CapsWord rule: capsword.json without the exits the settings own
--- and without the starts the key pairs own.
--- The kept manipulators are the decoded tables themselves, so the build's
--- shared-table refusal still sees what the JSON codec returned.
--- @param rule table Decoded capsword.json (the anchor keeps its own copy).
--- @return table rule Deployable rule.
function M.deployable(rule)
	local deployed = {}
	for field, value in pairs(rule) do deployed[field] = value end
	local kept = {}
	for _, manipulator in ipairs(rule.manipulators or {}) do
		if not is_capsword_setting_exit(manipulator) and not is_capsword_start(manipulator) then
			kept[#kept + 1] = manipulator
		end
	end
	deployed.manipulators = kept
	return deployed
end

--- Moves the CapsWord rule right behind the key pairs' rules, which so take
--- their second key first: a pair that deletes acts, and keeps CapsWord on,
--- instead of ending it as Caps Lock alone does. The pair that starts CapsWord
--- does not match while it is on, so it still ends it here.
--- @param rules table Rule list, CapsWord first; changed in place.
--- @param capsword_rule table|nil The deployed CapsWord rule.
--- @param pair_rules table Set of the key pairs' rules.
function M.place_behind_pairs(rules, capsword_rule, pair_rules)
	if capsword_rule == nil then return end
	assert(rules[1] == capsword_rule, "the CapsWord rule must be built first")
	local last_pair = 1
	for index, rule in ipairs(rules) do
		if pair_rules[rule] then last_pair = index end
	end
	table.remove(rules, 1)
	table.insert(rules, last_pair, capsword_rule)
end

return M
