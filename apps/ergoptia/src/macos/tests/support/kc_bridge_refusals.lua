--- tests/support/kc_bridge_refusals.lua

--- ==============================================================================
--- MODULE: Refusals Of The Karabiner Ledger's File
--- DESCRIPTION:
--- Makes the system refuse one way of opening a file, and records what the
--- bridge under test writes to its log about it.
--- ==============================================================================

local M = {}

--- Answers every io.open of one mode during one call.
--- @param mode string The intercepted mode.
--- @param answer function fn(real_open, path) -> what io.open answers.
--- @param body function
function M.with_open(mode, answer, body)
	local real = io.open
	io.open = function(path, asked, ...)
		if asked == mode then return answer(real, path) end
		return real(path, asked, ...)
	end
	local ok, failure = pcall(body)
	io.open = real
	if not ok then error(failure, 0) end
end

--- Records the lines of these levels in the loaded logger.
--- @param levels string[]
--- @return string[] lines "level: text", filled as they are written.
function M.record(levels)
	local lines, logger = {}, package.loaded["core.logger.engine.logger"]
	for _, level in ipairs(levels) do
		logger[level] = function(_, message, ...)
			lines[#lines + 1] = level .. ": " .. string.format(message, ...)
		end
	end
	return lines
end

--- Counts a fragment in the recorded lines.
--- @return integer
function M.count(lines, fragment)
	local count, text, from = 0, table.concat(lines, "\n"), 1
	while true do
		local _, last = text:find(fragment, from, true)
		if not last then return count end
		count, from = count + 1, last + 1
	end
end

return M
