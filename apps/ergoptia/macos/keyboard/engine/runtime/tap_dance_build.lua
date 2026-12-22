--- keyboard/engine/runtime/tap_dance_build.lua

--- ==============================================================================
--- MODULE: Tap-Dance Rules Of A Key (macOS)
--- DESCRIPTION:
--- Reads the tap dance of a key's binding and builds its Karabiner rule: the
--- manipulators of each press, the last one first (tap_dance_rules.lua). Each
--- press is the ordinary tap-hold rule of its own tap and hold, so its modifier
--- variants, markers and layer events are the same.
---
--- FEATURES & RATIONALE:
--- 1. The generator hands its own builders over once (bind): the rule of a press
---    is built by the function that builds a tap-hold's.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")
local Defaults = require("keyboard.engine.runtime.defaults")
local TapDanceRules = require("keyboard.engine.runtime.tap_dance_rules")
local TapDanceFields = require("tap_hold.engine.tap_dance_fields")
local deep_copy = require("core.text.engine.table_util").deep_copy_with_keys

local M = {}
local LOG = "karabiner"
local NONE = { id = "none", label = "None", karabiner_to = {} }

-- The generator's builders (generator.lua hands them to bind).
local G = {}

--- Takes the generator's builders.
--- @param generator table { build_tap_hold_rule, marked_tap, same_output,
---   held_var_name, stands_down = set of manipulators, flag_key_codes = set }.
function M.bind(generator) G = generator end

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

--- What an action presses, never nil.
local function events_of(action) return action.karabiner_to or {} end

--- The holds of a dance as the shared rule compares them: two are the same when
--- they press the same keys, whatever their ids.
local function hold_ids(dance, first_hold)
	local ids = {}
	for count, action in pairs(dance.holds) do
		ids[count] = G.same_output(action.karabiner_to, events_of(first_hold)) and "ordinary" or action.id
	end
	if #events_of(first_hold) > 0 then ids[1] = "ordinary" end
	return ids
end

--- The dance of one key while its rule is built: its actions by press.
local Press = {}
Press.__index = Press

--- @param key_def table Entry from TAP_HOLD_KEYS.
--- @param tap_action table Resolved tap action.
--- @param hold_action table Resolved hold action.
--- @param dance table From M.of.
--- @return table press
local function press_of(key_def, tap_action, hold_action, dance)
	local native = { key_code = key_def.from.key_code }
	-- A modifier key whose only actions are its taps stays that modifier.
	local first_hold = hold_action
	if #events_of(hold_action) == 0 and G.flag_key_codes[native.key_code] then
		first_hold = { id = "none", label = hold_action.label, karabiner_to = { native } }
	end
	local tap_ids = { [1] = tap_action.id }
	for count, action in pairs(dance.taps) do tap_ids[count] = action.id end
	return setmetatable({
		dance = dance, native = native, tap_action = tap_action, first_hold = first_hold,
		at_once = Defaults.tap_dance_at_once_keys[key_def.id] == true,
		early = TapDanceFields.early_taps(Defaults.tap_dance_fields, tap_ids, hold_ids(dance, first_hold)),
	}, Press)
end

--- The tap of a press: its own, or the single tap as many times.
function Press:tap(count)
	if count > 1 and self.dance.taps[count] then return self.dance.taps[count] end
	local single = self.tap_action
	if count == 1 or self.at_once then return single end
	local once = #events_of(single) > 0 and single.karabiner_to or { self.native }
	local events = {}
	for _ = 1, count do
		for _, event in ipairs(once) do events[#events + 1] = deep_copy(event) end
	end
	return { id = single.id, label = single.label, karabiner_to = events, exact_modifiers = single.exact_modifiers }
end

--- The hold of a press.
function Press:hold(count) return count == 1 and self.first_hold or self.dance.holds[count] or NONE end

--- The tap of the press before one whose hold is the key's ordinary one: that
--- tap must not be lost when the hold is taken. Its events, marked as its rule
--- marks them, or nil when nothing is to be run late.
function Press:earlier_tap(count)
	local ordinary = events_of(self.first_hold)
	local hold = events_of(self:hold(count))
	if count == 1 or #hold == 0 or self.at_once or not G.same_output(hold, ordinary) or self.early[count - 1] then
		return nil
	end
	local action = self:tap(count - 1)
	local events = #events_of(action) > 0 and action.karabiner_to or { self.native }
	return G.same_output(events, ordinary) and {} or G.marked_tap(events, true)
end

--- Turns the manipulators of one press into the dance's, appended in order.
--- @param out table The rule's manipulators.
--- @param press table
--- @param count number
--- @param manipulators table The tap-hold rule of this press.
--- @param names table The dance's variables.
--- @param timing table See M.build.
local function add_press(out, press, count, manipulators, names, timing)
	for _, manipulator in ipairs(manipulators) do
		if G.stands_down[manipulator] then
			if count == 1 then out[#out + 1] = manipulator end
		else
			TapDanceRules.press(manipulator, {
				names = names, count = count, term_ms = timing.term_ms, waits = count < press.dance.last,
				has_hold = #events_of(press:hold(count)) > 0, holds_at_term = manipulator.to_if_held_down ~= nil,
				at_once = press.at_once, early = press.early[count] == true,
				earlier_tap = press:earlier_tap(count), first_tap_from_ms = timing.tap_min_ms,
			})
			if manipulator.to_if_alone then
				TapDanceRules.set_tap_timeout(manipulator, count == 1 and timing.first_tap_max_ms or timing.term_ms)
			end
			out[#out + 1] = manipulator
		end
	end
end

--- Builds the rule of a key that has a tap dance.
--- @param key_def table Entry from TAP_HOLD_KEYS.
--- @param tap_action table Resolved tap action.
--- @param hold_action table Resolved hold action.
--- @param dance table From M.of.
--- @param timing table { term_ms, first_tap_max_ms = the key's own tap timeout, tap_min_ms }
--- @param one_shot_key_taps_shift boolean See the generator's build_tap_hold_rule.
--- @return table rule Karabiner rule object.
function M.build(key_def, tap_action, hold_action, dance, timing, one_shot_key_taps_shift)
	local press = press_of(key_def, tap_action, hold_action, dance)
	local names = TapDanceRules.names(G.held_var_name(key_def.from.key_code))
	local manipulators, description = {}, nil
	for count = dance.last, 1, -1 do
		local rule = G.build_tap_hold_rule(key_def, press:tap(count), press:hold(count), nil, nil,
			one_shot_key_taps_shift, { waits = count < dance.last and not press.at_once })
		description = rule.description
		add_press(manipulators, press, count, rule.manipulators, names, timing)
	end
	return { description = description .. string.format(" ×%d", dance.last), manipulators = manipulators }
end

return M
