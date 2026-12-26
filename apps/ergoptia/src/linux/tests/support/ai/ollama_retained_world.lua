--- tests/support/ai/ollama_retained_world.lua

--- ==============================================================================
--- MODULE: Retained Installer Driver
--- DESCRIPTION:
--- Starts a retained installation on its controlled fixture, runs it to a step
--- and asserts how it ended.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.load_module("ai.engine.ollama.archive_installer")
local fixture = helpers.load_module("tests.support.ai.ollama_retained_fixture")

local M = {}

--- @param change function|nil change(f) before the transaction starts.
--- @return table f A started retained transaction.
function M.world(change)
	local f = fixture()
	if change then change(f) end
	f.start()
	return f
end

--- @return table f A transaction run up to the step at `index`, not yet answered.
function M.at(index, change)
	local f = M.world(change)
	if index > 1 then f.through(index - 1) end
	return f
end

function M.settle(f, index)
	local call = f.calls[index or #f.calls]
	call.deliver()
	call.retire()
end

--- Asserts the reason, the settlement and the debt of a finished transaction.
function M.ended(f, reason, debt)
	helpers.assert_eq(f.operation.result.error, reason)
	helpers.assert_eq(f.operation.cleanup_error, debt)
	helpers.assert_eq(f.operation:is_settled(), debt == nil)
end

return M
