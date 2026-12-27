--- tests/unit/shortcuts/engine/text_actions/wrap/surround_helpers.lua

--- ==============================================================================
--- MODULE: Parenthesis Surround Scenario Helpers
--- DESCRIPTION:
--- The steps and assertions both parenthesis surround test files drive against
--- the text action world.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local M = {}

M.BOTH = { "cmd+left", "(", "cmd+right", ")" }

function M.start(world)
	return world.text.surround_with_parens()
end

--- Starts a surround and lands its opening parenthesis.
function M.open(world)
	helpers.assert_eq(M.start(world), true)
	world.terminal(world.batches[1], "dispatched")
end

function M.close_last(world)
	world.terminal(world.batches[#world.batches], "dispatched")
end

--- Nothing is owed any more and exactly `typed` reached the application.
function M.assert_done(world, typed)
	helpers.assert_eq(world.typed, typed or M.BOTH)
	helpers.assert_eq(world.text.has_pending_text_action(), false)
	helpers.assert_eq(#world.armed(), 0)
end

function M.assert_logged(world, fragment)
	helpers.assert_true(World.logged(world, "error", fragment), "missing: " .. fragment)
end

return M
