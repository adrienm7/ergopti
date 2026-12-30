--- _shared/tests/lua/settings_scope/scope_transaction/scope_transaction_mutation_contract.lua

--- ==============================================================================
--- MODULE: Scoped Configuration Transaction Boundary Contract
--- DESCRIPTION:
--- Replays the scope transaction on an in-memory disk with every port logged. Each
--- vector states the whole trace of a request (plans, preparations, runtime calls,
--- conditional writes) and the exact refusal of each step that can fail, then what
--- its compensation did, in which order, and what it still owes.
--- ==============================================================================

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	require("tests.lua.settings_scope.scope_transaction.requests")(helpers)
	require("tests.lua.settings_scope.scope_transaction.compensation")(helpers)
	require("tests.lua.settings_scope.scope_transaction.second_files")(helpers)
	require("tests.lua.settings_scope.scope_transaction.unchanged")(helpers)
	require("tests.lua.settings_scope.scope_transaction.edits")(helpers)
end
