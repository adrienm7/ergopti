--- _shared/tests/lua/core_text/toml_batch/suite.lua

--- ==============================================================================
--- MODULE: TOML Batch Suite
--- DESCRIPTION:
--- Replays every contract of the TOML batch writer, in one place for both Lua
--- drivers.
--- ==============================================================================

local M = {}

local CONTRACTS = {
	"lines_contract",
	"tables_contract",
	"numbers_contract",
	"policies_contract",
	"models_contract",
	"calls_contract",
	"sources_contract",
	"candidates_contract",
	"journals_contract",
	"inline_parents_contract",
	"line_edits_contract",
	"inline_folds_contract",
}

--- Registers every contract, in this order.
--- @param helpers table Driver test API.
function M.register(helpers)
	for _, name in ipairs(CONTRACTS) do
		require("tests.lua.core_text.toml_batch." .. name).register(helpers)
	end
end

return M
