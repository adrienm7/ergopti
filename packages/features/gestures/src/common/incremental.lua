--- _shared/gestures/engine/incremental.lua

--- ==============================================================================
--- MODULE: Incremental Swipe Steps — Shared Lua Implementation
--- DESCRIPTION:
--- How many actions an incremental swipe has earned over the distance it
--- travelled, and how far it must come back before it counts as a reversal.
--- The macOS engine (gestures/engine/engine.lua) and the Linux gesture manager
--- (gestures/engine/manager.lua) both count through this module, in
--- millimetres of travel on the pad: the macOS trackpad reports them, and the
--- Linux decoder converts evdev units with the resolution the device reports.
---
--- FEATURES & RATIONALE:
--- 1. The first action fires once the swipe has travelled FIRST_STEP, the
---    shared swipe minimum, so it runs the moment the swipe is recognised and
---    a short deliberate swipe is never lost; each further action needs one
---    more step (the slot's sensitivity, 20 to 25 mm by default), so a normal
---    swipe runs one action and only a long sweep runs more. A step smaller
---    than FIRST_STEP fires its first action after one step.
--- 2. The count only grows within one swipe: an engine holds the actions it
---    fired when the distance shrinks, so drift never takes one back or earns
---    it twice; a real reversal is measured from the last fire and needs half
---    a step, so lift-off drift back never fires the opposite action.
--- ==============================================================================

local M = {}

-- Travel before the first action of an incremental swipe: the shared swipe
-- minimum of three fingers or more ([gestures] incremental_first_step_mm and
-- swipe_minimum_mm). It was 4.0, which with the former 3.5 mm default step
-- made a short swipe run nothing (maintainer, 2026-12-03).
M.FIRST_STEP = 1.5

-- Bound on the synchronous work of a single touch frame. A normal full swipe
-- travels about 15 to 45 units, so even at the smallest supported step of 1
-- it remains well below this guard. An implausible sensor jump is rejected,
-- not truncated.
M.MAX_ACTIONS_PER_FRAME = 100

--- Counts the incremental actions a swipe has earned over a distance.
--- @param distance number Absolute travel along the swipe axis.
--- @param step number Distance per action after the first (the sensitivity).
--- @return integer steps
function M.steps(distance, step)
	if type(distance) ~= "number" or distance ~= distance or distance < 0 or distance == math.huge then
		error("incremental distance must be a finite non-negative number")
	end
	if type(step) ~= "number" or step ~= step or step <= 0 or step == math.huge then
		error("incremental step must be a finite positive number")
	end
	local first = math.min(M.FIRST_STEP, step)
	if distance < first then return 0 end
	local count = (distance - first) / step
	if count == math.huge then error("incremental action count is not finite") end
	return 1 + math.floor(count)
end

--- Distance a swipe must come back from its last action before it counts as a
--- reversal: half the step, so lift-off drift neither reverses a swipe nor,
--- through the rebase, fires the opposite action. Half the first step was
--- 0.75 mm once the first step became the swipe minimum, and drift of two or
--- three millimetres back would have run the opposite action.
--- @param step number Distance per action after the first (the sensitivity).
--- @param floor number Smallest reversal distance the engine accepts.
--- @return number distance
function M.reverse_min(step, floor)
	return math.max(floor, step / 2)
end

return M
