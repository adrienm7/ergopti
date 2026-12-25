--- tests/support/onboarding/mutation_log.lua

--- ==============================================================================
--- MODULE: Recording Logger For Onboarding Tests
--- DESCRIPTION:
--- A logger double that keeps every line with its level and tag, so a test can
--- assert the whole diagnostic trail of one behaviour, and the message a
--- refused call raises.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- Builds a recording logger.
--- @return table logger The double to install as core.logger.engine.logger.
--- @return table lines Lines in emission order, "level|tag|message".
function M.new()
	local lines = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			lines[#lines + 1] = level .. "|" .. tag .. "|" .. string.format(format, ...)
		end
	end
	return logger, lines
end

--- Returns the lines of one level.
--- @param lines table Recorded lines.
--- @param level string Level name.
--- @return table matching
function M.level(lines, level)
	local matching = {}
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. "|" then matching[#matching + 1] = line end
	end
	return matching
end

--- Runs a call that must raise and returns its message.
--- @param fn function Call expected to raise.
--- @return string message
function M.raised(fn)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, "the call had to raise")
	return tostring(err)
end

return M
