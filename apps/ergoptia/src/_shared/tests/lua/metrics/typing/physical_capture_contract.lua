--- _shared/tests/lua/metrics/typing/physical_capture_contract.lua

--- ==============================================================================
--- MODULE: Physical Capture Contract
--- DESCRIPTION:
--- Every case of what lets a physical key press be kept, listed once for the
--- two drivers that replay them.
--- ==============================================================================

local M = {}

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	require("tests.lua.metrics.typing.physical_observation_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_context_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_subscription_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_accepted_context_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_authority_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_lease_policy_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_conjunction_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_conjunction_edge_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_lifecycle_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_lifecycle_edge_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_history_edge_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_coordinator_contract").register(helpers)
	require("tests.lua.metrics.typing.physical_permission_history_contract").register(helpers)
end

return M
