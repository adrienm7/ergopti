--- tests/support/platform/focus_windows/session.lua

--- ==============================================================================
--- MODULE: Focused Window Test Session (Linux tests)
--- DESCRIPTION:
--- Runs one case with chosen modules replaced, then puts every one of them back,
--- and records the log lines a module writes.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- Runs a body while some package.loaded entries hold test values.
--- @param doubles table Module name -> value, false for « not loaded ».
--- @param body function Called with the arguments after it.
--- @return any What the body returned (first two values).
function M.with(doubles, body, ...)
	local names = {}
	for name in pairs(doubles) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	for name, value in pairs(doubles) do package.loaded[name] = value or nil end
	local ok, first, second = pcall(body, ...)
	restore()
	if not ok then error(first, 0) end
	return first, second
end

--- Loads a private copy of a module over some doubles, and leaves none of it cached.
--- @param name string Module name.
--- @param doubles table|nil As M.with() takes them.
--- @return table module
function M.load(name, doubles)
	return (M.with(doubles or {}, helpers.fresh_module, name))
end

--- A logger that keeps what is written.
--- @return table logger
--- @return table lines Array of { level, tag, text }, the words formatted.
function M.logger()
	local logger, lines = helpers.make_logger_stub(), {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, message, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(message, ...) }
		end
	end
	return logger, lines
end

--- The "level tag" of every recorded line, in order.
--- @param lines table As M.logger() returns it.
--- @return table
function M.written(lines)
	local out = {}
	for index, line in ipairs(lines) do out[index] = line.level .. " " .. line.tag end
	return out
end

return M
