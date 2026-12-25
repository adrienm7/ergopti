--- tests/support/ai/agt_log_fixture.lua

--- ==============================================================================
--- MODULE: Recording Logger Fixture
--- DESCRIPTION:
--- A logger double that keeps every formatted line with its level and module
--- tag, for tests whose observable outcome is a refusal reason or a level.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- Builds a logger recording into the returned list.
--- @return table logger, table lines Array of { level, tag, text }.
function M.new()
	local logger, lines = helpers.make_logger_stub(), {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, fmt, ...)
			-- string.format raising here would be a real defect of the call site
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(fmt, ...) }
		end
	end
	return logger, lines
end

--- Returns the first line of a level holding a text.
--- @param lines table
--- @param level string
--- @param text string Plain text.
--- @return table|nil line
function M.find(lines, level, text)
	for _, line in ipairs(lines) do
		if line.level == level and line.text:find(text, 1, true) then return line end
	end
	return nil
end

--- Counts the lines of a level.
--- @return number
function M.count(lines, level)
	local n = 0
	for _, line in ipairs(lines) do
		if line.level == level then n = n + 1 end
	end
	return n
end

return M
