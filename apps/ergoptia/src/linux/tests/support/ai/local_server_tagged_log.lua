--- tests/support/ai/local_server_tagged_log.lua

--- ==============================================================================
--- MODULE: Tagged Log Double
--- DESCRIPTION:
--- Reloads a subject over a logger that keeps the level, tag and formatted text
--- of every line. Call it inside a world that restores the shim and the subject.
--- ==============================================================================

local M = {}

--- Reloads the subject over a fresh recording logger.
--- @param subject string Module name.
--- @return table module
--- @return table lines Array of { level, tag, text }, in the order logged.
function M.reload(subject)
	local lines = {}
	package.loaded["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, level)
		return function(tag, message, ...)
			lines[#lines + 1] = { level = level, tag = tag,
				text = select("#", ...) > 0 and message:format(...) or message }
		end
	end })
	package.loaded[subject] = nil
	return require(subject), lines
end

return M
