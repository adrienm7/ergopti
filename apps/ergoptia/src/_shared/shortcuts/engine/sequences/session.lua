--- _shared/shortcuts/engine/sequences/session.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Session
--- DESCRIPTION:
--- Runs the pure sequence engine for one Lua driver: turns its decisions into
--- the driver's effects (run an action, replay a swallowed chord, show and hide
--- the which-key list, report an unknown continuation) and arms the timer that
--- ends a waiting step or replays a first press.
---
--- FEATURES & RATIONALE:
--- 1. One owner for macOS and Linux; each driver passes its clock, timer,
---    action runner, replayer and hint display (dependency injection), so the
---    state machine and its effects are tested once.
--- 2. Ordinary keys stay on the fast path: is_candidate() answers from one
---    table lookup while nothing waits, before any step string is built.
--- 3. A timer that fires after a newer decision is stale and does nothing:
---    every arming carries a generation.
--- 4. Explicit lifecycle: new() owns one engine; stop() cancels and hides,
---    and a stopped session refuses input instead of half-working.
--- ==============================================================================

local Config = require("shortcuts.engine.sequences.config")
local Engine = require("shortcuts.engine.sequences.engine")
local ReleaseChord = require("shortcuts.engine.sequences.release_chord")

local M = {}
M.__index = M

local REQUIRED = { "now", "schedule", "fire", "replay", "hints_on", "hide_hints", "report_unknown", "logger" }

--- Creates a session.
--- @param options table Config.options() result.
--- @param deps table { now, schedule(fn, delay_ms), fire(action, binding_id), replay(step),
---   hints_on(entries, path), hide_hints(), report_unknown(path), logger = { warn, debug }, tag }.
--- @return table session
function M.new(options, deps)
	assert(type(options) == "table", "sequence session: options required")
	assert(type(deps) == "table", "sequence session: dependencies required")
	local window = options.modifier_tap_max_ms
	assert(type(window) == "number" and window > 0, "sequence session: modifier_tap_max_ms must be positive")
	for _, name in ipairs(REQUIRED) do
		assert(deps[name] ~= nil, "sequence session: missing dependency " .. name)
	end
	local engine = Engine.new(options)
	local self = setmetatable({
		engine = engine,
		deps = deps,
		options = options,
		generation = 0,
		hints_shown = false,
		stopped = false,
		first_keys = {},
		modifier_down = nil,
		modifier_at = nil,
		modifier_clean = false,
		chord = ReleaseChord.new(engine:release_pairs(), window),
	}, M)
	for _, problem in ipairs(engine:problems()) do
		deps.logger.warn(deps.tag, "Shortcut sequence %s not bound: %s%s.", tostring(problem.trigger), problem.kind,
			problem.other and (" (" .. problem.other .. ")") or "")
	end
	local Grammar = require("shortcuts.engine.sequences.grammar")
	for _, entry in ipairs(engine:first_steps()) do
		local part = Grammar.parse_step(entry.step)
		self.first_keys[part.key or entry.step] = true
	end
	return self
end

--- Whether a key press can concern the engine; false is the ordinary-key path.
--- @param key string The key id (slot suffix) or modifier role pressed.
--- @return boolean
function M:is_candidate(key)
	local engine = self.engine
	return engine.node ~= nil or engine.deferred ~= nil or engine.due ~= nil or engine.counter.id ~= nil or self.first_keys[key] == true
end

--- The steps the driver must hook (Windows-style registrars read this).
function M:first_steps() return self.engine:first_steps() end

--- Hides the which-key list when it is shown.
local function hide(self)
	if self.hints_shown then
		self.hints_shown = false
		self.deps.hide_hints()
	end
end

--- The which-key entries, each with the user's group name when it has one.
local function entries(self, ctx)
	local list = self.engine:hints(ctx)
	for _, entry in ipairs(list) do
		if entry.prefix then entry.group = self.options.groups[entry.prefix] end
	end
	return list
end

--- Arms the timer for the engine's next deadline and the delayed hints.
local function arm(self, ctx)
	self.generation = self.generation + 1
	local generation = self.generation
	local deadline = self.engine:next_deadline()
	if deadline ~= nil then
		local delay = math.max(0, deadline - self.deps.now()) + 1
		self.deps.schedule(function()
			if self.stopped or generation ~= self.generation then return end
			self:tick()
		end, delay)
	end
	if self.engine:waiting() and self.options.hints_on and not self.hints_shown then
		self.deps.schedule(function()
			if self.stopped or generation ~= self.generation or not self.engine:waiting() then return end
			local list = entries(self, ctx)
			if #list == 0 then return end
			self.hints_shown = true
			self.deps.hints_on(list, self.engine:path_display())
		end, self.options.hint_wait_ms)
	end
end

--- Applies one decision; returns whether the key is swallowed.
local function apply(self, decision, ctx)
	if decision == nil then return false end
	if decision.replay then
		for _ = 1, decision.replay_times or 1 do self.deps.replay(decision.replay) end
	end
	if not self.engine:waiting() then hide(self) elseif self.hints_shown then
		self.deps.hints_on(entries(self, ctx), self.engine:path_display())
	end
	if decision.fire then
		local binding = decision.fire
		self.deps.logger.debug(self.deps.tag, "Shortcut sequence fired: %s → %s.", binding.trigger, binding.action)
		self.deps.fire(binding.action, Config.binding_id(binding.trigger))
	end
	if decision.cancelled == "unknown" and self.options.unknown == "report" then
		self.deps.report_unknown(decision.unknown)
	end
	arm(self, ctx)
	return decision.consume == true
end

--- A press of a step (a chord, a key, the cancel key).
--- @param step string
--- @param ctx table|nil { app, is_repeat }
--- @return boolean consumed
function M:press(step, ctx)
	assert(not self.stopped, "sequence session: press after stop")
	return apply(self, self.engine:press(step, self.deps.now(), ctx), ctx)
end

--- Another key, which no binding starts with, went down while idle.
function M:interrupt()
	assert(not self.stopped, "sequence session: interrupt after stop")
	return apply(self, self.engine:interrupt(), nil)
end

--- Any key other than a modifier went down, or a button was pressed: a modifier
--- held now is no lone tap, and two of them are a chord with that key.
function M:key_down()
	self.modifier_clean = false
	self.chord:spoil()
end

--- The pairs of modifier keys bound to their release: a tap-hold runs no tap of
--- a key while its partner is held (one gesture, one action).
--- @return table pairs Array of { key, key }.
function M:release_pairs() return self.engine:release_pairs() end

--- A physical modifier key went down or up, whatever its role: two bound ones
--- let go together run their action.
--- @param key string The key's physical id (left_ctrl, right_alt…).
--- @param is_down boolean
--- @param ctx table|nil { app }
function M:physical_modifier(key, is_down, ctx)
	assert(not self.stopped, "sequence session: physical modifier after stop")
	if is_down then return self.chord:down(key, self.deps.now()) end
	local pair = self.chord:up(key, self.deps.now())
	local binding = pair and not self.engine:waiting() and self.engine:release_binding(pair, ctx) or nil
	if binding == nil then return end
	self:interrupt()
	apply(self, { fire = binding }, ctx)
end

--- A modifier key went down or up. A modifier pressed and released alone, no
--- longer than the lone-tap window (tap_holds.lone_modifier_tap_max_ms, the
--- tap-hold engine's own notion of "alone"), is the step of its role. A tap the
--- tap-hold engine claims (the key has a tap action or a tap dance) already did
--- something: it is never a step, and it ends a run of taps like any other key,
--- so Right Shift, Left Shift copying, Right Shift is not a double Shift.
--- @param role string The modifier role (shift, primary, secondary, alt, meta).
--- @param is_down boolean
--- @param ctx table|nil { app, claimed = whether the tap-hold engine runs this key's tap }
--- @return boolean consumed Always false: the modifier already reached the OS.
function M:modifier(role, is_down, ctx)
	assert(not self.stopped, "sequence session: modifier after stop")
	local now = self.deps.now()
	if is_down then
		self.modifier_clean = self.modifier_down == nil
		self.modifier_down, self.modifier_at = role, now
		return false
	end
	if self.modifier_down ~= role then return false end
	local lone = self.modifier_clean and now - self.modifier_at <= self.options.modifier_tap_max_ms
	self.modifier_down, self.modifier_clean = nil, false
	if lone and self:is_candidate(role) then
		if ctx and ctx.claimed then self:interrupt() else self:press(role, ctx) end
	end
	return false
end

--- The timer: ends a waiting step, replays a first press.
function M:tick()
	if self.stopped then return end
	apply(self, self.engine:tick(self.deps.now()), nil)
end

--- Cancels a waiting sequence (Escape from a capture, a pause).
--- @return boolean consumed Whether a sequence was waiting.
function M:cancel()
	if self.stopped then return false end
	return apply(self, self.engine:cancel(), nil)
end

--- Ends the session: nothing waits, nothing is shown, every timer is stale.
function M:stop()
	if self.stopped then return end
	self.engine:cancel()
	hide(self)
	self.generation = self.generation + 1
	self.stopped = true
end

return M
