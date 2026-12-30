--- tests/support/core/task_log.lua

--- ==============================================================================
--- MODULE: Task Log Recorder
--- DESCRIPTION:
--- A logger double that keeps each line whole, for the adapters that start child
--- programs: the line is all that remains of a program nobody saw fail.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.MODULE = "core.logger.engine.logger"

--- Installs the recorder in place of the logger, for the current stub scope.
--- @return function take Answers "level tag: first line" of each record, then forgets them.
function M.install()
	local lines, logger = {}, helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "trace", "done" }) do
		logger[level] = function(tag, template, ...)
			lines[#lines + 1] = level .. " " .. tag .. ": " .. string.format(template, ...):match("^[^\n]*")
		end
	end
	package.loaded[M.MODULE] = logger
	return function()
		local taken = lines
		lines = {}
		return taken
	end
end

return M
