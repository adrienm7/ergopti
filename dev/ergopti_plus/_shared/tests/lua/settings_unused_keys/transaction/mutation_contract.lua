--- _shared/tests/lua/settings_unused_keys/transaction/mutation_contract.lua

--- ==============================================================================
--- MODULE: Unused Configuration Keys Transaction Contract
--- DESCRIPTION:
--- Follows one cleanup from the captured selection to the published bytes on
--- virtual files: the exact order of native requests, every result and log
--- line, the selections refused before or after the backup, and what the menu
--- action asks, shows and answers for each outcome.
--- ==============================================================================

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	require("tests.lua.settings_unused_keys.transaction.publication_contract")(helpers)
	require("tests.lua.settings_unused_keys.transaction.selection_contract")(helpers)
	require("tests.lua.settings_unused_keys.transaction.menu_contract")(helpers)
end
