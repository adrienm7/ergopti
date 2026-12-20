--- _shared/diagnostics/engine/test_progress.lua

--- ==============================================================================
--- MODULE: Test Progress (Shared)
--- DESCRIPTION:
--- The live progress line of a Debug test that announced how long it takes:
--- « Test 3/8 — about 6 s left ». The remaining time comes from the same plan
--- the announcement was made from, one planned duration per step, so the line
--- and the announcement cannot disagree. macOS and Linux share this body; the
--- Windows driver has its AutoHotkey twin (windows/diagnostics/engine/test_progress.ahk),
--- and both replay _shared/tests/corpus/diagnostics/test_progress_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. Pure: a plan, the steps done and the time spent in the current step in,
---    numbers and text out. The caller owns the clock and the display.
--- 2. A step that overruns its plan holds its own share at zero instead of
---    going negative, and the line never reads « 0 s » while a step remains.
--- ==============================================================================

local M = {}

--- Splits an announced total into equal whole-millisecond steps; the first
--- steps take the remainder, so the plan adds up to the total exactly.
--- @param total_ms integer The announced duration.
--- @param count integer The number of steps, at least one.
--- @return table plan One planned duration per step.
function M.even_plan(total_ms, count)
	assert(type(total_ms) == "number" and total_ms >= 0 and total_ms == math.floor(total_ms),
		"test progress: the total must be whole milliseconds")
	assert(type(count) == "number" and count >= 1 and count == math.floor(count),
		"test progress: a plan needs at least one step")
	local base = math.floor(total_ms / count)
	local extra = total_ms - base * count
	local plan = {}
	for index = 1, count do plan[index] = base + (index <= extra and 1 or 0) end
	return plan
end

--- Refuses a plan or a position the line cannot be computed from.
local function check(plan, done, elapsed_ms)
	assert(type(plan) == "table" and #plan >= 1, "test progress: a plan needs at least one step")
	for _, step in ipairs(plan) do
		assert(type(step) == "number" and step >= 0, "test progress: a planned duration is negative")
	end
	assert(type(done) == "number" and done >= 0 and done == math.floor(done), "test progress: bad step count")
	assert(type(elapsed_ms) == "number" and elapsed_ms >= 0, "test progress: bad elapsed time")
end

--- The planned time left: the steps not started, plus what the current step
--- has left of its own plan (never below zero).
--- @param plan table One planned duration per step, in milliseconds.
--- @param done integer Steps finished.
--- @param elapsed_ms number Time spent in the current step.
--- @return number remaining_ms
function M.remaining_ms(plan, done, elapsed_ms)
	check(plan, done, elapsed_ms)
	if done >= #plan then return 0 end
	local remaining = math.max(0, plan[done + 1] - elapsed_ms)
	for index = done + 2, #plan do remaining = remaining + plan[index] end
	return remaining
end

--- The whole seconds the line shows: rounded up, and at least one while a
--- step remains.
--- @param plan table
--- @param done integer
--- @param elapsed_ms number
--- @return integer seconds
function M.seconds_left(plan, done, elapsed_ms)
	if done >= #plan then
		check(plan, done, elapsed_ms)
		return 0
	end
	return math.max(1, math.ceil(M.remaining_ms(plan, done, elapsed_ms) / 1000))
end

--- The progress line. A plan of several steps names the current one
--- (test_progress.step_left), a single step only the time (test_progress.left).
--- @param translate function key → localized text with {1}-style slots.
--- @param plan table
--- @param done integer
--- @param elapsed_ms number
--- @return string line
function M.text(translate, plan, done, elapsed_ms)
	local seconds = M.seconds_left(plan, done, elapsed_ms)
	local values, key
	if #plan > 1 then
		key, values = "test_progress.step_left", { math.min(done + 1, #plan), #plan, seconds }
	else
		key, values = "test_progress.left", { seconds }
	end
	local template = translate(key)
	assert(type(template) == "string" and template ~= "", "test progress: no text for " .. key)
	return (template:gsub("{(%d)}", function(slot)
		local value = values[tonumber(slot)]
		return value ~= nil and string.format("%d", value) or nil
	end))
end

return M
