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

local Names = require("keyboard.engine.runtime.karabiner_names")
local deep_copy = require("core.text.engine.table_util").deep_copy_with_keys

-- What the pending variable says of the press being counted: no tap (yet), a tap
-- to run, or a tap that already ran at its release and still counts.
local SETTLED, PENDING, RAN = 0, 1, 2

-- The Karabiner clock, refreshed before each expression is read.
local NOW = Names.clock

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

-- Sets a variable to an instant `ms` from now.
local function set_instant(name, ms)
	return { set_variable = { name = name, expression = string.format("%s + %d", NOW, ms) } }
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

--- Makes a press count only right after the one before it.
local function follow_previous(manipulator, names, count)
	manipulator.conditions = append(manipulator.conditions or {}, { is(names.count, count - 1),
		expression(string.format("%s <= %s", NOW, names.gap_end)) })
end

--- What a press sets when it goes down: its count, whether its tap is still to
--- run, and the shortest first press that taps.
local function start_events(spec, undecided, settled)
	local names = spec.names
	local events = { set(names.count, spec.count), set(names.pending, settled and SETTLED or PENDING) }
	if undecided and spec.count == 1 then events[#events + 1] = set_instant(names.tap_from, spec.first_tap_from_ms) end
	return events
end

--- What a press adds when it comes up, after what its own rule releases.
--- @param press table One press while it is turned into the dance's (M.press).
--- @return table events
local function release_events(press)
	local spec, names, counting, pending, settled = press.spec, press.names, press.counting, press.pending, press.settled
	local gap = { set_instant(names.gap_end, spec.term_ms) }
	if spec.at_once then
		return append(gated(press.tap, { counting, pending }), gated(gap, { counting }), { set(names.pending, SETTLED) },
			spec.waits and {} or gated({ set(names.count, 0) }, { counting }))
	end
	local earlier = gated(press.earlier, { counting, settled })
	if spec.waits then
		local tapped = { type = "variable_unless", name = names.pending, value = SETTLED }
		return append(earlier,
			spec.early and gated(append(deep_copy(press.tap), { set(names.pending, RAN) }), { counting, pending }) or {},
			gated(gap, { counting, tapped }), gated({ set(names.count, 0) }, { counting, settled }))
	end
	-- The last press: its tap at the release, unless the hold was taken.
	return append(earlier, gated(press.tap, { counting, pending }), gated(press.forget, { counting }))
end

--- What a press whose hold is taken at key-down does when it was alone: the
--- tap, or the wait for the next press.
--- @param press table See release_events.
--- @return table events
local function alone_events(press)
	local spec, names, tap = press.spec, press.names, press.tap
	if not spec.waits then return append({}, deep_copy(tap), deep_copy(press.forget)) end
	local judged = spec.count == 1 and { expression(string.format("%s >= %s", NOW, names.tap_from)) } or {}
	-- A lone press longer than the timer (the lone modifier tap window) has
	-- no next press to wait for.
	local at_release = spec.early and append(deep_copy(tap), { set(names.pending, RAN) }) or { set(names.pending, PENDING) }
	return append(gated(at_release, append({ press.counting }, judged)),
		gated(tap, append({ is(names.count, 0) }, judged)))
end

--- Sets the timer that ends the dance, on another key or by itself: the tap not
--- yet run, or the taps before a hold that is the key's ordinary one.
--- @param manipulator table
--- @param press table See release_events.
local function set_timer(manipulator, press)
	local spec, counting = press.spec, press.counting
	local ending = append({}, gated(press.earlier, { counting, press.settled }),
		gated(press.tap, { counting, press.pending }), gated(press.forget, { counting }))
	if spec.holds_at_term then
		manipulator.to_if_held_down = append(gated(press.earlier, { counting }), deep_copy(press.forget),
			manipulator.to_if_held_down)
		manipulator.parameters[Names.held_threshold] = spec.term_ms
	end
	-- The last press ends at the term: past it the press is its hold. A typing
	-- key takes that hold on its other timer, set to the same instant, so this
	-- one runs later and finds the press settled.
	manipulator.to_delayed_action = { to_if_invoked = deep_copy(ending), to_if_canceled = ending }
	manipulator.parameters[Names.delayed_action] = (spec.waits or spec.holds_at_term) and M.wait_ms(spec.term_ms) or spec.term_ms
end

--- Rewrites one ordinary tap-hold manipulator into the press `spec.count` of a
--- dance, in place.
---
--- A manipulator with a hold carries its tap in to_if_alone; one without a hold
--- carries it there too while a later press may follow, and types it in `to`
--- (at key-down) on the last press or on an at_once key.
--- @param manipulator table From build_tap_hold_rule.
--- @param spec table {
---   names, count, term_ms,
---   waits = a later press has an action,
---   has_hold, holds_at_term = the hold waits for the term (a typing key),
---   at_once = its taps run when pressed,
---   early = its tap runs at its release while the dance goes on counting,
---   earlier_tap = the events of the taps before it, when its hold is the
---     key's ordinary hold again and those taps must not be lost,
---   first_tap_from_ms = the shortest first press that taps }
function M.press(manipulator, spec)
	local names, count, term_ms = spec.names, spec.count, spec.term_ms
	assert(type(term_ms) == "number" and term_ms > 0 and term_ms % 1 == 0, "a tap dance needs its term in whole ms")
	local press = {
		spec = spec, names = names, tap = manipulator.to_if_alone or {}, earlier = spec.earlier_tap or {},
		forget = { set(names.count, 0), set(names.pending, SETTLED) },
		counting = is(names.count, count), pending = is(names.pending, PENDING), settled = is(names.pending, SETTLED),
	}
	if count > 1 then follow_previous(manipulator, names, count) end
	manipulator.parameters = manipulator.parameters or {}

	-- The last press with nothing left to decide ends the dance at its key-down.
	if not spec.has_hold and not spec.waits then
		manipulator.to = append(press.forget, manipulator.to)
		return manipulator
	end

	-- A hold taken at key-down leaves the press undecided until its release.
	local undecided = spec.has_hold and not spec.holds_at_term
	manipulator.to = append(start_events(spec, undecided, undecided or not spec.has_hold and spec.at_once), manipulator.to)
	manipulator.to_if_alone = undecided and alone_events(press) or nil
	set_timer(manipulator, press)
	manipulator.to_after_key_up = append(manipulator.to_after_key_up or {}, release_events(press))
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
	manipulator.parameters[Names.alone_timeout] = ms
end

return M
