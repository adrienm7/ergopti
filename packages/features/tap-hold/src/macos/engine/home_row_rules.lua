--- tap_hold/engine/home_row_rules.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers (Karabiner rules)
--- DESCRIPTION:
--- Says the shared home row machine (common/tap_hold/engine/home_row.lua) in
--- Karabiner rules, so the letters are decided before any application or event
--- tap sees them, in a password field too. tests/unit/keyboard/engine/generator/
--- test_home_row_rules.lua replays the shared corpus through them.
---
--- FEATURES & RATIONALE:
--- 1. A letter that waits sends nothing: its rule only sets variables. The key
---    struck under it waits as well (section 3), and the first of the two to come
---    up decides: a key's own to_after_key_up is what Karabiner sees of the order
---    of the releases.
--- 2. Any key-down ends Karabiner's held-down timer, and only the last event of a
---    list stays down. A real modifier is therefore pressed by a key held alone or
---    by the last of several; after a nested shortcut the modifier is a number the
---    rules of the other keys read, until its key comes up. A click in between is
---    not modified: the corpus names what differs.
--- 3. An unfiltered list reads its conditions before it posts anything, so an
---    event never sees what an earlier one of its list set.
--- ==============================================================================

local Events = require("tap_hold.engine.home_row_events")
local Waiting = require("tap_hold.engine.home_row_waiting")
local TableUtil = require("core.text.engine.table_util")
local Timings = require("core.timing.engine.timings")

local M = {}

local PENDING, none_holds = Waiting.PENDING, Waiting.none_holds
local type_waiting, decided, released = Waiting.type_waiting, Waiting.decided, Waiting.released

local set, add, set_instant, copy_of = Events.set, Events.add, Events.set_instant, Events.copy_of
local is, is_not, any_of, past, before = Events.is, Events.is_not, Events.any_of, Events.past, Events.before
local when, extend, names_of, chords = Events.when, Events.extend, Events.names_of, Events.chords

-- The hand that waits or holds, as its variable says it.
local HAND_NUMBER = { left = 1, right = 2 }





-- ========================================
-- ========================================
-- ======= 1/ The keys struck under =======
-- ========================================
-- ========================================

local function basic(code, modifiers, conditions)
	return { type = "basic", from = { key_code = code, modifiers = modifiers }, conditions = conditions }
end

--- Whether the hand that waits or holds is not the key's own.
local function not_its_hand(ctx, key)
	if not ctx.opposite_hand or key.hand == nil then return nil end
	return is_not("hand", HAND_NUMBER[key.hand])
end

--- The letters a key may be struck under: those of the other hand, or any.
local function letters_over(ctx, key)
	if ctx.opposite_hand and key.hand then return ctx.home[key.hand == "left" and "right" or "left"] end
	local letters = {}
	for _, hand in ipairs({ "left", "right" }) do
		for _, letter in ipairs(ctx.home[hand]) do letters[#letters + 1] = letter end
	end
	return letters
end

--- A key struck while a letter waits under a modifier: the letter is no longer
--- pending. When that modifier is already let go, the letters are typing, and go
--- out with this key.
local function end_pending(ctx, key, events)
	for _, hand in ipairs({ "left", "right" }) do
		for _, letter in ipairs(ctx.home[hand]) do
			events[#events + 1] = when(set("held", 1), is("held", PENDING), is("held_by_" .. letter.code, 1))
		end
	end
	local let_go = { is("held", PENDING), table.unpack(none_holds(ctx)) }
	local keys = letters_over(ctx, key)
	extend(events, type_waiting(keys), table.unpack(let_go))
	extend(events, decided(keys, true), table.unpack(let_go))
	extend(events, { set("under", 0), set("chord", 0), set("alone", 0), set_instant("typing_until", ctx.prior_idle_ms),
		set("held", 0), set("real", 0), { key_code = key.code } }, table.unpack(let_go))
end

--- A key struck while a letter of the other hand waits: it waits too. Released
--- first, or past the delay, it is a shortcut; another key-down makes it typing.
---
--- When the letter comes up first, its release leaves the combination empty and this
--- key, still down, types itself at its own.
local function withheld(ctx, key)
	local keys, own, base = letters_over(ctx, key), is("under", key.index), key.index * (Events.COMBINATIONS + 1)
	local manipulator = basic(key.code, { optional = { "any" } },
		{ any_of("waiting"), is("under", 0), not_its_hand(ctx, key) })
	-- Without the opposite hand rule, a home row key of the waiting hand joins it
	-- (waiting), so the third and fourth finger of a hand still name modifiers.
	if not ctx.opposite_hand and key.bit then
		table.insert(manipulator.conditions, is_not("hand", HAND_NUMBER[key.hand]))
	end
	manipulator.to = { set("under", key.index), copy_of("chord", "wanted", "nested", base), copy_of("alone", "wanted", "nested") }
	if not ctx.opposite_hand then end_pending(ctx, key, manipulator.to) end
	local function shortcut()
		local events = chords(key.code, "chord", base)
		events[#events + 1] = when({ key_code = key.code }, own, is("chord", 0))
		events[#events + 1] = when(copy_of("nested", "alone"), own)
		extend(events, decided(keys, false, own))
		return extend(events, { set("under", 0), set("chord", 0) }, own)
	end
	local typing = type_waiting(keys)
	typing[#typing + 1] = when({ key_code = key.code }, own)
	extend(typing, decided(keys, true, own))
	extend(typing, { set("under", 0), set("chord", 0), set_instant("typing_until", ctx.prior_idle_ms) }, own)
	manipulator.to_after_key_up = shortcut()
	manipulator.to_delayed_action = { to_if_invoked = shortcut(), to_if_canceled = typing }
	manipulator.parameters = { ["basic.to_delayed_action_delay_milliseconds"] = ctx.hold_ms }
	return manipulator
end

--- A key struck under a combination no real modifier holds: a shortcut's that is
--- not over, or the armed one-shots, which it spends.
local function under_number(ctx, key)
	local manipulator = basic(key.code, { optional = { "any" } },
		{ is_not("nested", 0), is("waiting", 0), is("under", 0), not_its_hand(ctx, key) })
	manipulator.to = ctx.disarm(is("armed", 1))
	extend(manipulator.to, chords(key.code, "nested", 0))
	return manipulator
end

--- A key struck under a real modifier of the other hand: its letter is used.
local function under_modifier(ctx, key)
	local manipulator = basic(key.code, { optional = { "any" } }, { is("held", 1), is("waiting", 0), not_its_hand(ctx, key) })
	manipulator.to = { set("count", 0) }
	for _, letter in ipairs(letters_over(ctx, key)) do
		manipulator.to[#manipulator.to + 1] = set("rank_" .. letter.code, 0)
	end
	manipulator.to[#manipulator.to + 1] = { key_code = key.code }
	return manipulator
end

--- A key of the hand that waits or holds: both are letters, and the modifier is
--- not for it.
local function same_hand(ctx, key)
	local keys = ctx.home[key.hand]
	local manipulator = basic(key.code, { mandatory = { "any" } },
		{ any_of("waiting", "nested", "held"), is("hand", HAND_NUMBER[key.hand]), is("under", 0) })
	manipulator.to = type_waiting(keys)
	extend(manipulator.to, decided(keys, true))
	extend(manipulator.to, { set("nested", 0), set_instant("typing_until", ctx.prior_idle_ms), { key_code = key.code } })
	return manipulator
end





-- ===============================
-- ===============================
-- ======= 2/ The home row =======
-- ===============================
-- ===============================

--- A home row key that waits. `joins` is a second one of a hand already waiting or
--- holding; the first one must not be in the flow of typing.
local function waiting(ctx, key, joins)
	local hand, keys = key.hand, ctx.home[key.hand]
	local manipulator
	if joins then
		manipulator = basic(key.code, { mandatory = { "any" } },
			{ any_of("waiting", "nested", "held"), is("hand", HAND_NUMBER[hand]), is("under", 0) })
	else
		manipulator = basic(key.code, { optional = { "caps_lock" } },
			{ ctx.no_layer(), is("test_field", 0), past("typing_until"), past("again_until_" .. key.code) })
	end
	manipulator.to = { add("count", 1), add("waiting", 1), add("wanted", key.bit),
		copy_of("rank_" .. key.code, "count"), set("down_" .. key.code, 1),
		copy_of("alone", "wanted", "nested", "real"), set_instant("lone_until_" .. key.code, ctx.lone_tap_ms) }
	if joins and not ctx.opposite_hand then
		table.insert(manipulator.to, when(set("held", PENDING), is("held", 1), is("waiting", 0)))
		table.insert(manipulator.to, when(set("held", 1), is("held", PENDING), is_not("waiting", 0)))
	end
	local parameters = { ["basic.to_if_held_down_threshold_milliseconds"] = ctx.hold_ms,
		["basic.to_if_alone_timeout_milliseconds"] = math.max(ctx.lone_tap_ms, ctx.hold_ms) }
	if not joins then
		table.insert(manipulator.to, 1, set("count", 0))
		table.insert(manipulator.to, 1, set("hand", HAND_NUMBER[hand]))
		-- A key no rule here takes (a real modifier, Caps Lock) is not held back: the
		-- letter goes out before it. The rules above this one have run by then.
		local alone, idle = is("waiting", 1), is("under", 0)
		local typed = { when({ key_code = key.code }, alone, idle), when(set_instant("typing_until", ctx.prior_idle_ms), alone, idle) }
		extend(typed, decided(keys, true, alone, idle))
		manipulator.to_delayed_action = { to_if_canceled = typed }
		parameters["basic.to_delayed_action_delay_milliseconds"] = ctx.hold_ms
	end
	-- Alone past the delay: a real modifier, with the hand's others.
	local is_waiting = is_not("waiting", 0)
	manipulator.to_if_held_down = extend({}, { set("held", 1), set("held_by_" .. key.code, 1),
		copy_of("real", "alone"),
		set("waiting", 0), set("wanted", 0), set("nested", 0) }, is_waiting)
	for combination = 1, Events.COMBINATIONS do
		local names = names_of(combination)
		manipulator.to_if_held_down[#manipulator.to_if_held_down + 1] = when(
			{ key_code = table.remove(names), modifiers = names }, is_waiting, is("alone", combination))
	end
	-- A slow press is still its letter.
	local held = is("held_by_" .. key.code, 1)
	manipulator.to_if_alone = type_waiting(keys, held)
	extend(manipulator.to_if_alone, decided(keys, true, held))
	extend(manipulator.to_if_alone, { set_instant("typing_until", ctx.prior_idle_ms) }, held)
	manipulator.to_after_key_up = released(ctx, key)
	table.insert(manipulator.to_after_key_up, set_instant("again_until_" .. key.code, ctx.quick_tap_ms))
	manipulator.parameters = parameters
	return manipulator
end

--- A home row key in the flow of typing: its letter, at its key-down.
local function flowing(ctx, key, name)
	local manipulator = basic(key.code, { optional = { "caps_lock" } }, { ctx.no_layer(), before(name) })
	manipulator.to = { set_instant("typing_until", ctx.prior_idle_ms), { key_code = key.code } }
	manipulator.to_after_key_up = { set_instant("again_until_" .. key.code, ctx.quick_tap_ms) }
	return manipulator
end





-- ================================
-- ================================
-- ======= 3/ The one-shots =======
-- ================================
-- ================================

--- Forgets the armed one-shots, which wait as a number no hand holds. Which ones
--- they were means nothing while none is armed: the next one-shot forgets it.
local function disarm(...)
	return extend({}, { set("nested", 0), set("armed", 0) }, ...)
end

--- A home row key while a layer is held: its modifier while it is down, armed for
--- the next key when nothing used it, disarmed by a second tap.
local function one_shot(ctx, key)
	local armed, any = "armed_" .. key.modifier, is("armed", 1)
	local manipulator = basic(key.code, { optional = { "any" } }, { ctx.layer() })
	manipulator.to = {
		set("cancels", 0),
		when(set("cancels", 1), is(armed, 1), any),
		-- A roll across the layer may have forgotten the number: below zero, it would
		-- take the next letters.
		when(add("nested", -key.bit), is(armed, 1), any, is_not("nested", 0)),
		when(set(armed, 0), is(armed, 1)),
		{ key_code = key.modifier_key },
	}
	for _, modifier in ipairs(Events.MODIFIERS) do
		if modifier.id ~= key.modifier then
			table.insert(manipulator.to, 1, when(set("armed_" .. modifier.id, 0), is("armed", 0)))
		end
	end
	manipulator.to_if_alone = extend({}, { add("nested", key.bit), set(armed, 1), set("armed", 1), set("hand", 0) }, is("cancels", 0))
	-- A one-shot has no delay: Karabiner's own limit on a lone press must not be one.
	manipulator.parameters = { ["basic.to_if_alone_timeout_milliseconds"] = Timings.ms("tap_hold", "karabiner_unlimited_ms") }
	return manipulator
end

local function escape(ctx)
	local manipulator = basic(ctx.escape, { optional = { "caps_lock" } }, { is("armed", 1), is_not("nested", 0) })
	manipulator.to = disarm()
	return manipulator
end





-- ============================
-- ============================
-- ======= 4/ The rules =======
-- ============================
-- ============================

--- The keys, with what each is to the home row.
local function context(settings, layer_variable)
	local ctx = { keys = {}, home = { left = {}, right = {} }, by_code = {} }
	for _, name in ipairs({ "hold_ms", "prior_idle_ms", "quick_tap_ms", "lone_tap_ms", "opposite_hand", "escape" }) do
		ctx[name] = settings[name]
	end
	local by_id = {}
	for _, modifier in ipairs(Events.MODIFIERS) do by_id[modifier.id] = modifier end
	for index, code in ipairs(TableUtil.sorted_keys(settings.codes)) do
		local modifier = by_id[settings.keys[code] or ""]
		local key = { code = code, index = index, hand = settings.hands[code], flows = settings.flow[code] == true,
			one_shot = settings.one_shot[code] == true }
		if modifier then
			key.modifier, key.bit, key.modifier_key = modifier.id, modifier.bit, modifier.key
			table.insert(ctx.home[assert(key.hand, code .. " has no hand")], key)
		end
		ctx.keys[index] = key
	end
	function ctx.layer() return { type = "variable_if", name = layer_variable, value = 1 } end
	function ctx.no_layer() return { type = "variable_unless", name = layer_variable, value = 1 } end
	return ctx
end

local function rule_of(description, manipulators)
	if #manipulators == 0 then return nil end
	return { description = description, manipulators = manipulators }
end

--- The manipulators of the keys struck under a letter, in the order that decides:
--- what waits, then what a number holds, then what a real modifier holds.
local function struck_under(ctx)
	local groups = { withheld = {}, numbers = {}, joins = {}, same = {}, real = {} }
	for _, key in ipairs(ctx.keys) do
		if key.bit then table.insert(groups.joins, waiting(ctx, key, true))
		elseif key.hand and ctx.opposite_hand then table.insert(groups.same, same_hand(ctx, key)) end
		table.insert(groups.withheld, withheld(ctx, key))
		table.insert(groups.numbers, under_number(ctx, key))
		table.insert(groups.real, under_modifier(ctx, key))
	end
	local all = {}
	for _, name in ipairs({ "withheld", "numbers", "joins", "same", "real" }) do
		for _, manipulator in ipairs(groups[name]) do all[#all + 1] = manipulator end
	end
	return all
end

--- Builds the rules of the home row.
--- @param settings table home_row_settings.machine's, its keys in Karabiner key
---   codes, plus `codes`, a set of every key code that may be struck under one.
--- @param layer_variable string The variable the held layer sets to 1.
--- @return table rules { on_layer = rule|nil, before the layer's own;
---   keys = rule|nil, before the general tap-holds; typing = rule|nil, after every
---   other rule: the letters nothing else takes, which say the user is typing }
function M.build(settings, layer_variable)
	local ctx = context(settings, layer_variable)
	local on_layer, keys, typing = {}, {}, {}
	local arms = next(settings.one_shot) ~= nil
	ctx.disarm = arms and disarm or function() return {} end
	if arms then
		on_layer[1] = escape(ctx)
		for _, key in ipairs(ctx.keys) do
			if key.one_shot and key.bit then on_layer[#on_layer + 1] = one_shot(ctx, key) end
		end
		if not settings.tap_hold then
			for _, key in ipairs(ctx.keys) do keys[#keys + 1] = under_number(ctx, key) end
		end
	end
	if settings.tap_hold then
		for _, manipulator in ipairs(struck_under(ctx)) do keys[#keys + 1] = manipulator end
		for _, key in ipairs(ctx.keys) do
			if key.bit then
				keys[#keys + 1] = flowing(ctx, key, "typing_until")
				keys[#keys + 1] = flowing(ctx, key, "again_until_" .. key.code)
				keys[#keys + 1] = waiting(ctx, key, false)
			elseif key.flows then
				local manipulator = basic(key.code, { optional = { "any" } }, nil)
				manipulator.to = { set_instant("typing_until", ctx.prior_idle_ms), { key_code = key.code } }
				typing[#typing + 1] = manipulator
			end
		end
	end
	return { on_layer = rule_of("Home row: one-shot modifiers on the layer", on_layer),
		keys = rule_of("Home row: modifiers", keys), typing = rule_of("Home row: typing", typing) }
end

--- Puts the rules of the home row among the others, and has the tap-hold keys of
--- the text (Space, Enter, Backspace) say that the user is typing.
--- @param rules table Every rule of the build.
--- @param built table M.build's.
--- @param settings table What M.build was given.
--- @param among table { layer = rule|nil, tap_holds = set of rules, dances = set of
---   rules, apart = the keys keyboards set apart, which come first on their
---   keyboard, owned = the set of rules the Tap-Holds switch owns, completed }
--- @return table ordered
function M.place(rules, built, settings, among)
	local apart = {}
	for _, key in ipairs(among.apart) do apart[key.rule] = true end
	local ordered, placed = {}, false
	local function put(rule)
		if rule == nil then return end
		ordered[#ordered + 1], among.owned[rule] = rule, true
	end
	-- A navigation layer that binds nothing has no rule: the one-shots then come
	-- before the first tap-hold key, which that rule would precede.
	local layer_keys = built.on_layer
	local function put_layer_keys()
		put(layer_keys)
		layer_keys = nil
	end
	for _, rule in ipairs(rules) do
		if rule == among.layer or (among.layer == nil and among.tap_holds[rule]) then put_layer_keys() end
		if among.tap_holds[rule] and not among.dances[rule] and not apart[rule] then
			if not placed then put(built.keys) end
			placed = true
			for _, manipulator in ipairs(rule.manipulators or {}) do
				if manipulator.to and settings.flow[manipulator.from.key_code] then
					table.insert(manipulator.to, 1, set_instant("typing_until", settings.prior_idle_ms))
				end
			end
		end
		ordered[#ordered + 1] = rule
	end
	put_layer_keys()
	if not placed then put(built.keys) end
	put(built.typing)
	return ordered
end

return M
