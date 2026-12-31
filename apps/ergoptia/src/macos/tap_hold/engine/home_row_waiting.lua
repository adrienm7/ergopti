--- tap_hold/engine/home_row_waiting.lua

--- ==============================================================================
--- MODULE: Home Row Letters That Wait (Karabiner rules)
--- DESCRIPTION:
--- The variables of the letters a hand holds back, and what a home row key's
--- release does with them. home_row_rules builds the manipulators around them.
--- ==============================================================================

local Events = require("tap_hold.engine.home_row_events")
local TableUtil = require("core.text.engine.table_util")

local M = {}

local set, add = Events.set, Events.add
local set_instant = Events.set_instant
local is, is_not, any_of = Events.is, Events.is_not, Events.any_of
local when, extend, names_of = Events.when, Events.extend, Events.names_of

-- The order of the letters left to type is kept for this many. A hand has four
-- home row keys, so the one past them is the last and needs no rank of its own.
local ORDERED_LETTERS = 3





-- =============================
-- =============================
-- ======= 1/ What waits =======
-- =============================
-- =============================

-- One hand waits or holds at a time, `hand`: the letters of the other are the keys
-- struck under it. Of that hand, `waiting` is how many letters wait and
-- `wanted` their combination; `nested` the combination a shortcut settled, with
-- no modifier pressed; `held` whether a real modifier is down. A letter's `rank`
-- is its place among those neither typed nor used, `count` the last one given,
-- and `down` whether its key is down as a modifier or waits to be.
--
-- Without the opposite hand rule, `held` is PENDING while one letter of the hand
-- waits under its modifier and nothing else was struck: the modifier let go first
-- still modifies it.
local PENDING = 2

--- Conditions on every home row key: none of them holds a modifier.
local function none_holds(ctx)
	local conditions = {}
	for _, hand in ipairs({ "left", "right" }) do
		for _, letter in ipairs(ctx.home[hand]) do conditions[#conditions + 1] = is("held_by_" .. letter.code, 0) end
	end
	return conditions
end

--- Types the letters of a hand not typed yet, in the order they were struck.
local function type_waiting(keys, ...)
	local events = {}
	for rank = 1, ORDERED_LETTERS + 1 do
		for _, key in ipairs(keys) do
			local name = "rank_" .. key.code
			local own = rank <= ORDERED_LETTERS and is(name, rank)
				or Events.compare(name, ">=", rank)
			events[#events + 1] = when({ key_code = key.code }, own, ...)
		end
	end
	return events
end

--- The letters of a hand have all been decided: typed, their keys are no modifiers
--- any more; used, they still are.
local function decided(keys, typed, ...)
	local events = { set("waiting", 0), set("wanted", 0), set("count", 0) }
	for _, key in ipairs(keys) do
		events[#events + 1] = set("rank_" .. key.code, 0)
		if typed then events[#events + 1] = set("down_" .. key.code, 0) end
	end
	return extend({}, events, ...)
end





-- ==============================
-- ==============================
-- ======= 2/ The release =======
-- ==============================
-- ==============================

--- Without the opposite hand rule, a home row key released under another of its
--- hand was that one's shortcut key.
local function shortcut_of_the_hand(key)
	local events, second = {}, { is_not("rank_" .. key.code, 0), is_not("rank_" .. key.code, 1) }
	for combination = 1, Events.COMBINATIONS do
		local rest = combination - key.bit
		if rest > 0 and math.floor(combination / key.bit) % 2 == 1 then
			local holds = is("wanted", combination)
			events[#events + 1] = when({ key_code = key.code, modifiers = names_of(rest) }, holds, second[1], second[2],
				is_not("held", 1))
			events[#events + 1] = when(set("nested", rest), holds, second[1], second[2])
		end
	end
	return events
end

--- Without the opposite hand rule, a key of the hand struck under its modifier
--- already down is that modifier's shortcut, as are the letters still waiting
--- before it. The modifiers are named: the rule that took the key lifted them.
local function shortcut_of_the_held(key)
	local events = {}
	local function has(set_of, bit) return math.floor(set_of / bit) % 2 == 1 end
	for wanted = 1, Events.COMBINATIONS do
		for real = 1, Events.COMBINATIONS do
			if has(wanted, key.bit) and not has(real, key.bit) then
				local modifiers = wanted - key.bit
				for _, modifier in ipairs(Events.MODIFIERS) do
					if has(real, modifier.bit) and not has(modifiers, modifier.bit) then modifiers = modifiers + modifier.bit end
				end
				local conditions = { is_not("held", 0), is("real", real), is("wanted", wanted), is_not("rank_" .. key.code, 0) }
				-- The oldest of several letters released first is a roll, typed as before.
				if wanted ~= key.bit then conditions[#conditions + 1] = is_not("rank_" .. key.code, 1) end
				events[#events + 1] = when({ key_code = key.code, modifiers = names_of(modifiers) },
					table.unpack(conditions))
			end
		end
	end
	return events
end

--- Adds the events of a key's release that decide its letters. The release of a
--- modifier whose letter is pending decides nothing: the letter's own does.
local function decides(ctx, key, events, added, ...)
	if ctx.opposite_hand then return extend(events, added, ...) end
	local other = TableUtil.deep_copy(added)
	extend(events, added, is_not("held", PENDING), ...)
	return extend(events, other, is("held", PENDING), is("held_by_" .. key.code, 0), ...)
end

--- The sum of what the other keys of the hand hold: zero when none is a modifier.
local function held_by_others(ctx, key)
	local names = {}
	for _, other in ipairs(ctx.home[key.hand]) do
		if other ~= key then names[#names + 1] = Events.name("held_by_" .. other.code) end
	end
	return #names > 0 and table.concat(names, " + ") or "0"
end

--- A letter let go within the lone tap time while a later one of its hand holds
--- the modifiers, used by nothing: the hand was rolling, and all its letters are to
--- be typed. The modifiers stay down until the last one that holds comes up, so its
--- release types them, in the order struck.
local function rolled(ctx, key, events, others)
	local keys, name = ctx.home[key.hand], Events.name
	-- « The hand rolled, no other key holds, and nothing struck since waits but one
	-- letter pending under this modifier », in one condition: the rules are many, and
	-- each event carries its own. With others waiting, released types them all.
	local last = { type = "expression_if", expression = string.format("%s + %s >= %s + %s + 2",
		name("rolled"), name("held"), others, name("waiting")) }
	extend(events, type_waiting(keys), last)
	if ctx.opposite_hand then
		-- Nothing waits then: only what the roll left of its other letters goes.
		for _, other in ipairs(keys) do
			if other ~= key then extend(events, { set("rank_" .. other.code, 0), set("down_" .. other.code, 0) }, last) end
		end
	else
		extend(events, decided(keys, true), last)
		extend(events, { set("held", 0), set("real", 0) }, last)
	end
	events[#events + 1] = when(set("nested", 0), last, is("armed", 0))
	events[#events + 1] = when(set("rolled", 0),
		{ type = "expression_if", expression = string.format("%s >= %s + 1", name("held_by_" .. key.code), others) })
	events[#events + 1] = when(set("rolled", 1), is_not("rank_" .. key.code, 0), is("waiting", 0), is("held", 1),
		{ type = "expression_if", expression = others .. " >= 1" }, Events.before("lone_until_" .. key.code))
end

--- With no other home row key down, of either hand, nothing waits or holds any
--- more: what a hand left behind goes, or it would modify the next letter struck,
--- or be typed late.
local function all_up(ctx, key, events)
	local names, left = {}, { set("held", 0), set("real", 0), set("alone", 0) }
	for _, hand in ipairs({ "left", "right" }) do
		for _, letter in ipairs(ctx.home[hand]) do
			left[#left + 1] = set("rank_" .. letter.code, 0)
			if letter ~= key then
				names[#names + 1] = Events.name("down_" .. letter.code)
				names[#names + 1] = Events.name("held_by_" .. letter.code)
			end
		end
	end
	extend(events, left, { type = "expression_if", expression = "0 >= " .. table.concat(names, " + ") })
end

--- What a home row key's release does, whatever became of it.
local function released(ctx, key)
	local hand, keys = key.hand, ctx.home[key.hand]
	local events = {}
	-- Still undecided: it is a letter, and so is all that waits with it.
	local undecided = { is_not("rank_" .. key.code, 0), is_not("waiting", 0) }
	if ctx.opposite_hand then
		extend(events, type_waiting(keys), undecided[1], undecided[2])
	else
		extend(events, shortcut_of_the_hand(key), undecided[2])
		extend(events, shortcut_of_the_held(key), undecided[2])
		undecided[3] = Events.compare("rank_" .. key.code, "<=", 1)
		extend(events, type_waiting(keys), undecided[1], undecided[2], undecided[3], is("held", 0))
		extend(events, type_waiting(keys), undecided[1], undecided[2], undecided[3], is("held", 1),
			is_not("wanted", key.bit))
	end
	-- The key struck under it is typed too, by its own rule (withheld).
	decides(ctx, key, events, { set("chord", 0), set("alone", 0), set_instant("typing_until", ctx.prior_idle_ms) },
		undecided[1], undecided[2], undecided[3])
	-- The modifiers the other keys of the hand still are stay, as a number.
	local holds = any_of("nested", "held_by_" .. key.code)
	events[#events + 1] = when(set("nested", 0), holds)
	-- One-shots armed on the layer while the key was down stay whole, for the next
	-- key: without their number, a second tap of one made it negative.
	for _, modifier in ipairs(Events.MODIFIERS) do
		events[#events + 1] = when(add("nested", modifier.bit), holds, is("armed", 1), is("armed_" .. modifier.id, 1))
	end
	for _, other in ipairs(keys) do
		if other ~= key then
			events[#events + 1] = when(add("nested", other.bit), holds, is("down_" .. other.code, 1),
				is("held_by_" .. other.code, 0), is("waiting", 0), is("armed", 0))
		end
	end
	decides(ctx, key, events, decided(keys, ctx.opposite_hand), undecided[1], undecided[2])
	-- An older key of the hand that pressed its own modifier has it back.
	local pressed = is("held_by_" .. key.code, 1)
	local settled = not ctx.opposite_hand and is_not("held", PENDING) or nil
	extend(events, { set("held", 0), set("real", 0) }, pressed, settled)
	for _, other in ipairs(keys) do
		if other ~= key then
			extend(events, { set("held", 1), set("real", other.bit) }, pressed,
				is("held_by_" .. other.code, 1), settled)
		end
	end
	-- The pending letter has been decided: what still holds, holds; else nothing does.
	if not ctx.opposite_hand then
		local own = { is("held", PENDING), is("held_by_" .. key.code, 0) }
		for _, other in ipairs(keys) do
			if other ~= key then
				events[#events + 1] = when(set("held", 1), own[1], own[2], is("held_by_" .. other.code, 1))
			end
		end
		local nothing = none_holds(ctx)
		nothing[#nothing + 1] = own[1]
		events[#events + 1] = when(set("held", 0), table.unpack(nothing))
	end
	local others = held_by_others(ctx, key)
	rolled(ctx, key, events, others)
	extend(events, { set("held_by_" .. key.code, 0), set("down_" .. key.code, 0) })
	-- A modifier let go before its pending letter keeps its place: held past the
	-- delay, that letter brings the modifier's own letter out before it.
	-- So does a letter of a roll (rolled), for the last one's release.
	for _, over in ipairs({ is_not("waiting", 0), is_not("held", 1), Events.past("lone_until_" .. key.code),
		{ type = "expression_if", expression = "0 >= " .. others } }) do
		decides(ctx, key, events, { set("rank_" .. key.code, 0) }, over)
	end
	if not ctx.opposite_hand then all_up(ctx, key, events) end
	return events
end

M.PENDING, M.none_holds, M.type_waiting, M.decided, M.released = PENDING, none_holds, type_waiting, decided, released

return M
