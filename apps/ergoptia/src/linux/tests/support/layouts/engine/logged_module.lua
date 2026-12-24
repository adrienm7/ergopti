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

--- Loads a fresh module whose log is kept.
--- @param name string Dotted module name.
--- @param doubles table|nil Other modules replaced while it loads.
--- @return table module
--- @return table logged { info, warn, error } -> the lines of that level, formatted.
function M.load(name, doubles)
	local logged, logger = { info = {}, warn = {}, error = {} }, helpers.make_logger_stub()
	for level, lines in pairs(logged) do
		logger[level] = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
	end
	local replaced = { ["core.logger.engine.shim"] = logger }
	for key, double in pairs(doubles or {}) do replaced[key] = double end
	return M.with(replaced, function() return helpers.fresh_module(name) end), logged
end

return M
