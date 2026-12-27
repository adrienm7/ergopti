--- tests/unit/shortcuts/engine/text_actions/wrap/r2b_wrap_helpers.lua

--- ==============================================================================
--- MODULE: Wrap Selection Rollback Helpers
--- DESCRIPTION:
--- The wrap request and the assertions the rollback cases share, against the
--- text action world.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local M = {}

--- Asks for the word selection to be wrapped in parentheses.
function M.wrap(world)
	return world.text.wrap_selection("word", "(", ")")
end

--- The user's clipboard is back and nothing is owed any more.
function M.assert_restored(world)
	helpers.assert_eq(world.clipboard, world.initial)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
end

--- One deferred error diagnostic holds the fragment.
function M.reported(world, fragment)
	world.run_deferred()
	helpers.assert_true(World.logged(world, "error", fragment), "missing: " .. fragment)
end

return M
