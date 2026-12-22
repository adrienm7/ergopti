--- _shared/tests/lua/core/engine_cost_contracts.lua

--- ==============================================================================
--- MODULE: Shared Engine Cost Contracts
--- DESCRIPTION:
--- The contracts that bound what the shared engines cost, registered together:
--- a key in the hotstring matcher, a configuration text decoded again and an
--- entry of a hotstring catalogue. They count instructions and bytes, never time.
--- ==============================================================================

local M = {}

local CONTRACTS = {
	"tests.lua.hotstrings.matcher_key_cost_contract",
	"tests.lua.core.toml_decode_memo_contract",
	"tests.lua.core.toml_entry_reader_contract",
}

--- Registers every contract.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	for _, name in ipairs(CONTRACTS) do require(name).register(helpers) end
end

return M
