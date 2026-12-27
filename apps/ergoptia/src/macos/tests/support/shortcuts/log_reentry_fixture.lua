--- tests/support/shortcuts/log_reentry_fixture.lua

--- ==============================================================================
--- MODULE: Log Reentry Fixture Support
--- DESCRIPTION:
--- Runs one native event from inside a log call, the last boundary a module
--- crosses before it answers its caller.
--- ==============================================================================

local M = {}

--- Runs one action the first time a log line of this level contains the fragment.
--- The scenario's stub scope drops the patched logger with its other doubles.
--- @param level string Logger method to watch.
--- @param fragment string Plain text the formatted line must contain.
--- @param action function Event to deliver.
function M.once_logged(level, fragment, action)
	local logger = package.loaded["core.logger.engine.logger"]
	local record = logger[level]
	local done = false
	logger[level] = function(tag, format, ...)
		record(tag, format, ...)
		if not done and string.format(format, ...):find(fragment, 1, true) then
			done = true
			action()
		end
	end
end

return M
