--- _shared/tests/lua/metrics/transfer/rules.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Rules
--- DESCRIPTION:
--- Registers the contracts of the transfer's ports, backup and service, the same
--- for both Lua drivers.
--- ==============================================================================

local M = {}

--- Registers the three contracts.
--- @param helpers table The driver's test helpers.
--- @param deps table { json } The driver's JSON codec.
function M.register(helpers, deps)
	require("tests.lua.metrics.transfer.transfer_ports_contract").register(helpers, deps)
	require("tests.lua.metrics.transfer.backup_ports_contract").register(helpers, deps)
	require("tests.lua.metrics.transfer.transfer_service_contract").register(helpers, deps)
end

return M
