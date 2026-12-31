--- tests/support/core/ui/window_ports.lua

--- ==============================================================================
--- MODULE: Recording Ports of the Window Tests
--- DESCRIPTION:
--- The two doubles every window test needs: a logger that hands each formatted
--- line to the test, so a missing argument or a wrong level is seen, and the
--- check that a refused call blames its caller's line rather than the module's.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- The brand the shared title policy puts before a window's own title.
M.BRAND = require("core.fs._generated.app_dirs").macos.folder_name .. " — "

--- Builds a logger whose given levels are recorded.
--- @param levels table Level names, in any order.
--- @param sink function Receives (level, owner, formatted text).
--- @return table logger
function M.logger(levels, sink)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(levels) do
		logger[level] = function(owner, format, ...) sink(level, owner, string.format(format, ...)) end
	end
	return logger
end

--- Starts the record of one engine test: its ordered events and log lines, with
--- the recording logger and the real timing registry installed. The registry is
--- built beforehand, so its own log lines stay out of the record.
--- @param record table The test's own fields, completed with events and logs.
--- @return table record, function event Appends one event.
function M.start_record(record)
	record.events, record.logs = {}, {}
	package.loaded["core.logger.engine.logger"] = M.logger({ "debug", "info", "warn", "error" },
		function(level, owner, text) record.logs[#record.logs + 1] = { level, owner, text } end)
	helpers.provide_timings()
	return record, function(text) record.events[#record.events + 1] = text end
end

--- The levels logged, in order.
--- @param record table
--- @return table levels
function M.levels(record)
	local names = {}
	for index, entry in ipairs(record.logs) do names[index] = entry[1] end
	return names
end

--- Runs a call that must raise at its caller's line.
--- @param file string The caller's file name.
--- @param call function A function that makes the call and is not a tail call.
--- @return string message The message without its position.
function M.refusal(file, call)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false, "the call must raise")
	local raised_in, message = tostring(err):match("([^/\\]+):%d+: (.*)$")
	helpers.assert_eq(raised_in, file, "the error names the caller's line: " .. tostring(err))
	return message
end

return M
