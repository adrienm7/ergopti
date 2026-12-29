--- tests/unit/keyboard/engine/config/tap_hold_file_log.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold File Module Says
--- DESCRIPTION:
--- Runs a test on tap_hold.engine.file with no shipped data read yet, and keeps
--- each line it logs, as "<level> <tag> <text>".
--- ==============================================================================

local M = {}

local LEVELS = { "warn", "error", "info" }

--- @param body function body(File, lines): the module, and the lines said so far.
function M.with_file(body)
	local Logger = require("core.logger.engine.logger")
	local File = require("tap_hold.engine.file")
	local lines, real = {}, {}
	for _, level in ipairs(LEVELS) do
		real[level] = Logger[level]
		Logger[level] = function(tag, text, ...)
			table.insert(lines, table.concat({ level, tag, text:format(...) }, " "))
		end
	end
	require("settings.engine.migration.outdated").reset_for_tests()
	File._reset_for_test()
	local ran, failure = xpcall(body, debug.traceback, File, lines)
	for level, original in pairs(real) do Logger[level] = original end
	File._reset_for_test()
	assert(ran, failure)
end

--- The lines that hold `text`.
--- @param lines table
--- @param text string
--- @return integer
function M.count(lines, text)
	local found = 0
	for _, line in ipairs(lines) do
		if line:find(text, 1, true) then found = found + 1 end
	end
	return found
end

return M
