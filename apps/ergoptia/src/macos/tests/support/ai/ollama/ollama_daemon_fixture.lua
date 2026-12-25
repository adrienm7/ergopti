--- tests/support/ai/ollama/ollama_daemon_fixture.lua

--- ==============================================================================
--- MODULE: Ollama Daemon Fixture
--- DESCRIPTION:
--- A supervised daemon start over the Ollama world and the settlement its
--- supervisor received.
--- ==============================================================================

local M = {}
local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.api.ollama.world")

--- A supervised start request.
--- @param overrides table|nil
--- @return table options { on_settled, is_authorized, on_acquired, settled }.
function M.supervised(overrides)
	local settled = World.recorder()
	local options = { on_settled = settled.fn, settled = settled, is_authorized = function() return true end }
	for key, value in pairs(overrides or {}) do options[key] = value end
	return options
end

--- The settlement a supervisor received, as { committed, reason }.
--- @param options table
--- @return table|nil outcome nil when it received none.
function M.outcome(options)
	helpers.assert_true(#options.settled.calls <= 1, "a supervisor is settled once")
	local call = options.settled.calls[1]
	return call and { call[1], call[2] } or nil
end

return M
