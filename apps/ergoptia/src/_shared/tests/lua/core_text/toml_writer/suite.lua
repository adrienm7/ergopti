--- _shared/tests/lua/core_text/toml_writer/suite.lua

--- ==============================================================================
--- MODULE: TOML Writer Suite
--- DESCRIPTION:
--- Replays every contract of the TOML writer, in one place for both Lua drivers.
--- ==============================================================================

local M = {}

local CONTRACTS = {
	"staging_contract",
	"sources_contract",
	"adapters_contract",
	"removal_contract",
	"documents_contract",
	"commits_contract",
	"registries_contract",
	"case_twins_contract",
	"journal_contract",
	"receipts_contract",
}

--- Registers every contract, in this order.
--- @param helpers table Driver test API.
function M.register(helpers)
	for _, name in ipairs(CONTRACTS) do
		require("tests.lua.core_text.toml_writer." .. name).register(helpers)
	end
end

return M
