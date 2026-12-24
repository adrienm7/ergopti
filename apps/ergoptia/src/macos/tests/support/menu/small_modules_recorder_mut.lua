--- tests/support/menu/small_modules_recorder_mut.lua

--- ==============================================================================
--- MODULE: Small Menu Modules Recorder
--- DESCRIPTION:
--- A logger that keeps every formatted line, and a scope that swaps modules and
--- the hs global for one test body and restores them afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.builder_recorder_mut")

local M = {}

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- A logger whose lines read "<level> <module>: <message>", cut at the first
--- line break (a traceback names checkout paths).
--- @return table logger
--- @return function take Returns the lines so far and starts again.
function M.logger()
	local lines = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LEVELS) do
		logger[level] = function(source, message, ...)
			local text = select("#", ...) > 0 and string.format(message, ...) or message
			lines[#lines + 1] = level .. " " .. tostring(source) .. ": " .. tostring(text):match("^[^\n]*")
		end
	end
	return logger, function()
		local taken = lines
		lines = {}
		return taken
	end
end

-- Module swapping and the hs global are scoped the same way for every recorder.
M.with_modules, M.with_hs = Recorder.with_modules, Recorder.with_hs

return M
