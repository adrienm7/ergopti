--- tests/support/logger_capture.lua

--- ==============================================================================
--- MODULE: Logger Capture
--- DESCRIPTION:
--- Collects what the central logger is told while one call runs, so a test can
--- require the line a field log is read for, then puts the logger back.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")

local LEVELS = { "debug", "info", "warn", "error", "start", "success" }

--- Runs body and returns the lines logged, each "level tag message".
--- @param body function
--- @return table lines
return function(body)
	local lines, saved = {}, {}
	for _, level in ipairs(LEVELS) do
		saved[level] = Logger[level]
		Logger[level] = function(tag, format, ...)
			lines[#lines + 1] = level .. " " .. tostring(tag) .. " " .. string.format(tostring(format), ...)
		end
	end
	local ok, err = pcall(body)
	for _, level in ipairs(LEVELS) do Logger[level] = saved[level] end
	if not ok then error(err, 0) end
	return lines
end
