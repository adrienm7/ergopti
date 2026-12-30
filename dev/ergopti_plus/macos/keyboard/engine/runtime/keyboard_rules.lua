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

--- An action that runs once a press. Karabiner keeps the last key of a list down,
--- and macOS repeats it: a copy held on a pad would copy over and over. A tap that
--- is one bare key (Backspace) repeats as that key.
--- @param action table
--- @return table
function M.once(action)
	local events = action.karabiner_to or {}
	local last = events[#events]
	if last == nil or last.key_code == nil and last.consumer_key_code == nil or #events == 1 and not last.modifiers then return action end
	local copy = {}
	for field, value in pairs(action) do copy[field] = value end
	copy.karabiner_to = TableUtil.deep_copy_with_keys(events)
	copy.karabiner_to[#events]["repeat"] = false
	return copy
end

--- What a key set apart is built with: the generator's own context, where the
--- shared actions Karabiner has no keys for are relayed (relayed_actions.lua).
--- @param key_ctx table The general keys' context.
--- @return table
function M.context(key_ctx)
	return setmetatable({ action_index = require("keyboard.engine.runtime.relayed_actions").complete(key_ctx.action_index) },
		{ __index = key_ctx })
end

--- The catalogue's keys, then the ones a keyboard adds.
local function all_definitions(key_defs, added)
	local all = {}
	for _, key_def in ipairs(key_defs) do all[#all + 1] = key_def end
	for _, key_def in ipairs(added) do all[#all + 1] = key_def end
	return all
end

-- What Karabiner calls a chord's modifiers, either side.
local CHORD_MODIFIERS = { { "ctrl", "control" }, { "alt", "option" }, { "shift", "shift" }, { "super", "command" } }

--- The rule of one chord: it takes its modifiers, so the action types without them.
--- @return table rule
local function chord_rule(ports, chord)
	local mandatory, action = {}, M.once(ports.action(chord.tap, chord.name))
	for _, names in ipairs(CHORD_MODIFIERS) do
		if chord.mods[names[1]] then mandatory[#mandatory + 1] = names[2] end
	end
	local name = chord.from.key_code or chord.from.consumer_key_code
	local to, after = { ports.ledger(name, false) }, { ports.ledger(name, true) }
	for _, event in ipairs(ports.marked_tap(action.karabiner_to or {}, true)) do to[#to + 1] = event end
	for _, event in ipairs(action.karabiner_to_after_key_up or {}) do after[#after + 1] = event end
	return { description = chord.name .. ": " .. tostring(action.label), manipulators = { { type = "basic",
		from = { key_code = chord.from.key_code, consumer_key_code = chord.from.consumer_key_code,
			modifiers = { mandatory = mandatory, optional = { "caps_lock" } } },
		to = to, to_after_key_up = after } } }
end

--- Builds the rules of every keyboard set apart, and makes the general rules of
--- the same keys stand down there.
--- @param keyboards table|nil Keyboard id -> { keys, definitions, chords }
---   (tap_hold/engine/keyboards_apart.lua).
--- @param key_defs table tap_hold_keys.json.
--- @param general table { rules = key id -> the general rule, held = key code ->
---   held state, combinations = the generator's combo_builds }.
--- @param ports table { build_key(key_def, binding, rank) -> { rule, dance, held },
---   build_combination(build, first_held, held) -> rules, action(id), marked_tap(events),
---   ledger(key_code, release) -> event }.
--- @return table keys Array of { rule, key_id, dance, timeout_ms, wait_ms, chord, first }.
--- @return table combinations Array of { rule, before = the general rule it goes in front of }.
function M.build(keyboards, key_defs, general, ports)
	local keys, combinations, apart_on = {}, {}, {}
	for rank, id in ipairs(TableUtil.sorted_keys(keyboards or {})) do
		local own, held = {}, {}
		for code, state in pairs(general.held) do held[code] = state end
		for _, chord in ipairs(keyboards[id].chords) do
			local rule = chord_rule(ports, chord)
			rule.description = rule.description .. " [" .. id .. "]"
			condition_on(rule, "device_if", { id })
			keys[#keys + 1] = { rule = rule, chord = true, first = chord.key_id ~= nil }
		end
		for _, key_def in ipairs(all_definitions(key_defs, keyboards[id].definitions)) do
			local binding = keyboards[id].keys[key_def.id]
			if binding then
				local built = ports.build_key(key_def, binding, rank)
				built.rule.description = built.rule.description .. " [" .. id .. "]"
				condition_on(built.rule, "device_if", { id })
				keys[#keys + 1] = { rule = built.rule, key_id = key_def.id, dance = built.dance,
					timeout_ms = built.timeout_ms, wait_ms = built.wait_ms }
				if general.rules[key_def.id] then
					own[key_def.from.key_code], held[key_def.from.key_code] = true, built.held
					apart_on[key_def.id] = apart_on[key_def.id] or {}
					table.insert(apart_on[key_def.id], id)
				end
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

--- Puts the chords that end with a tap-hold key in front of every rule: a dance of
--- that key, ruled first, would take the press.
--- @param rules table Every rule of the build.
--- @param keys table From M.build.
--- @return table ordered
function M.chords_first(rules, keys)
	local first, ordered = {}, {}
	for _, key in ipairs(keys) do
		if key.first then first[key.rule], ordered[#ordered + 1] = true, key.rule end
	end
	if #ordered == 0 then return rules end
	for _, rule in ipairs(rules) do
		if not first[rule] then ordered[#ordered + 1] = rule end
	end
	return ordered
end

return M
