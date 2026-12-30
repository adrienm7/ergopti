--- _shared/tap_hold/engine/home_row.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers (shared)
--- DESCRIPTION:
--- The pure decision machine of the home row modifiers: letters that type
--- themselves when tapped and hold Ctrl, Shift, Alt or the system key while
--- held, and the one-shot modifiers the same keys are while a layer is held
--- (« Callum mods »). Every key event of the keyboard goes in with its time; the
--- same events come out, in the same order, with the modifiers between them.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is lost and nothing overtakes. While a letter is undecided, every
---    later event waits behind it in one queue; the decision replays the queue
---    in order, so « word » is « word » whatever was decided.
--- 2. Typing never waits. A letter struck less than prior_idle_ms after the
---    letter before it is a letter at its key-down (ZMK's require-prior-idle,
---    QMK's Flow Tap): only the first letter after a pause may wait.
--- 3. One hand holds, the other types (opposite_hand). A key of the holding hand
---    makes both letters: at once while undecided, and later by taking back a
---    modifier nothing used. A key with no hand (Space, the arrows) is for both.
---    With one hand holding, the letters of the other are letters at once, so a
---    shortcut's own key never waits.
--- 4. The order of the releases decides before the delay does (QMK's permissive
---    hold): a key struck and released under the letter makes it a modifier; the
---    letter released first makes both letters.
--- 5. A letter tapped and struck again within quick_tap_ms is the letter, so
---    holding it repeats it.
--- 6. A modifier nothing used and released within lone_tap_ms still types its
---    letter: a slow press is a letter, as for every tap-hold (lone_tap.lua).
--- 7. On a layer, no delay decides. A key goes down as its modifier; released
---    unused, it is armed for the next key, once. A second tap or Escape cancels.
--- 8. Pure and clock-injected: no timer, no IO, no logging. Output leaves through
---    host.emit at once and not in a list, because what a replayed key meets (a
---    layer, a real modifier) is the state after the events before it. The host
---    asks deadline() for the next instant it must call tick().
--- 9. Windows ports it in AutoHotkey; every driver replays
---    _shared/tests/corpus/home_row/vectors.json.
--- ==============================================================================

local M = {}
local Machine = {}
Machine.__index = Machine

--- The values of a key event, as the host gives them to M:event and gets them.
M.UP, M.DOWN, M.REPEAT = 0, 1, 2
local UP, DOWN, REPEAT = M.UP, M.DOWN, M.REPEAT

-- What a home row key that is down became. A key with no role is itself.
local HOLD, ONE_SHOT, SWALLOWED = "hold", "one_shot", "swallowed"





-- ===============================
-- ===============================
-- ======= 1/ Construction =======
-- ===============================
-- ===============================

local HANDS = { left = true, right = true }
local TIMES = { "hold_ms", "prior_idle_ms", "quick_tap_ms", "lone_tap_ms" }

local function whole(value)
	return type(value) == "number" and value >= 0 and value == math.floor(value) and value < math.huge
end

-- Refuses settings no machine can run, naming the field.
local function check(settings, host)
	if type(settings) ~= "table" or type(host) ~= "table" then error("home row modifiers need settings and a host", 3) end
	for _, name in ipairs({ "keys", "hands", "flow", "modifiers" }) do
		if type(settings[name]) ~= "table" then error("home row modifiers need the table " .. name, 3) end
	end
	for _, name in ipairs(TIMES) do
		if not whole(settings[name]) then error("home row modifiers need " .. name .. " in whole ms", 3) end
	end
	for key, hand in pairs(settings.hands) do
		if not HANDS[hand] then error("the hand of " .. tostring(key) .. " is left or right, not " .. tostring(hand), 3) end
	end
	for _, name in ipairs({ "emit", "layer_active", "modifier_held" }) do
		if type(host[name]) ~= "function" then error("home row modifiers need the host's " .. name, 3) end
	end
end

--- Creates a machine. Keys are whatever the host names keys by.
--- @param settings table {
---   keys = { [key] = modifier }, the home row keys and what each holds,
---   hands = { [key] = "left"|"right" }, a key absent is for both hands,
---   flow = { [key] = true }, the keys of typed text, which prior_idle_ms counts from,
---   modifiers = { [key] = true }, the real modifier keys, never a key a modifier is for,
---   escape = key, what cancels the armed one-shots,
---   tap_hold = boolean, whether the keys are modifiers while held,
---   one_shot = { [key] = true }|nil, the keys that are one-shots on a layer,
---   opposite_hand = boolean, hold_ms, prior_idle_ms, quick_tap_ms, lone_tap_ms }
--- @param host table {
---   emit = function(kind, name, value, detail): kind "key" is an event of a key,
---     with the ref it came with as detail; kind "modifier" one of a modifier, with
---     detail true when it goes up and no key used it,
---   layer_active = function() -> boolean, whether a layer is held now,
---   modifier_held = function() -> boolean, whether a modifier is held now, asked
---     only while this machine holds none,
---   trace = function(key, became, why, waited_ms)|nil, each decision }
--- @return table machine
function M.new(settings, host)
	check(settings, host)
	return setmetatable({
		set = settings, one_shot_keys = settings.one_shot or {}, host = host,
		queue = {},      -- the undecided key-down, then every event since
		down = {},       -- key -> true, each key the hand holds
		role = {},       -- key -> what it became, while it is down
		holds = {},      -- the keys down as modifiers, oldest first
		refs = {},       -- modifier -> how many holders keep it down
		armed = {},      -- the one-shot modifiers waiting for a key, in order
		wrapped = nil,   -- the key an armed modifier was spent on, until it is up
		last_flow = nil, -- when the last key of typed text went down
		last_tap = {},   -- home row key -> when it was last released as a letter
	}, Machine)
end





-- =========================
-- =========================
-- ======= 2/ Output =======
-- =========================
-- =========================

local function press(self, modifier)
	self.refs[modifier] = (self.refs[modifier] or 0) + 1
	if self.refs[modifier] == 1 then self.host.emit("modifier", modifier, DOWN, false) end
end

local function release(self, modifier, unused)
	local refs = (self.refs[modifier] or 0) - 1
	self.refs[modifier] = refs > 0 and refs or nil
	if refs == 0 then self.host.emit("modifier", modifier, UP, unused == true) end
end

local function type_letter(self, entry)
	self.host.emit("key", entry.key, DOWN, entry.ref)
	self.host.emit("key", entry.key, UP, entry.ref)
end

local function trace(self, event, became, why, now_ms)
	if self.host.trace then self.host.trace(event.key, became, why, now_ms - event.at) end
end

--- Takes back the modifiers a one-shot put around a key.
local function unwrap(self)
	local wrapped = self.wrapped
	if not wrapped then return end
	self.wrapped = nil
	for index = #wrapped.modifiers, 1, -1 do release(self, wrapped.modifiers[index]) end
end

--- Takes back the modifiers held by `hand`, or by both without one: a letter of
--- it goes out. The ones nothing used were letters after all, in their order.
local function retire_hand(self, hand, at_ms)
	local kept, unused = {}, {}
	for _, entry in ipairs(self.holds) do
		if entry.role == HOLD and (hand == nil or self.set.hands[entry.key] == hand) then
			release(self, entry.modifier, not entry.used)
			self.role[entry.key] = SWALLOWED
			if not entry.used then unused[#unused + 1] = entry end
		else
			kept[#kept + 1] = entry
		end
	end
	self.holds = kept
	for _, entry in ipairs(unused) do
		type_letter(self, entry)
		self.last_flow = at_ms
	end
end

--- Sends a key down as itself, under whatever modifiers are for it.
local function strike(self, event)
	local key, set = event.key, self.set
	if set.modifiers[key] then return self.host.emit("key", key, DOWN, event.ref) end
	if key == set.escape and #self.armed > 0 then
		self.armed, self.role[key] = {}, SWALLOWED
		return
	end
	local hand = set.hands[key]
	if set.opposite_hand and hand and #self.holds > 0 then retire_hand(self, hand, event.at) end
	unwrap(self)
	for _, entry in ipairs(self.holds) do entry.used = true end
	if #self.armed > 0 then
		self.wrapped, self.armed = { key = key, modifiers = self.armed }, {}
		for _, modifier in ipairs(self.wrapped.modifiers) do press(self, modifier) end
	end
	-- A shortcut's key is no typing: the next letter may be a modifier again.
	if set.flow[key] and next(self.refs) == nil and not self.host.layer_active() then self.last_flow = event.at end
	self.host.emit("key", key, DOWN, event.ref)
end





-- ============================
-- ============================
-- ======= 3/ Decisions =======
-- ============================
-- ============================

local function within(at_ms, since_ms, term_ms)
	return since_ms ~= nil and at_ms - since_ms < term_ms
end

--- Whether a hand other than the key's holds a modifier: the key is then what
--- the modifier is for.
local function other_hand_holds(self, key)
	if not self.set.opposite_hand then return false end
	for _, entry in ipairs(self.holds) do
		if entry.role == HOLD and self.set.hands[entry.key] ~= self.set.hands[key] then return true end
	end
	return false
end

--- Why a home row key going down is a letter at once, nil when it must wait.
local function letter_at_once(self, event)
	local key, at_ms, set = event.key, event.at, self.set
	if next(self.refs) == nil and self.host.modifier_held() then return "modifier_held" end
	if other_hand_holds(self, key) then return "shortcut" end
	if #self.armed > 0 then return "one_shot" end
	if within(at_ms, self.last_tap[key], set.quick_tap_ms) then return "quick_tap" end
	if within(at_ms, self.last_flow, set.prior_idle_ms) then return "typing" end
	return nil
end

--- What one later event says of the key that waits.
--- @param struck table The keys struck since, updated.
--- @return string|nil role, string|nil why
local function decide_by(self, head, event, struck)
	local key, set = event.key, self.set
	local same_hand = set.opposite_hand and set.hands[key] ~= nil and set.hands[key] == set.hands[head.key]
	if event.value == UP then
		if key == head.key then return "letter", "released_first" end
		if not struck[key] then return nil end
		if same_hand then return "letter", "same_hand" end
		return "modifier", "nested"
	end
	if set.modifiers[key] then return nil end
	-- Another home row key of the hand may be a second modifier.
	if same_hand and not set.keys[key] then return "letter", "same_hand" end
	struck[key] = true
	return nil
end

--- What the queue says of its first key: a role and why, nil to wait on.
local function decide(self, now_ms)
	local head, struck = self.queue[1], {}
	for index = 2, #self.queue do
		local became, why = decide_by(self, head, self.queue[index], struck)
		if became then return became, why end
	end
	if now_ms - head.at >= self.set.hold_ms then return "modifier", "delay" end
	return nil
end

--- Starts a one-shot: a real modifier while it is held, armed when it is not used.
local function start_one_shot(self, event)
	local modifier, kept, cancels = self.set.keys[event.key], {}, false
	for _, armed in ipairs(self.armed) do
		if armed == modifier then cancels = true else kept[#kept + 1] = armed end
	end
	self.armed = kept
	self.role[event.key] = ONE_SHOT
	self.holds[#self.holds + 1] = { key = event.key, modifier = modifier, role = ONE_SHOT, at = event.at,
		used = false, cancels = cancels }
	press(self, modifier)
	trace(self, event, "modifier", cancels and "one_shot_cancel" or "one_shot", event.at)
end

local function go_down(self, event)
	local key = event.key
	if self.set.keys[key] and not self.flushing then
		if self.host.layer_active() then
			if self.one_shot_keys[key] then return start_one_shot(self, event) end
		elseif self.set.tap_hold then
			local why = letter_at_once(self, event)
			if not why then
				self.queue[1] = event
				return
			end
			trace(self, event, "letter", why, event.at)
		end
	end
	strike(self, event)
end

--- Ends a key down as a modifier.
local function end_hold(self, event)
	for index, entry in ipairs(self.holds) do
		if entry.key == event.key then
			if entry.role == HOLD and not entry.used and event.at - entry.at <= self.set.lone_tap_ms then
				-- A letter after all, never typed under the hand's other modifiers.
				retire_hand(self, self.set.opposite_hand and self.set.hands[entry.key] or nil, event.at)
				self.role[entry.key] = nil
				return
			end
			table.remove(self.holds, index)
			release(self, entry.modifier, not entry.used)
			if entry.role == ONE_SHOT and not entry.used and not entry.cancels then
				self.armed[#self.armed + 1] = entry.modifier
			end
			return
		end
	end
end

local function go_up(self, event)
	local key = event.key
	local role = self.role[key]
	self.role[key] = nil
	if role == HOLD or role == ONE_SHOT then return end_hold(self, event) end
	if role == SWALLOWED then return end
	if self.set.keys[key] then self.last_tap[key] = event.at end
	self.host.emit("key", key, UP, event.ref)
	if self.wrapped and self.wrapped.key == key then unwrap(self) end
end

--- Lets an event through, or behind the key that waits.
local function admit(self, event)
	if self.queue[1] then
		self.queue[#self.queue + 1] = event
	elseif event.value == UP then
		go_up(self, event)
	else
		go_down(self, event)
	end
end

--- Decides what can be decided at `now_ms`, replaying what waited behind it.
local function settle(self, now_ms)
	while self.queue[1] do
		local became, why = decide(self, now_ms)
		if self.flushing and became == nil then became, why = "letter", "stopped" end
		if became == nil then return end
		local waited = self.queue
		local head = waited[1]
		self.queue = {}
		trace(self, head, became, why, now_ms)
		if became == "modifier" then
			self.role[head.key] = HOLD
			self.holds[#self.holds + 1] = { key = head.key, modifier = self.set.keys[head.key], role = HOLD,
				at = head.at, used = false, ref = head.ref }
			press(self, self.set.keys[head.key])
		else
			strike(self, head)
		end
		for index = 2, #waited do admit(self, waited[index]) end
	end
end





-- ==================================
-- ==================================
-- ======= 4/ The host's side =======
-- ==================================
-- ==================================

--- Whether a release is of a key struck before this machine began.
local function stray(self, key, value, known)
	return value == UP and not known and self.role[key] == nil and self.queue[1] == nil
end

--- Whether an event can be passed on without this machine: nothing is held,
--- armed or waiting, and the key is no home row key. The path of ordinary typing.
--- @param key any
--- @return boolean
function Machine:is_untouched(key)
	return self.queue[1] == nil and self.set.keys[key] == nil and self.role[key] == nil
		and self.holds[1] == nil and self.armed[1] == nil and self.wrapped == nil
end

--- Takes one key event.
--- @param key any
--- @param value integer M.DOWN, M.UP or M.REPEAT. A second M.DOWN of a key that is
---   down is a repeat, as systems that do not tell them apart send it.
--- @param at_ms number The event's own time.
--- @param ref any Given back with the event when it leaves.
--- @return boolean taken False: the host passes the event on itself, unchanged.
function Machine:event(key, value, at_ms, ref)
	if value == DOWN and self.down[key] then value = REPEAT end
	if value == REPEAT then
		-- The key that repeats is the last one struck: undecided, or decided.
		return self.queue[1] ~= nil or self.role[key] ~= nil
	end
	local known = self.down[key]
	self.down[key] = value == DOWN or nil
	if self:is_untouched(key) then
		if value == DOWN and self.set.flow[key] and not self.host.layer_active() then self.last_flow = at_ms end
		return false
	end
	if self.queue[1] then settle(self, at_ms) end
	if stray(self, key, value, known) then return false end
	admit(self, { key = key, value = value, at = at_ms, ref = ref })
	settle(self, at_ms)
	return true
end

--- Whether the hand holds a key, as the events told.
--- @param key any
--- @return boolean
function Machine:is_down(key)
	return self.down[key] == true
end

--- The next instant tick() must be called at, nil for none.
--- @return number|nil
function Machine:deadline()
	local head = self.queue[1]
	return head and head.at + self.set.hold_ms or nil
end

--- Tells the machine the time.
--- @param now_ms number
function Machine:tick(now_ms)
	if self.queue[1] then settle(self, now_ms) end
end

--- A click or the wheel: the modifiers down are used, so none is a letter after all.
function Machine:pointer()
	for _, entry in ipairs(self.holds) do entry.used = true end
end

--- Types what waits, whatever the delay: the host is about to let a key past it
--- that the queue does not hold.
--- @param now_ms number
function Machine:type_waiting(now_ms)
	local closed = self.flushing
	self.flushing = true
	settle(self, now_ms)
	self.flushing = closed
end

--- Lets go of everything: what waits is typed, every modifier goes up, the armed
--- ones are forgotten. For a pause, a reload, a lock, a sleep.
--- @param now_ms number
function Machine:release_all(now_ms)
	self:type_waiting(now_ms)
	unwrap(self)
	for index = #self.holds, 1, -1 do
		local entry = self.holds[index]
		self.role[entry.key] = SWALLOWED
		release(self, entry.modifier, not entry.used)
	end
	self.holds, self.armed, self.last_flow, self.last_tap = {}, {}, nil, {}
end

--- Lets go of everything for good: a machine another one replaces, possibly from
--- one of its own replayed keys, keeps nothing waiting that no tick would end.
--- @param now_ms number
--- @return table keys The keys still down whose release must not be sent.
function Machine:close(now_ms)
	self:release_all(now_ms)
	self.flushing = true
	local swallowed = {}
	for key, role in pairs(self.role) do
		if role == SWALLOWED then swallowed[#swallowed + 1] = key end
	end
	return swallowed
end

--- Ends the keys whose release never came (a lock screen took it).
--- @param is_down function(key) -> boolean, whether the hand holds the key now.
--- @param now_ms number
function Machine:reconcile(is_down, now_ms)
	local lost = {}
	for key in pairs(self.down) do
		if not is_down(key) then lost[#lost + 1] = key end
	end
	for _, key in ipairs(lost) do
		if not self:event(key, UP, now_ms) then self.host.emit("key", key, UP) end
	end
end

--- What the machine holds, for a status line and the tests.
--- @return table { waiting = integer, holding = integer, armed = { modifier } }
function Machine:state()
	local armed = {}
	for index, modifier in ipairs(self.armed) do armed[index] = modifier end
	return { waiting = #self.queue, holding = #self.holds, armed = armed }
end

return M
