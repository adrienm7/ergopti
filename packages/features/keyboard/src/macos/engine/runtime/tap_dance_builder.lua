--- keyboard/engine/runtime/tap_dance_builder.lua

--- ==============================================================================
--- MODULE: Tap Dance Builder (Karabiner)
--- DESCRIPTION:
--- Builds the Karabiner rule of a key that has a tap dance out of the ordinary
--- tap-hold rules of its presses, each turned into a counted press by
--- tap_dance_rules.lua, and puts those rules where the dance needs them.
---
--- FEATURES & RATIONALE:
--- 1. Each press is the ordinary tap-hold rule of its own tap and hold, so its
---    modifier variants, markers and layer events are the same.
--- 2. The generator lends what it builds those rules with (its TAP_HOLD_PORTS):
---    this module knows no key and no layer of its own.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local TableUtil = require("core.text.engine.table_util")
local Defaults = require("keyboard.engine.runtime.defaults")
local TapDanceRules = require("keyboard.engine.runtime.tap_dance_rules")
local TapDanceFields = require("tap_hold.engine.tap_dance_fields")

local LOG = "keyboard.engine.runtime.tap_dance_builder"
local NO_ACTION = { id = "none", label = "None", karabiner_to = {} }

M.wait_ms = TapDanceRules.wait_ms





-- ========================================
-- ========================================
-- ======= 1/ Which keys, in order ========
-- ========================================
-- ========================================

--- Moves the tap-dance rules before the other tap-hold rules. A key-down
--- passes the manipulators in rule order, and a dance's pending tap runs as the
--- key-down reaches its own: a tap-hold key ruled before it would type first.
--- @param rules table Rules in order.
--- @param dances table Set of the tap-dance rules.
--- @param tap_holds table Set of every tap-hold rule.
--- @return table ordered
function M.first(rules, dances, tap_holds)
	if next(dances) == nil then return rules end
	local ordered, placed = {}, false
	for _, rule in ipairs(rules) do
		if tap_holds[rule] and not placed then
			placed = true
			for _, dance in ipairs(rules) do
				if dances[dance] then ordered[#ordered + 1] = dance end
			end
		end
		if not dances[rule] then ordered[#ordered + 1] = rule end
	end
	return ordered
end

--- The tap dance a key's binding describes, nil when it has none.
--- @param key_def table Entry from TAP_HOLD_KEYS.
--- @param cfg table The key's binding: { tap, hold, and the fields of shared_file.toml [tap_dance] }.
--- @param action_index table Action id → definition.
--- @return table|nil dance { last = the last press with an action, taps = { [n] = action }, holds = { [n] = action } }
function M.of(key_def, cfg, action_index)
	local fields = Defaults.tap_dance_fields
	local dance = { last = 1, taps = {}, holds = {} }
	for kind, slots in pairs({ taps = fields.taps, holds = fields.holds }) do
		for count, field in pairs(slots) do
			local id = cfg[field]
			if id ~= nil and id ~= "none" then
				local action = action_index[id]
				if action and #(action.karabiner_to or {}) > 0 then
					dance[kind][count] = action
					dance.last = math.max(dance.last, count)
				else
					Logger.warn(LOG, "Unknown tap-dance action '%s' for key '%s' (%s) — this slot is ignored.",
						tostring(id), key_def.id, field)
				end
			end
		end
	end
	return dance.last > 1 and dance or nil
end





-- ====================================
-- ====================================
-- ======= 2/ The rule of a key =======
-- ====================================
-- ====================================

--- The events of an action, none for a slot that has no output.
local function events_of(action)
	return action.karabiner_to or {}
end

--- The hold of the first press: a modifier key whose only actions are its taps
--- stays that modifier.
local function first_hold_of(ports, native, hold)
	if #events_of(hold) > 0 or not ports.flag_keys[native.key_code] then return hold end
	return { id = "none", label = hold.label, karabiner_to = { native } }
end

--- The counts whose tap runs at its release, as the shared rule tells them. Two
--- holds are the same when they press the same keys, whatever their ids.
local function early_counts(ports, dance, tap, first_hold)
	local tap_ids, hold_ids = { [1] = tap.id }, {}
	for count, action in pairs(dance.taps) do tap_ids[count] = action.id end
	for count, action in pairs(dance.holds) do
		hold_ids[count] = ports.same_output(action.karabiner_to, events_of(first_hold)) and "ordinary" or action.id
	end
	if #events_of(first_hold) > 0 then hold_ids[1] = "ordinary" end
	return TapDanceFields.early_taps(Defaults.tap_dance_fields, tap_ids, hold_ids)
end

--- The tap of a press: its own, or the single tap as many times.
local function tap_of(key, count)
	if count > 1 and key.dance.taps[count] then return key.dance.taps[count] end
	if count == 1 or key.at_once then return key.tap end
	local once = #events_of(key.tap) > 0 and key.tap.karabiner_to or { key.native }
	local events = {}
	for _ = 1, count do
		for _, event in ipairs(once) do events[#events + 1] = TableUtil.deep_copy_with_keys(event) end
	end
	return { id = key.tap.id, label = key.tap.label, karabiner_to = events, exact_modifiers = key.tap.exact_modifiers }
end

--- The events the tap of a press types, as its rule marks them.
local function tap_events(ports, key, count)
	local action = tap_of(key, count)
	local events = #events_of(action) > 0 and action.karabiner_to or { key.native }
	if ports.same_output(events, events_of(key.first_hold)) then return {} end
	return ports.marked_tap(events, true)
end

--- One press of the dance as tap_dance_rules.lua takes it, but for what each of
--- its manipulators says of its hold.
local function press_of(ports, key, timing, count, hold)
	local has_hold = #events_of(hold) > 0
	local keeps_earlier_taps = count > 1 and has_hold and not key.at_once and not key.early[count - 1]
		and ports.same_output(hold.karabiner_to, events_of(key.first_hold))
	return { names = key.names, count = count, term_ms = timing.term_ms, waits = count < key.dance.last,
		has_hold = has_hold, at_once = key.at_once, early = key.early[count] == true,
		earlier_tap = keeps_earlier_taps and tap_events(ports, key, count - 1) or nil,
		first_tap_from_ms = Defaults.tap_min_duration_ms }
end

--- Appends the manipulators of one press of the dance.
--- @return string description The press's own rule description.
local function append_press(ports, key, key_def, timing, count, manipulators)
	local hold = count == 1 and key.first_hold or key.dance.holds[count] or NO_ACTION
	local press = press_of(ports, key, timing, count, hold)
	local rule = ports.build_rule(key_def, tap_of(key, count), hold, nil, nil, timing.one_shot_key_taps_shift,
		{ waits = press.waits and not key.at_once })
	for _, manipulator in ipairs(rule.manipulators) do
		local stands_down = ports.stands_down(manipulator)
		if not stands_down then
			press.holds_at_term = manipulator.to_if_held_down ~= nil
			TapDanceRules.press(manipulator, press)
			if manipulator.to_if_alone then
				TapDanceRules.set_tap_timeout(manipulator, count == 1 and timing.first_tap_max_ms or timing.term_ms)
			end
		end
		-- One press alone stands down under another held key: the others add nothing.
		if not stands_down or count == 1 then manipulators[#manipulators + 1] = manipulator end
	end
	return rule.description
end

--- Builds the rule of a key that has a tap dance: the manipulators of each
--- press, the last one first (tap_dance_rules.lua).
--- @param ports table The generator's TAP_HOLD_PORTS.
--- @param key_def table Entry from TAP_HOLD_KEYS.
--- @param dance table From M.of.
--- @param timing table { tap, hold = the resolved actions of the single press, term_ms,
---   first_tap_max_ms = the key's own tap timeout, one_shot_key_taps_shift = see build_tap_hold_rule,
---   own_count = a suffix of the variables, for a dance counted apart (one keyboard's) }
--- @return table rule Karabiner rule object.
function M.build(ports, key_def, dance, timing)
	local native = ports.native_event(key_def.from)
	local first_hold = first_hold_of(ports, native, timing.hold)
	local key = { dance = dance, tap = timing.tap, native = native, first_hold = first_hold,
		at_once = Defaults.tap_dance_at_once_keys[key_def.id] == true,
		early = early_counts(ports, dance, timing.tap, first_hold),
		names = TapDanceRules.names(ports.held_var_name(native.key_code or native.consumer_key_code) .. (timing.own_count or "")) }
	local manipulators, description = {}, nil
	for count = dance.last, 1, -1 do
		description = append_press(ports, key, key_def, timing, count, manipulators)
	end
	return { description = description .. string.format(" ×%d", dance.last), manipulators = manipulators }
end

return M
