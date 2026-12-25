--- tests/support/core/ui/recording_logger.lua

--- ==============================================================================
--- MODULE: Recording Logger (Linux tests)
--- DESCRIPTION:
--- Stands in for the logger of one module under test and keeps what it reports,
--- so a test can tell that a refusal was reported, at which level and how often.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.shim"

--- Installs the logger; the caller puts package.loaded back.
--- @param source string The module name every report must carry.
--- @return table reports Array of { level, text }.
function M.install(source)
	local reports = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(from, message, ...)
			assert(from == source, "the log names its module, not " .. tostring(from))
			reports[#reports + 1] = { level = level, text = message:format(...) }
		end
	end
	package.loaded[LOGGER] = logger
	return reports
end

--- The reports of one level, and the last of them.
--- @param reports table From install.
--- @param level string
--- @return number count
--- @return string|nil text
function M.of_level(reports, level)
	local count, text = 0, nil
	for _, report in ipairs(reports) do
		if report.level == level then count, text = count + 1, report.text end
	end
	return count, text
end

return M
