--- keyboard/engine/runtime/tap_dance_rules.lua

--- ==============================================================================
--- MODULE: Tap Dance Rules (Karabiner)
--- DESCRIPTION:
--- Turns the ordinary tap-hold manipulators of one key into the manipulators of
--- its tap dance: one set for each press the dance counts. The key's actions,
--- modifier variants and layer events stay those build_tap_hold_rule makes; this
--- module only decides when each press runs its tap, with the rules of
--- _shared/tap_hold/engine/tap_dance.lua.
---
--- FEATURES & RATIONALE:
--- 1. Karabiner alone runs the dance: no keystroke waits for Hammerspoon, so a
---    pending tap stays ordered with the keys that follow it, also while
---    Hammerspoon is busy or a password field hides the keyboard from it.
--- 2. Telling the same key from another one: a key-down passes the
---    manipulators in rule order and cancels each one's delayed action as it
---    reaches it (karabiner_model.lua). The next press of the dance stands
---    BEFORE the press it follows, so its `to` has already counted it when the
---    earlier press's to_if_canceled reads the count: only another key lets that
---    one run the pending tap, before the key goes through.
--- 3. The gap is judged from the release, on Karabiner's clock
---    (system.now.milliseconds): a second press counts for one term after it.
---    The lone tap runs on the press's one timer, two terms after the
---    key-down, the first instant no second press can still count, unless the
---    taps that may follow leave no trace of it: then at its release.
--- 4. A hold is taken at key-down, as every macOS tap-hold key takes it, and a
---    typing key takes its hold at the term, typing its tap when interrupted.
--- 5. Pure: tables in, tables out. Every table returned is fresh.
--- ==============================================================================

local M = {}

local deep_copy = require("core.text.engine.table_util").deep_copy_with_keys

-- What the pending variable says of the press being counted: no tap (yet), a tap
-- to run, or a tap that already ran at its release and still counts.
local SETTLED, PENDING, RAN = 0, 1, 2

-- How many terms after its key-down a press's timer ends the dance: the longest
-- press that is still a tap, then the longest gap.
local TERMS_PER_PRESS = 2





-- =========================
-- =========================
-- ======= 1/ Events =======
-- =========================
-- =========================

--- The variables of one key's dance. All are ke_held_ names, so the deploy
--- scopes them to the lease generation.
--- @param held_name string The key's ke_held_ variable.
--- @return table names count: the press being counted, 0 for none. pending: what
---   became of its tap (SETTLED, PENDING, RAN). gap_end: until when the next press
---   counts. tap_from: from when the first press is no brush.
function M.names(held_name)
	return { count = held_name .. "_dance", pending = held_name .. "_dance_pending",
		gap_end = held_name .. "_dance_gap_end", tap_from = held_name .. "_dance_tap_from" }
end

local function set(name, value)
	return { set_variable = { name = name, value = value } }
end

-- An expression on the Karabiner clock, which is refreshed before each one is read.
local function against_clock(operator, operand)
	return string.format("system.now.milliseconds %s %s", operator, operand)
end

-- Sets a variable to an instant `ms` from now.
local function set_instant(name, ms)
	return { set_variable = { name = name, expression = against_clock("+", string.format("%d", ms)) } }
end

local function is(name, value)
	return { type = "variable_if", name = name, value = value }
end

local function expression(text)
	return { type = "expression_if", expression = text }
end

--- Copies of events, each requiring every condition given besides its own.
--- Karabiner reads the conditions of a whole list before posting any of it.
--- @param events table|nil
--- @param conditions table
--- @return table gated
local function gated(events, conditions)
	local out = {}
	for index, event in ipairs(events or {}) do
		local copy = deep_copy(event)
		copy.conditions = copy.conditions or {}
		for _, condition in ipairs(conditions) do copy.conditions[#copy.conditions + 1] = deep_copy(condition) end
		out[index] = copy
	end
	return out
end

local function append(list, ...)
	for index = 1, select("#", ...) do
		for _, event in ipairs(select(index, ...)) do list[#list + 1] = event end
	end
	return list
end





-- ====================================
-- ====================================
-- ======= 2/ One counted press =======
-- ====================================
-- ====================================

--- The events that forget the dance.
local function forget(names)
	return { set(names.count, 0), set(names.pending, SETTLED) }
end

--- The tap of a press taken with its hold at key-down, run at a lone release.
--- @param press table See M.press.
--- @param tap table The tap's events.
--- @return table events
local function lone_release(press, tap)
	if not press.waits then return append({}, deep_copy(tap), forget(press.names)) end
	local judged = press.count == 1 and { expression(against_clock(">=", press.names.tap_from)) } or {}
	-- A lone press longer than the timer (the lone modifier tap window) has no
	-- next press to wait for.
	local at_release = press.early and append(deep_copy(tap), { set(press.names.pending, RAN) })
		or { set(press.names.pending, PENDING) }
	return append(gated(at_release, append({ is(press.names.count, press.count) }, judged)),
		gated(tap, append({ is(press.names.count, 0) }, judged)))
end

--- What the release of a press settles, before the events it already had.
--- @param press table See M.press.
--- @param tap table The tap's events.
--- @param when table The conditions { counting, pending, settled }.
--- @return table events
local function at_key_up(press, tap, when)
	local names = press.names
	local open_gap = { set_instant(names.gap_end, press.term_ms) }
	if press.at_once then
		return append({}, gated(tap, { when.counting, when.pending }), gated(open_gap, { when.counting }),
			{ set(names.pending, SETTLED) }, press.waits and {} or gated({ set(names.count, 0) }, { when.counting }))
	end
	local earlier = gated(press.earlier_tap, { when.counting, when.settled })
	if press.waits then
		local tapped = { type = "variable_unless", name = names.pending, value = SETTLED }
		local early = press.early and append(deep_copy(tap), { set(names.pending, RAN) }) or nil
		return append(earlier, gated(early, { when.counting, when.pending }), gated(open_gap, { when.counting, tapped }),
			gated({ set(names.count, 0) }, { when.counting, when.settled }))
	end
	-- The last press: its tap at the release, unless the hold was taken.
	return append(earlier, gated(tap, { when.counting, when.pending }), gated(forget(names), { when.counting }))
end

--- What the press does to the count at its key-down.
--- @param press table See M.press.
--- @param undecided boolean Whether its hold is taken at key-down, so only its
---   release tells a tap, and a brush, from it.
--- @return table events
local function at_key_down(press, undecided)
	local names = press.names
	local unsettled = not undecided and (press.has_hold or not press.at_once)
	local timed = undecided and press.count == 1
	return { set(names.count, press.count), set(names.pending, unsettled and PENDING or SETTLED),
		timed and set_instant(names.tap_from, press.first_tap_from_ms) or nil }
end

--- A press after the first counts only while the gap of the one before is open.
local function follow_previous(manipulator, names, count)
	manipulator.conditions = append(manipulator.conditions or {}, { is(names.count, count - 1),
		expression(against_clock("<=", names.gap_end)) })
end

--- A typing key takes its hold at the term, the taps before it first.
local function hold_at_term(manipulator, press, when)
	manipulator.to_if_held_down = append(gated(press.earlier_tap, { when.counting }), forget(press.names),
		manipulator.to_if_held_down)
	manipulator.parameters["basic.to_if_held_down_threshold_milliseconds"] = press.term_ms
end

--- Ends the dance on another key or on the timer: with the tap not yet run, or
--- the taps before a hold that is the key's ordinary one. The last press ends at
--- the term: past it the press is its hold. A typing key takes that hold on its
--- other timer, set to the same instant, so this one runs later and finds the
--- press settled.
local function end_when_over(manipulator, press, tap, when)
	local ending = append({}, gated(press.earlier_tap, { when.counting, when.settled }),
		gated(tap, { when.counting, when.pending }), gated(forget(press.names), { when.counting }))
	manipulator.to_delayed_action = { to_if_invoked = deep_copy(ending), to_if_canceled = ending }
	manipulator.parameters["basic.to_delayed_action_delay_milliseconds"] = (press.waits or press.holds_at_term) and M.wait_ms(press.term_ms) or press.term_ms
end

--- Rewrites one ordinary tap-hold manipulator into one press of a dance, in
--- place.
---
--- A manipulator with a hold carries its tap in to_if_alone; one without a hold
--- carries it there too while a later press may follow, and types it in `to`
--- (at key-down) on the last press or on an at_once key.
--- @param manipulator table From build_tap_hold_rule.
--- @param press table {
---   names, count, term_ms,
---   waits = a later press has an action,
---   has_hold, holds_at_term = the hold waits for the term (a typing key),
---   at_once = its taps run when pressed,
---   early = its tap runs at its release while the dance goes on counting,
---   earlier_tap = the events of the taps before it, when its hold is the
---     key's ordinary hold again and those taps must not be lost,
---   first_tap_from_ms = the shortest first press that taps }
function M.press(manipulator, press)
	local names, count, term_ms = press.names, press.count, press.term_ms
	assert(type(term_ms) == "number" and term_ms > 0 and term_ms % 1 == 0, "a tap dance needs its term in whole ms")
	manipulator.parameters = manipulator.parameters or {}
	if count > 1 then follow_previous(manipulator, names, count) end

	-- The last press with nothing left to decide ends the dance at its key-down.
	if not press.has_hold and not press.waits then
		manipulator.to = append(forget(names), manipulator.to)
		return manipulator
	end

	local when = { counting = is(names.count, count), pending = is(names.pending, PENDING), settled = is(names.pending, SETTLED) }
	local tap = manipulator.to_if_alone or {}
	-- A hold taken at key-down leaves the press undecided until its release.
	local undecided = press.has_hold and not press.holds_at_term
	manipulator.to = append(at_key_down(press, undecided), manipulator.to)
	manipulator.to_if_alone = undecided and lone_release(press, tap) or nil
	if press.holds_at_term then hold_at_term(manipulator, press, when) end
	end_when_over(manipulator, press, tap, when)
	manipulator.to_after_key_up = append(manipulator.to_after_key_up or {}, at_key_up(press, tap, when))
	return manipulator
end

--- The key-down events of a press that counts for no dance: what it counted is
--- taken out, and a dance under way is over.
--- @param events table
--- @param names table The dance's variables (M.names).
--- @return table events
function M.uncounted(events, names)
	local counters = { [names.count] = true, [names.pending] = true, [names.tap_from] = true }
	local out, counted = {}, false
	for _, event in ipairs(events or {}) do
		if event.set_variable and counters[event.set_variable.name] then counted = true else out[#out + 1] = event end
	end
	return counted and append({ set(names.count, 0), set(names.pending, SETTLED) }, out) or out
end

--- How long after its key-down a tap of the dance may still run.
--- @param term_ms number The key's tap-hold threshold.
--- @return number ms
function M.wait_ms(term_ms)
	return TERMS_PER_PRESS * term_ms
end

--- Whether a manipulator, as generated or as deployed under its lease, takes a
--- press after the first one of a dance.
--- @param manipulator table
--- @return boolean
function M.is_later_press(manipulator)
	for _, condition in ipairs(manipulator.conditions or {}) do
		if condition.type == "variable_if" and type(condition.name) == "string"
			and condition.name:match("ke_held_.+_dance_?%x*$") then return true end
	end
	return false
end

--- The tap timeout of a manipulator's to_if_alone.
--- @param manipulator table
--- @param ms number Whole milliseconds.
function M.set_tap_timeout(manipulator, ms)
	manipulator.parameters = manipulator.parameters or {}
	manipulator.parameters["basic.to_if_alone_timeout_milliseconds"] = ms
end

return M
