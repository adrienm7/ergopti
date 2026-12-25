--- _shared/shortcuts/engine/sequences/release_chord.lua

--- ==============================================================================
--- MODULE: Release Chord
--- DESCRIPTION:
--- Recognizes two modifier keys pressed together and let go quickly with nothing
--- else in between (ADR 013), from the edges of the physical modifier keys.
---
--- FEATURES & RATIONALE:
--- 1. It only watches: both keys reach the application as they are pressed, so a
---    chord that goes on (Ctrl+Shift+T, Ctrl+Shift+click) is exactly what it was.
--- 2. The gesture lasts from the first key-down to the moment every key is up. It
---    counts when it held these two keys only, each once and each no longer than
---    a lone modifier tap; the order of the two does not matter.
--- 3. Pure: times come in. The AutoHotkey port
---    (windows/shortcuts/engine/sequences/release_chord.ahk) replays the same
---    corpus (_shared/tests/corpus/shortcuts/release_chord_vectors.json).
--- ==============================================================================

local M = {}
M.__index = M

--- Creates the recognizer.
--- @param pairs_bound table Array of { key, key }: the pairs bound to their release.
--- @param press_max_ms number The longest press of each key.
--- @return table chord
function M.new(pairs_bound, press_max_ms)
	assert(type(pairs_bound) == "table", "release chord: the bound pairs are required")
	assert(type(press_max_ms) == "number" and press_max_ms > 0, "release chord: press_max_ms must be positive")
	return setmetatable({ pairs = pairs_bound, press_max_ms = press_max_ms, down_at = {}, pressed = {}, count = 0,
		clean = false }, M)
end

--- A modifier key went down.
--- @param key string Its physical id; a key no pair names still spoils a gesture.
--- @param now_ms number
function M:down(key, now_ms)
	if next(self.down_at) == nil then self.pressed, self.count, self.clean = {}, 0, true end
	self.down_at[key], self.pressed[key] = now_ms, true
	self.count = self.count + 1
end

--- A modifier key came up.
--- @param key string
--- @param now_ms number
--- @return table|nil pair The bound pair this release completes.
function M:up(key, now_ms)
	local since = self.down_at[key]
	if since == nil then return nil end
	self.down_at[key] = nil
	if now_ms - since > self.press_max_ms then self.clean = false end
	if next(self.down_at) ~= nil or not self.clean or self.count ~= 2 then return nil end
	for _, pair in ipairs(self.pairs) do
		if self.pressed[pair[1]] and self.pressed[pair[2]] then return pair end
	end
	return nil
end

--- Any other key went down, or a button or the wheel was used.
function M:spoil() self.clean = false end

return M
