--- tests/support/core/module_doubles.lua

--- ==============================================================================
--- MODULE: Module Doubles
--- DESCRIPTION:
--- Loads one module afresh over a set of doubles for the modules it requires,
--- runs a case, then puts every cached module back, whether the case passed or
--- raised.
--- ==============================================================================

local M = {}

--- Runs a case against a freshly loaded module.
--- @param name string The module under test.
--- @param doubles table Module name to double.
--- @param body function Receives the freshly loaded module.
function M.run(name, doubles, body)
	local saved, previous = {}, package.loaded[name]
	for double_name, double in pairs(doubles) do
		saved[double_name] = package.loaded[double_name]
		package.loaded[double_name] = double
	end
	package.loaded[name] = nil
	local ok, err = xpcall(function() body(require(name)) end, debug.traceback)
	package.loaded[name] = previous
	for double_name in pairs(doubles) do package.loaded[double_name] = saved[double_name] end
	if not ok then error(err, 0) end
end

--- A logger double recording { level, message, tag } for each call.
--- @param log table Receives the records.
--- @param levels table Level names to provide.
--- @return table logger
function M.logger(log, levels)
	local logger = {}
	for _, level in ipairs(levels) do
		logger[level] = function(tag, format, ...) log[#log + 1] = { level, format:format(...), tag } end
	end
	return logger
end

--- The messages recorded at one level.
--- @param log table Records of M.logger.
--- @param level string
--- @return table messages
function M.messages(log, level)
	local found = {}
	for _, line in ipairs(log) do if line[1] == level then found[#found + 1] = line[2] end end
	return found
end

return M
