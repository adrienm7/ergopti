--- _shared/tests/lua/metrics/vault_quick.lua

--- Runs vault cases with a short derivation: its result is pinned by the RFC
--- vectors, and a case that opens several vaults would last seconds.

local M = {}

--- Calls a function while recovery codes derive in a few rounds.
--- @param body function
--- @param ... any Its arguments.
function M.run(body, ...)
	local Wrap = require("metrics.engine.privacy.vault_wrap")
	local iterations = Wrap.RECOVERY_ITERATIONS
	Wrap.RECOVERY_ITERATIONS = 4
	local ok, failure = pcall(body, ...)
	Wrap.RECOVERY_ITERATIONS = iterations
	if not ok then error(failure, 0) end
end

return M
