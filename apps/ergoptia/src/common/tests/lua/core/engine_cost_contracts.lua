--- common/tests/lua/core/engine_cost_contracts.lua

--- ==============================================================================
--- MODULE: Shared Engine Cost Contracts
--- DESCRIPTION:
--- The contracts that bound what the shared code costs, registered together:
--- a key in the hotstring matcher, a configuration text decoded again, an entry of
--- a hotstring catalogue, a page being opened and a signature. None of them reads a clock.
--- ==============================================================================

local M = {}

local CONTRACTS = {
	"tests.lua.hotstrings.matcher.key_cost_contract",
	"tests.lua.core_text.toml_decode_memo_contract",
	"tests.lua.core_text.toml_entry_reader_contract",
	"tests.lua.core_ui.webview_page_contract",
	"tests.lua.core_fs.rsa_signature_cost_contract",
}

--- Registers every contract.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	for _, name in ipairs(CONTRACTS) do require(name).register(helpers) end
end

return M
