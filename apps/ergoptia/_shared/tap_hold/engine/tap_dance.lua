--- _shared/tap_hold/engine/tap_dance.lua

--- ==============================================================================
--- MODULE: Tap Dance (shared)
--- DESCRIPTION:
--- The pure decision machine of one tap-dance key: a key that does one thing
--- tapped once, others tapped several times, and other holds after some taps
--- (« tap then hold »). Events and the time come in; decisions come out. The
--- host engine runs them: it types a tap, or holds a modifier, a layer or an
--- action. How many taps a dance counts is the caller's max_count, read from
--- shared_file.toml [tap_dance] (tap_dance_fields.lua).
---
--- FEATURES & RATIONALE:
--- 1. The earliest unambiguous moment. A release waits for another tap only
---    while a later count has an action (a tap or a hold); otherwise its tap
---    fires at once. The last count without a hold fires at its key-down. A key
---    with no tap-dance slot never builds a machine, so it gains no latency.
--- 2. One term, the key's tap-hold threshold, as QMK's TAPPING_TERM: a press
---    longer than it is that count's hold, and a gap longer than it after a
---    release ends the dance with the taps counted so far. A press of exactly
---    the term is still a tap, as the tap-hold engines judge it.
--- 3. Another key interrupts, and never waits. Struck in the gap after a
---    release, it fires the taps counted so far before it goes through, so
---    fast typing keeps its order. Struck while the key is down on a count
---    without a hold, it fires that count's tap at once. On a count with a hold
---    the key's policy decides: `hold` takes the hold before the other key
---    (ZMK's hold-preferred, the rule of the tap-hold keys that hold at
---    key-down), `tap` types the count's tap before it (the typing keys: Space
---    struck into the next letter is a space, and its hold comes from the
---    term). No key is ever kept waiting behind a dance, so no driver buffers
---    and replays the stream; QMK's PERMISSIVE_HOLD was weighed and left out
---    for that reason.
--- 4. A count without a tap of its own types the single tap that many times
---    (M.tap_plan): a key that dances only on three taps still types itself
---    twice when tapped twice.
--- 5. A hold that is the key's ordinary hold again (« tap, then Shift+A ») is
---    no gesture of its own: the taps counted before it run first, so a paste
---    is not lost when Ctrl+S follows it at once.
--- 6. A press alone past the term still taps up to lone_tap_ms, and one
---    shorter than tap_min_ms is a brush, as for any key held as a modifier
---    (lone_tap.lua and the engines' own rule). Only the first press can be a
---    brush: a second one within the term is meant.
--- 7. An at_once key (Backspace, Delete) never waits: each press runs its tap
---    when it is made, the dance only counts them, and an auto-repeat runs it
---    again. Its counts add up (one character, then a word), so nothing has to
---    be taken back.
--- 8. A count in `early` runs its tap at its release and the dance goes on
---    counting: the taps that may follow leave no trace of it (Copy, then Cut;
---    tap_dance_fields.early_taps). It is never run again.
--- 9. How many taps in a row is one question for the whole driver: the shared
---    multi-tap counter (keyboard/engine/multi_tap.lua) counts them here as it
---    does for the double-tap shortcuts, within the key's term.
--- 10. Pure and clock-injected: no timer, no IO, no logging. The host asks
---    deadline() for the next instant it must call tick(). The same machine
---    runs on Linux; Windows ports it in AutoHotkey, and both replay
---    _shared/tests/corpus/tap_dance/vectors.json.
--- ==============================================================================

local MultiTap = require("keyboard.engine.multi_tap")

local M = {}

-- The one key a machine counts, as the counter names it.
local KEY = "key"





-- ===================================
-- ===================================
-- ======= 1/ Shape of a dance =======
-- ===================================
-- ===================================

--- What another key does while the dance key is down on a count with a hold.
local INTERRUPT = { hold = true, tap = true }

--- The decision kinds the host runs, in the order they are returned.
--- `tap`: run the tap of `count` (see M.tap_plan). `hold`: start the hold of
--- `count`. `release`: end the hold of `count`.
M.DECISIONS = { tap = true, hold = true, release = true }

local function whole(value)
	return type(value) == "number" and value >= 0 and value == math.floor(value) and value < math.huge
end

--- Refuses a dance whose timings or options are not what the machine reads.
--- @param spec table The specification M.shape takes.
local function check_spec(spec)
	if type(spec) ~= "table" then error("a tap dance needs a table", 3) end
	if not whole(spec.term_ms) then
		error("a tap dance needs term_ms, the key's tap-hold threshold in whole ms", 3)
	end
	if not INTERRUPT[spec.interrupt] then
		error("a tap dance's interrupt is 'hold' or 'tap', not " .. tostring(spec.interrupt), 3)
	end
	if not whole(spec.max_count) or spec.max_count < 2 then
		error("a tap dance needs max_count, the shared maximum of taps", 3)
	end
	for _, name in ipairs({ "lone_tap_ms", "tap_min_ms" }) do
		if spec[name] ~= nil and not whole(spec[name]) then
			error("a tap dance's " .. name .. " is in whole ms", 3)
		end
	end
	if spec.at_once ~= nil and type(spec.at_once) ~= "boolean" then
		error("a tap dance's at_once is true or false", 3)
	end
	if spec.early ~= nil and type(spec.early) ~= "table" then error("a tap dance's early is a set of counts", 3) end
end

--- The actions of a dance by number of taps, and the last number that has one.
--- @param spec table The specification M.shape takes.
--- @return table slots { taps, holds }
--- @return number last
local function read_slots(spec)
	local slots, last = { taps = {}, holds = {} }, 1
	for _, name in ipairs({ "taps", "holds" }) do
		local source = spec[name] or {}
		if type(source) ~= "table" then error("a tap dance's " .. name .. " must be a table", 3) end
		for count, action in pairs(source) do
			if not whole(count) or count < 1 or count > spec.max_count then
				error(string.format("a tap dance counts 1 to %d taps, not %s", spec.max_count, tostring(count)), 3)
			end
			if action then
				slots[name][count] = action
				if count > last then last = count end
			end
		end
	end
	return slots, last
end

--- Validates a dance and returns its normalized shape. `taps[n]` and
--- `holds[n]` are any truthy value the host understands (an action): only
--- their presence counts here, and whether a later hold equals count 1's.
--- Count 1's tap always exists (the key's own tap, a native key at least);
--- count 1's hold is the key's ordinary hold.
--- @param spec table { taps = {[n]=action}, holds = {[n]=action}, term_ms, interrupt, max_count,
---   at_once = boolean|nil, early = {[n]=true}|nil, lone_tap_ms = number|nil, tap_min_ms = number|nil }
--- @return table shape The same fields, checked, plus `last`, the last count with an action.
function M.shape(spec)
	check_spec(spec)
	local slots, last = read_slots(spec)
	return { taps = slots.taps, holds = slots.holds, term_ms = spec.term_ms, interrupt = spec.interrupt,
		max_count = spec.max_count, at_once = spec.at_once == true, early = spec.early or {}, lone_tap_ms = spec.lone_tap_ms or 0,
		tap_min_ms = spec.tap_min_ms or 0, last = last }
end

--- Whether a dance has anything past the single tap and hold: without it the
--- key is an ordinary tap-hold and must not be given a machine.
--- @param shape table From M.shape.
--- @return boolean
function M.is_dance(shape)
	return shape.last > 1
end

--- What the tap of `count` runs: that count's own action once, or, when the
--- count has none, the single tap `count` times, so ordinary text never loses
--- a keystroke to a slot the user left empty. An at_once key has already run the
--- taps before it.
--- @param shape table From M.shape.
--- @param count integer The count a `tap` decision names.
--- @return integer slot, integer times
function M.tap_plan(shape, count)
	if count > 1 and shape.taps[count] then return count, 1 end
	return 1, shape.at_once and 1 or count
end




-- =================================
-- =================================
-- ======= 2/ The machine ==========
-- =================================
-- =================================

local Machine = {}
Machine.__index = Machine

--- A fresh machine for one key.
--- @param spec table As M.shape takes it.
--- @return table machine
function M.new(spec)
	local shape = M.shape(spec)
	return setmetatable({
		shape = shape,
		-- A term of 0 ms still counts a tap made in the same millisecond.
		counter = MultiTap.new({ window_ms = math.max(1, shape.term_ms), max_count = shape.max_count }),
		stage = "idle", -- idle | down | fired | holding | gap | spent
		count = 0,      -- the press being counted, or the taps counted in the gap
		at_ms = nil,    -- down: its key-down; gap: the release that opened it
		down_at = nil,  -- the last key-down
		alone = false,  -- no other key since that key-down
	}, Machine)
end

-- Whether a count past `count` has an action: only then is a release worth
-- waiting on.
local function more_after(shape, count)
	for later = count + 1, shape.last do
		if shape.taps[later] or shape.holds[later] then return true end
	end
	return false
end

local function decision(kind, count)
	return { kind = kind, count = count }
end

-- The dance is over: the next press is a first one.
local function rest(self)
	self.stage, self.count, self.at_ms = "idle", 0, nil
	self.counter:interrupt()
end

-- A tap runs as it is made (an at_once key, an early count) and the dance goes
-- on counting.
local function fire_at_once(self, out)
	out[#out + 1] = decision("tap", self.count)
	return out
end

-- The key came up within a dance that may go on.
local function open_gap(self, now_ms)
	if more_after(self.shape, self.count) then
		self.stage, self.at_ms = "gap", now_ms
		self.counter:released(now_ms)
	else
		rest(self)
	end
end

-- The tap of the current count ends the dance. A key still down is spent:
-- its release ends nothing more.
local function finish_tap(self, out, still_down)
	out[#out + 1] = decision("tap", self.count)
	if still_down then self.stage, self.at_ms = "spent", nil else rest(self) end
	return out
end

-- The gap ends the dance: with the taps counted, unless they already ran.
local function end_gap(self, out)
	if not self.shape.at_once and not self.shape.early[self.count] then return finish_tap(self, out, false) end
	rest(self)
	return out
end

-- Whether the hold of the current count is the key's ordinary hold.
local function is_ordinary_hold(self)
	return self.shape.holds[self.count] == self.shape.holds[1]
end

local function start_hold(self, out)
	if self.count > 1 and is_ordinary_hold(self) and not self.shape.at_once
		and not self.shape.early[self.count - 1] then
		out[#out + 1] = decision("tap", self.count - 1)
	end
	out[#out + 1] = decision("hold", self.count)
	self.stage, self.at_ms = "holding", nil
	return out
end

--- The key goes down. A repeat of a key already down is ignored, except that
--- an at_once key runs its tap again, and that press then ends the dance.
--- @param now_ms number
--- @return table decisions
function Machine:down(now_ms)
	local out = {}
	if self.stage == "fired" then
		self.alone = false
		return fire_at_once(self, out)
	end
	if self.stage == "down" or self.stage == "holding" or self.stage == "spent" then return out end
	-- The host ticks before each event; a late press still never joins an old run.
	if self.stage == "gap" and now_ms >= self:deadline() then end_gap(self, out) end
	self.count = self.counter:tap(KEY, now_ms)
	self.stage, self.at_ms, self.down_at, self.alone = "down", now_ms, now_ms, true
	if self.shape.at_once and not self.shape.holds[self.count] then
		self.stage, self.at_ms = "fired", nil
		return fire_at_once(self, out)
	end
	-- The last count, with no hold to tell its press from: its tap now.
	if self.count >= self.shape.last and not self.shape.holds[self.count] then
		return finish_tap(self, out, true)
	end
	return out
end

--- A press still undecided ends at its release: too short for a tap, a tap that
--- runs now, or one that waits for the next press.
--- @param self table The machine.
--- @param now_ms number
--- @param out table The decisions so far.
--- @return table out
local function tap_released(self, now_ms, out)
	if self.count == 1 and self.shape.holds[1] and now_ms - self.down_at < self.shape.tap_min_ms then
		rest(self)
		return out
	end
	if self.shape.at_once or self.shape.early[self.count] then
		fire_at_once(self, out)
		open_gap(self, now_ms)
		return out
	end
	if not more_after(self.shape, self.count) then return finish_tap(self, out, false) end
	open_gap(self, now_ms)
	return out
end

--- The key comes up.
--- @param now_ms number
--- @return table decisions
function Machine:up(now_ms)
	local out = {}
	if self.stage == "holding" then
		out[1] = decision("release", self.count)
		if self.alone and is_ordinary_hold(self) and now_ms - self.down_at <= self.shape.lone_tap_ms then
			out[2] = decision("tap", 1)
		end
		rest(self)
		return out
	end
	if self.stage == "down" then return tap_released(self, now_ms, out) end
	if self.stage == "fired" and self.alone then
		open_gap(self, now_ms)
	elseif self.stage == "spent" or self.stage == "fired" then
		rest(self)
	end
	return out
end

--- Another key goes down: the decisions to run before it goes through.
--- @param now_ms number
--- @return table decisions
function Machine:other_down(now_ms)
	local out = {}
	self.alone = false
	if self.stage == "gap" then return end_gap(self, out) end
	if self.stage ~= "down" then return out end
	if self.shape.holds[self.count] and self.shape.interrupt == "hold" then return start_hold(self, out) end
	return finish_tap(self, out, true)
end

--- The next instant tick() can decide something, or nil.
--- @return number|nil deadline_ms
function Machine:deadline()
	if self.stage == "down" and self.shape.holds[self.count] then return self.at_ms + self.shape.term_ms + 1 end
	if self.stage == "gap" then return self.at_ms + self.shape.term_ms + 1 end
	return nil
end

--- The time passes. A press past the term on a count with a hold is that
--- hold; a gap past the term ends the dance with its taps.
--- @param now_ms number
--- @return table decisions
function Machine:tick(now_ms)
	local out = {}
	local due = self:deadline()
	if not due or now_ms < due then return out end
	if self.stage == "down" then return start_hold(self, out) end
	return end_gap(self, out)
end

--- Whether the machine holds anything: a press, a hold or a gap.
--- @return boolean
function Machine:busy()
	return self.stage ~= "idle"
end

--- Whether the key is down under this machine (a press, a hold, a spent press).
--- @return boolean
function Machine:key_down()
	return self.stage ~= "idle" and self.stage ~= "gap"
end

--- Forgets the dance at once (stop, pause, a dialog): a hold under way is
--- released and a pending tap is dropped, as release_all drops a tap-hold
--- key's undecided tap.
--- @return table decisions
function Machine:cancel()
	local out = {}
	if self.stage == "holding" then out[1] = decision("release", self.count) end
	rest(self)
	return out
end

return M
