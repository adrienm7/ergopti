--- tests/support/menu/ui/program_compensation_world_mut.lua

--- ==============================================================================
--- MODULE: Private Program Compensation World
--- DESCRIPTION:
--- The starting point and the expected journals the program parameter
--- compensation tests share: an edit whose save was refused and whose inverse
--- has not run yet.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Program = require("tests.support.menu.ui.program_parameter_world_mut")

local ERROR = "error|menu.program_parameter_transaction|"
M.PENDING = ERROR .. "Private program compensation remains pending."
M.FENCED = ERROR .. "Private program compensation remains fenced because its preimage changed."
M.RECOVER = "admit:Private program recovery"
M.INVERSE = { "parameters-restore", "unassign:none", "publish", "replace-source", "checkpoint-restore" }

--- Names the log line of one unacknowledged step.
--- @param label string Step label.
--- @return string line
function M.refused(label) return ERROR .. "Private program " .. label .. " was not acknowledged." end

--- Builds a world whose published save was refused and whose inverse waits.
--- The live path is hidden while the save ran, so no inverse ran yet.
--- @param world table|nil Overrides.
--- @return table world World with empty journals and one retained debt.
function M.owed(world)
	world = Program.build(world)
	world.script.save = { act = true, value = false, hook = function() world.current_path = "/other" end }
	helpers.assert_eq(world.apply(), false)
	helpers.assert_eq(world.owner.pending(), true)
	world.current_path = nil
	world.clear()
	return world
end

--- Asserts that a retry is fenced before any inverse runs.
--- @param world table Owed world.
--- @param message string|nil Case name.
function M.assert_fenced(world, message)
	world.clear()
	helpers.assert_eq(world.owner.retry_restore(), false, message)
	helpers.assert_eq({ world.journal, world.logs }, { { M.RECOVER }, { M.FENCED, M.PENDING } }, message)
end

return M
