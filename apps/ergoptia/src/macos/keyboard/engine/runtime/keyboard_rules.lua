--- keyboard/engine/runtime/keyboard_rules.lua

--- ==============================================================================
--- MODULE: Rules Of One Keyboard (Karabiner)
--- DESCRIPTION:
--- Makes a tap-hold key do something else on the keyboards the user sets apart
--- (tap_hold.toml `[keyboards]`): the generator's own rule for that key, limited
--- to one keyboard with a `device_if` condition, in front of the general one.
---
--- FEATURES & RATIONALE:
--- 1. Karabiner knows the keyboard of each event, which no event tap does: the
---    core posts everything from its one virtual keyboard.
--- 2. The general rule of such a key stands down on that keyboard
---    (`device_unless`): a general tap dance, which must be ruled first, never
---    takes a press of that keyboard.
--- 3. A key combination is common to every keyboard, but its rule consumes what
---    its first key holds. Where a keyboard holds something else there, the
---    combination gets a rule of its own for that keyboard.
--- 4. No keyboard set apart, no rule and no condition: the graph is the one the
---    generator always built.
--- ==============================================================================

local M = {}

local Keyboards = require("tap_hold.engine.keyboards")
local TableUtil = require("core.text.engine.table_util")





-- ======================================
-- ======================================
-- ======= 1/ Naming one keyboard =======
-- ======================================
-- ======================================

--- The Karabiner identifiers of a keyboard.
--- @param id string "<vendor>_<product>" in hexadecimal, or the built-in one.
--- @return table
function M.identifiers(id)
	if id == Keyboards.BUILT_IN then return { is_keyboard = true, is_built_in_keyboard = true } end
	local vendor, product = id:match("^(%x+)_(%x+)$")
	return { is_keyboard = true, vendor_id = tonumber(vendor, 16), product_id = tonumber(product, 16) }
end

--- Adds a condition on the keyboard to every manipulator of a rule, in place.
--- @param rule table
--- @param kind string "device_if" or "device_unless".
--- @param ids table Keyboard ids, any of which matches.
local function condition_on(rule, kind, ids)
	for _, manipulator in ipairs(rule.manipulators) do
		local identifiers = {}
		for index, id in ipairs(ids) do identifiers[index] = M.identifiers(id) end
		manipulator.conditions = manipulator.conditions or {}
		table.insert(manipulator.conditions, 1, { type = kind, identifiers = identifiers })
	end
end





-- =====================================
-- =====================================
-- ======= 2/ Building the rules =======
-- =====================================
-- =====================================

--- The rules of a combination whose keys a keyboard sets apart, rebuilt for what
--- those keys hold there: none when the general ones already say it.
--- @param build table One of the generator's combo_builds.
--- @param own table Key code -> true for the keys set apart.
--- @param held table Key code -> held state on this keyboard.
--- @return table rules
local function combination_rules(ports, build, own, held)
	local pair = build.combo_def.from and build.combo_def.from.simultaneous or {}
	local first, second = pair[1] and pair[1].key_code, pair[2] and pair[2].key_code
	if #build.rules == 0 or not (own[first] or own[second]) then return {} end
	local rules = ports.build_combination(build, held[first], held)
	return TableUtil.deep_equal(rules, build.rules) and {} or rules
end

--- Builds the rules of every keyboard set apart, and makes the general rules of
--- the same keys stand down there.
--- @param keyboards table|nil Keyboard id -> { key id -> binding }
---   (tap_hold/engine/keyboards_apart.lua).
--- @param key_defs table tap_hold_keys.json.
--- @param general table { rules = key id -> the general rule, held = key code ->
---   held state, combinations = the generator's combo_builds }.
--- @param ports table { build_key(key_def, binding, rank) -> { rule, dance, held },
---   build_combination(build, first_held, held) -> rules }.
--- @return table keys Array of { rule, key_id, dance, timeout_ms, wait_ms }.
--- @return table combinations Array of { rule, before = the general rule it goes in front of }.
function M.build(keyboards, key_defs, general, ports)
	local keys, combinations, apart_on = {}, {}, {}
	for rank, id in ipairs(TableUtil.sorted_keys(keyboards or {})) do
		local own, held = {}, {}
		for code, state in pairs(general.held) do held[code] = state end
		for _, key_def in ipairs(key_defs) do
			local binding = keyboards[id][key_def.id]
			if binding then
				local built = ports.build_key(key_def, binding, rank)
				built.rule.description = built.rule.description .. " [" .. id .. "]"
				condition_on(built.rule, "device_if", { id })
				keys[#keys + 1] = { rule = built.rule, key_id = key_def.id, dance = built.dance,
					timeout_ms = built.timeout_ms, wait_ms = built.wait_ms }
				own[key_def.from.key_code], held[key_def.from.key_code] = true, built.held
				apart_on[key_def.id] = apart_on[key_def.id] or {}
				table.insert(apart_on[key_def.id], id)
			end
		end
		for _, build in ipairs(general.combinations) do
			for _, rule in ipairs(combination_rules(ports, build, own, held)) do
				rule.description = rule.description .. " [" .. id .. "]"
				condition_on(rule, "device_if", { id })
				combinations[#combinations + 1] = { rule = rule, before = build.rules[1] }
			end
		end
	end
	for key_id, ids in pairs(apart_on) do condition_on(general.rules[key_id], "device_unless", ids) end
	return keys, combinations
end





-- ===============================
-- ===============================
-- ======= 3/ Placing them =======
-- ===============================
-- ===============================

--- Puts each combination of one keyboard in front of the general one.
--- @param rules table Every rule of the build.
--- @param combinations table From M.build.
--- @return table ordered
function M.place_combinations(rules, combinations)
	if #combinations == 0 then return rules end
	local ordered = {}
	for _, rule in ipairs(rules) do
		for _, entry in ipairs(combinations) do
			if entry.before == rule then ordered[#ordered + 1] = entry.rule end
		end
		ordered[#ordered + 1] = rule
	end
	return ordered
end

--- Puts the keys of one keyboard in front of every general tap-hold rule. The
--- generator then moves every dance, theirs and the general ones, in front of
--- them all (TapDanceBuilder.first): the tap a dance keeps waiting runs before
--- the same key types on the other keyboard.
--- @param rules table Every rule of the build.
--- @param keys table From M.build.
--- @param tap_holds table Set of the general tap-hold rules.
--- @return table ordered
function M.place_keys(rules, keys, tap_holds)
	if #keys == 0 then return rules end
	local ordered, placed = {}, false
	for _, rule in ipairs(rules) do
		if tap_holds[rule] and not placed then
			placed = true
			for _, key in ipairs(keys) do ordered[#ordered + 1] = key.rule end
		end
		ordered[#ordered + 1] = rule
	end
	return ordered
end

return M
