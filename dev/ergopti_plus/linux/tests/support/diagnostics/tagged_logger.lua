--- tests/support/diagnostics/tagged_logger.lua

--- ==============================================================================
--- MODULE: Tagged Logger Double (Linux diagnostics)
--- DESCRIPTION:
--- A central logger double that keeps the tag each line was written under, so a
--- test can pin the name a module logs as.
--- ==============================================================================

local M = {}

--- A logger recording "level|tag|formatted message" lines.
--- @return table logger, table lines
function M.new()
	local lines = {}
	local logger = {}
	for _, level in ipairs({ "debug", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			lines[#lines + 1] = level .. "|" .. tostring(tag) .. "|" .. string.format(format, ...)
		end
	end
	return logger, lines
end

return M
