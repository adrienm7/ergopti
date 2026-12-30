--- tests/support/ai/engine/runtime/recording_logger.lua

--- ==============================================================================
--- MODULE: Recording Logger Double
--- DESCRIPTION:
--- A logger that keeps each formatted line, so a case counts what was reported.
--- ==============================================================================

local M = {}

--- Builds the double and gives the world its `logged` counter.
--- @param world table Receives logged(level, text): the lines of a level holding a text.
--- @return table logger Every variant records its line.
function M.attach(world)
	local lines = {}
	function world.logged(level, text)
		local count = 0
		for _, line in ipairs(lines) do
			if line.level == level and line.text:find(text, 1, true) then count = count + 1 end
		end
		return count
	end
	return setmetatable({}, { __index = function(_, level)
		return function(_, message, ...)
			lines[#lines + 1] = { level = level, text = select("#", ...) > 0 and message:format(...) or message }
		end
	end })
end

return M
