--- _shared/keyboard/engine/multi_tap.lua

--- ==============================================================================
--- MODULE: Multi-Tap Counter (shared)
--- DESCRIPTION:
--- Counts how many times the same key, chord or lone modifier was tapped in a
--- row, each tap within a window of the previous one. The one detector behind
--- the double-tap shortcuts (shortcuts/engine/sequences) and the tap dance of
--- the tap-hold engine, so "twice quickly" means the same thing everywhere.
---
--- FEATURES & RATIONALE:
--- 1. Pure and tick-free: the caller passes every time in, so a replay of a
---    timed stream decides exactly as the live keyboard does, on every driver
---    (the AutoHotkey port is windows/keyboard/engine/multi_tap.ahk; the corpus
---    is _shared/tests/corpus/keyboard/multi_tap_vectors.json).
--- 2. A run restarts at 1 for another id, after the window, after an
---    interrupt (another key went down between the taps: fast typing) and after
---    an auto-repeat (a held key is a hold, never a tap).
--- 3. Fails fast on a window or maximum that is not a positive whole number:
---    a nil window would make every tap a first tap without a word.
--- ==============================================================================

local M = {}
M.__index = M

--- Raises unless the value is a positive whole number.
--- @param name string The option's name, for the message.
--- @param value any The candidate.
local function require_positive_integer(name, value)
	if type(value) ~= "number" or value < 1 or value ~= math.floor(value) then
		error("multi_tap: " .. name .. " must be a positive whole number, got " .. tostring(value), 3)
	end
end

--- Creates a counter.
--- @param opts table { window_ms = positive integer, max_count = positive integer }.
--- @return table counter
function M.new(opts)
	assert(type(opts) == "table", "multi_tap: options table required")
	require_positive_integer("window_ms", opts.window_ms)
	require_positive_integer("max_count", opts.max_count)
	return setmetatable({
		window_ms = opts.window_ms,
		max_count = opts.max_count,
		id = nil,
		count = 0,
		last_ms = nil,
	}, M)
end

--- Records one tap.
--- @param id string The key, chord or modifier tapped.
--- @param now_ms number The tap's time.
--- @return number count 1 for a first tap, up to max_count; the run restarts after max_count.
function M:tap(id, now_ms)
	assert(type(id) == "string" and id ~= "", "multi_tap: tap id required")
	assert(type(now_ms) == "number", "multi_tap: tap time required")
	local continues = self.id == id and self.last_ms ~= nil
		and now_ms - self.last_ms <= self.window_ms and self.count < self.max_count
	self.count = continues and self.count + 1 or 1
	self.id, self.last_ms = id, now_ms
	return self.count
end

--- The key of the current run came up: the window to the next tap runs from its
--- release. A caller that counts a press only once it is over (a lone modifier's
--- tap, a chord's press) has no use for it; the tap dance counts at the press
--- and measures the gap after the release.
--- @param now_ms number The release's time.
function M:released(now_ms)
	assert(type(now_ms) == "number", "multi_tap: release time required")
	if self.id ~= nil then self.last_ms = now_ms end
end

--- Another key went down between two taps: the next tap is a first tap.
function M:interrupt()
	self.id, self.count, self.last_ms = nil, 0, nil
end

--- The key auto-repeats: it is held, so the run it was part of ends.
--- @param id string The repeating key.
function M:repeat_seen(id)
	if self.id == id then self:interrupt() end
end

--- Whether a further tap can still extend the current run.
--- @param now_ms number The current time.
--- @return string|nil id The run's id, nil when no run can grow.
--- @return number count Taps so far.
--- @return number|nil deadline_ms The last moment the next tap may come.
function M:pending(now_ms)
	if self.id == nil or self.count >= self.max_count then return nil, self.count, nil end
	local deadline = self.last_ms + self.window_ms
	if now_ms > deadline then return nil, self.count, nil end
	return self.id, self.count, deadline
end

--- Forgets the current run.
function M:reset()
	self:interrupt()
end

return M
