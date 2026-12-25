--- tests/support/ai/ollama_installer_world.lua

--- ==============================================================================
--- MODULE: Archive Installer Driver
--- DESCRIPTION:
--- Starts a path installation on its controlled fixture, answers one of its
--- steps and asserts a refusal that dispatched nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.load_module("ai.engine.ollama.archive_installer")

local M = {}

M.fixture = helpers.load_module("tests.support.ai.ollama_archive_fixture")

--- @return table f A fixture whose sources and installer are fresh.
function M.world(change)
	local f = M.fixture()
	if change then change(f) end
	f.operation = f.start()
	return f
end

--- @return table f A transaction whose step at `index` delivered `result` and retired.
function M.answered(index, result, change)
	local f = M.world(change)
	if index > 1 then f.through(index - 1) end
	f.calls[index].deliver(result)
	f.calls[index].retire()
	return f
end

--- Asserts a refusal that dispatched nothing and left nothing to retire.
function M.refused(f, reason)
	helpers.assert_eq(f.operation.result.ok, false)
	helpers.assert_eq(f.operation.result.error, reason)
	helpers.assert_eq(f.operation.started, false)
	helpers.assert_eq(f.operation:is_settled(), true)
	helpers.assert_eq(#f.calls, 0)
end

return M
