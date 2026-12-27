--- _shared/tests/lua/metrics/transfer/transfer_rules.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Rules
--- DESCRIPTION:
--- Registers the contracts of the statistics transfer, of the daily copy and of
--- the vault commands around them, the same for both Lua drivers.
--- ==============================================================================

local M = {}

--- Registers every contract.
--- @param helpers table Test helpers of the driver suite.
--- @param aes table { encrypt, decrypt } The driver's AES.
function M.register(helpers, aes)
	local json = { json = require("core.text.engine.json") }
	require("tests.lua.metrics.transfer.transfer_ports_contract").register(helpers, json)
	require("tests.lua.metrics.transfer.backup_ports_contract").register(helpers, json)
	require("tests.lua.metrics.transfer.transfer_service_contract").register(helpers, json)
	require("tests.lua.metrics.transfer.unreadable_sources_contract").register(helpers, json)
	require("tests.lua.metrics.transfer.vault_refusals_contract").register(helpers)
	require("tests.lua.metrics.transfer.vault_transfer_contract").register(helpers,
		{ aes = aes, random = require("core.crypto.engine.random_source").bytes })
end

return M
