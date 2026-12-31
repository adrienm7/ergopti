--- common/metrics/engine/system/presence.lua

--- ==============================================================================
--- MODULE: Presence
--- DESCRIPTION:
--- Decides when the application in front stops counting because nobody uses the
--- computer. macOS and Linux run this file; codegen-metrics-presence.cjs writes
--- it as AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. One pause, not each silence: reading a page touches neither keyboard nor
---    pointer, so the time counts until the pause has lasted the chosen delay.
---    The delay itself stays counted, as nobody can say when the reading ended.
--- 2. A video counts: a program that keeps the screen on for its reader is asked
---    for only when the delay is over, and its answer is worth one more delay. A
---    system is therefore asked once in five minutes, never at each tick.
--- 3. Away, only an input brings back: a program that lights the screen of an
---    empty room is not somebody.
--- ==============================================================================

local M = {}

--- @class Presence
--- @field alive_ms integer
--- @field away boolean

--- Somebody at this instant.
--- @param now_ms integer
--- @return Presence
function M.here(now_ms)
	return { alive_ms = now_ms, away = false } --- @type Presence
end

--- Notes the last input, the only sign that needs no question.
--- @param presence Presence
--- @param now_ms integer
--- @param idle_ms integer Since the last key, click or movement.
function M.note_input(presence, now_ms, idle_ms)
	local alive_ms = now_ms - idle_ms
	if alive_ms > presence.alive_ms then presence.alive_ms = alive_ms end
end

--- Whether the pause has lasted as long as the user chose; never does with zero.
--- @param presence Presence
--- @param now_ms integer
--- @param pause_minutes integer
--- @return boolean
local function is_over(presence, now_ms, pause_minutes)
	return pause_minutes > 0 and now_ms - presence.alive_ms >= pause_minutes * 60000
end

--- Whether the system must now say if a program keeps the screen on.
--- @param presence Presence
--- @param now_ms integer
--- @param pause_minutes integer
--- @return boolean
function M.must_ask(presence, now_ms, pause_minutes)
	return not presence.away and is_over(presence, now_ms, pause_minutes)
end

--- Settles whether somebody is there.
--- @param presence Presence
--- @param now_ms integer
--- @param pause_minutes integer
--- @param shown boolean Whether a program keeps the screen on, as must_ask wanted to know.
--- @return boolean Whether it changed.
function M.settle(presence, now_ms, pause_minutes, shown)
	if shown and not presence.away then presence.alive_ms = now_ms end
	local away = is_over(presence, now_ms, pause_minutes)
	local changed = away ~= presence.away
	presence.away = away
	return changed
end

return M
