--- tests/support/metrics/engine/captured_log.lua

--- What the loaded modules write through the current logger stub.
local M = {}

--- Keeps every message of the given logger levels, formatted, in order.
--- @param ... string Level names.
--- @return table lines
function M.record(...)
	local lines = {}
	for _, level in ipairs({ ... }) do
		package.loaded["core.logger.engine.logger"][level] = function(_, message, ...)
			lines[#lines + 1] = string.format(message, ...)
		end
	end
	return lines
end

--- The same, each message after the name of its level.
--- @param ... string Level names.
--- @return table lines
function M.record_levels(...)
	local lines = {}
	for _, level in ipairs({ ... }) do
		package.loaded["core.logger.engine.logger"][level] = function(_, message, ...)
			lines[#lines + 1] = level .. ": " .. string.format(message, ...)
		end
	end
	return lines
end

return M
