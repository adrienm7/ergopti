--- tests/support/ai/install_outcome.lua

--- ==============================================================================
--- MODULE: Runtime Install Outcome (Linux tests)
--- DESCRIPTION:
--- Tells a live install test that the install it waits for has ended, and why.
--- The model page test waited 15 minutes for an install that had failed after
--- three seconds (CI run 51380628741, 2026-12-23), then said only that the AI
--- was not on.
--- ==============================================================================

local M = {}

--- How the install the engine runs has ended.
--- @param engine table { is_enabled(), runtime_pending() }.
--- @param state table The driver's install state { failure() }.
--- @return string|nil outcome "enabled", "failed", or nil while it runs.
--- @return string|nil failure The repair's closed error, for a failed one.
function M.read(engine, state)
	if engine.runtime_pending() then return nil end
	if engine.is_enabled() then return "enabled" end
	local failure = state.failure()
	if failure ~= nil then return "failed", failure end
	return nil
end

return M
