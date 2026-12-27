--- tests/unit/updater/engine/updater_log_fixture.lua

--- ==============================================================================
--- MODULE: Updater Log Fixture (macOS)
--- DESCRIPTION:
--- A recording stand-in for the central logger, so a test can state which line
--- the updater writes, at which severity and with which values.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LEVELS = { "trace", "debug", "info", "start", "success", "done", "warn", "error" }

--- Builds a logger stub that records every written line.
--- @return table logger The stub.
--- @return table lines Entries { level, tag, text }.
function M.recorder()
	local logger, lines = helpers.make_logger_stub(), {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, message, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end
	return logger, lines
end

--- Returns the texts written at one severity.
--- @param lines table Recorded lines.
--- @param level string Severity.
--- @return table texts
function M.texts(lines, level)
	local texts = {}
	for _, line in ipairs(lines) do
		if line.level == level then texts[#texts + 1] = line.text end
	end
	return texts
end

--- Runs a case with fresh modules and a recording logger in the logger's place.
--- @param modules table Module names the case loads afresh.
--- @param case function fn(lines).
function M.with_recorded_log(modules, case)
	local names = { "core.logger.engine.logger" }
	for _, name in ipairs(modules) do names[#names + 1] = name end
	helpers.with_stub_scope(names, function()
		local logger, lines = M.recorder()
		package.loaded["core.logger.engine.logger"] = logger
		case(lines)
	end)
end

return M
