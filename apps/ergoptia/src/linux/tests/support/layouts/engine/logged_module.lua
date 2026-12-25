--- tests/support/layouts/engine/logged_module.lua

--- ==============================================================================
--- MODULE: Logged Module Loader
--- DESCRIPTION:
--- Loads a fresh copy of a module whose notices and failures are kept, so a test
--- can say that a failure was reported, at which level, and that a success was
--- not. The module cache is left as it was found.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- Runs a body while some modules are replaced.
--- @param doubles table Module name -> replacement.
--- @param body function
--- @return any ... What the body returned, up to two values.
function M.with(doubles, body)
	local previous = {}
	for name, double in pairs(doubles) do previous[name], package.loaded[name] = package.loaded[name], double end
	local ok, first, second = pcall(body)
	for name in pairs(doubles) do package.loaded[name] = previous[name] end
	if not ok then error(first, 0) end
	return first, second
end

-- Every level a module logs at.
local LEVELS = { "trace", "debug", "info", "start", "done", "success", "warn", "error" }

--- A logger that keeps each line by level. A line without its module's tag
--- cannot be traced back to it, so one is refused.
--- @return table logger
--- @return table logged level -> the lines of that level, formatted.
function M.logger()
	local logger, logged = helpers.make_logger_stub(), {}
	for _, level in ipairs(LEVELS) do
		local lines = {}
		logged[level] = lines
		logger[level] = function(tag, format, ...)
			if type(tag) ~= "string" or tag == "" then error("a log line names no module", 0) end
			lines[#lines + 1] = string.format(format, ...)
		end
	end
	return logger, logged
end

--- How many lines each named level kept.
--- @param logged table
--- @param ... string Levels.
--- @return table counts In the order asked.
function M.counts(logged, ...)
	local counts = {}
	for index, level in ipairs({ ... }) do counts[index] = #logged[level] end
	return counts
end

--- Loads a fresh module whose log is kept.
--- @param name string Dotted module name.
--- @param doubles table|nil Other modules replaced while it loads.
--- @return table module
--- @return table logged M.logger's lines.
function M.load(name, doubles)
	local logger, logged = M.logger()
	local replaced = { ["core.logger.engine.shim"] = logger }
	for key, double in pairs(doubles or {}) do replaced[key] = double end
	return M.with(replaced, function() return helpers.fresh_module(name) end), logged
end

return M
