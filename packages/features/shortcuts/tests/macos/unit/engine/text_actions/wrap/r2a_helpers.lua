--- tests/unit/shortcuts/engine/text_actions/wrap/r2a_helpers.lua

--- ==============================================================================
--- MODULE: Plain Paste And Surround Edge Helpers
--- DESCRIPTION:
--- The steps and assertions the edge-case plain paste and surround test files
--- share on top of the text action world.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local M = {}

--- A plain paste driven up to the restore timer of its completed Cmd+V.
function M.until_restore(world)
	helpers.assert_eq(world.text.paste_as_plain_text(), true)
	world.fire()
	world.complete("complete")
end

--- The user's clipboard is back and nothing is owed.
function M.assert_restored(world)
	helpers.assert_eq(world.clipboard, world.initial)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
	helpers.assert_eq(#world.armed(), 0)
end

--- Number of recorded log lines of any level holding a fragment.
function M.count(world, fragment)
	local total = 0
	for _, line in ipairs(world.logs) do
		if line.text:find(fragment, 1, true) then total = total + 1 end
	end
	return total
end

function M.assert_logged(world, fragment)
	helpers.assert_true(M.count(world, fragment) > 0, "missing: " .. fragment)
end

function M.assert_silent(world, fragment)
	helpers.assert_eq(M.count(world, fragment), 0, "unexpected: " .. fragment)
end

--- Makes the retry timer a half-acquired native handle and refuses its rollback.
--- @param world table Text action world.
--- @param before integer Timers acquired normally first.
--- @return table holder Its `handle` field is set once the scheduler is called.
function M.half_timer(world, before)
	local holder = {}
	world.plan.after = {}
	for index = 1, before do world.plan.after[index] = true end
	world.plan.after[before + 1] = function(timer)
		holder.handle = timer.handle
		return timer.handle
	end
	world.plan.cancel = { "false" }
	return holder
end

M.World = World

return M
