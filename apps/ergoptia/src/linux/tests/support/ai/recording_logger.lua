--- tests/support/ai/recording_logger.lua

--- ==============================================================================
--- MODULE: Recording Logger
--- DESCRIPTION:
--- A logger that keeps every line of every level as "level tag message", for the
--- suites that assert what a module said and under which tag. It registers no
--- case itself.
--- ==============================================================================

local M = {}

--- Builds a logger appending to `lines`.
--- @param lines table Receives one string per call, in order.
--- @return table logger Answers every level name.
function M.new(lines)
	return setmetatable({}, { __index = function(_, level)
		return function(tag, format, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(format, ...)
		end
	end })
end

return M
