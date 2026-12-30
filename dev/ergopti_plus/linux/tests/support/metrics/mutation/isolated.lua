--- tests/support/metrics/mutation/isolated.lua

--- ==============================================================================
--- MODULE: Isolated Module Fixture
--- DESCRIPTION:
--- Loads one module over stand-ins for what it requires, records what it logs,
--- and puts the module cache and the logger back afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LEVELS = { "debug", "info", "warn", "error", "success", "start" }

--- Records every log call while the body runs, as "level message [tag]".
--- @param body function Receives the list of lines.
function M.logged(body)
	local Logger = require("core.logger.engine.shim")
	local lines, saved = {}, {}
	for _, level in ipairs(LEVELS) do
		saved[level] = Logger[level]
		Logger[level] = function(tag, message, ...)
			local formatted, text = pcall(string.format, message, ...)
			lines[#lines + 1] = level .. " " .. (formatted and text or tostring(message)) .. " [" .. tostring(tag) .. "]"
		end
	end
	local ok, failure = pcall(body, lines)
	for level, original in pairs(saved) do Logger[level] = original end
	if not ok then error(failure, 0) end
end

--- The lines of one level that hold a text.
function M.count(lines, level, text)
	local found = 0
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " and line:find(text or "", #level + 2, true) then found = found + 1 end
	end
	return found
end

--- Loads `name` anew over the stand-ins, and hands it with its log to the body.
--- @param name string Module to load.
--- @param stubs table module name -> the stand-in its requires answer.
--- @param body function (module, lines)
function M.with(name, stubs, body)
	local names = { name }
	for stub in pairs(stubs) do names[#names + 1] = stub end
	local restore = helpers.keep_loaded(names)
	for stub, value in pairs(stubs) do package.loaded[stub] = value end
	package.loaded[name] = nil
	local ok, failure = pcall(M.logged, function(lines) body(require(name), lines) end)
	restore()
	if not ok then error(failure, 0) end
end

return M
