--- tests/support/settings/module_doubles.lua

--- ==============================================================================
--- MODULE: Settings Module Doubles
--- DESCRIPTION:
--- Loads settings modules against named dependency doubles and puts every
--- loaded module, preload and environment reader back afterwards, even when the
--- scenario raises.
---
--- FEATURES & RATIONALE:
--- 1. One Restore: a scenario that reloads a scope owner also reloads what it
---    requires; the whole package.loaded table is put back, not a list of names
---    that a new require would silently outgrow.
--- 2. Recorded Logs: a line is kept as the text the user would read, so a
---    refusal that stopped saying why turns a test red.
--- ==============================================================================

local M = {}

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- Builds a logger that keeps every line as « level tag: text ».
--- @return table logger Every level, plus `lines`.
function M.logger()
	local logger = { lines = {} }
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, message, ...)
			logger.lines[#logger.lines + 1] = level .. " " .. tag .. ": " .. string.format(message, ...)
		end
	end
	return logger
end

--- Runs body with the named modules replaced, then restores every module.
--- @param doubles table Module name -> value, or a function raising for an
---   unavailable module (see M.unavailable), or false to load it afresh.
--- @param body function Scenario.
function M.with(doubles, body)
	local loaded, preload, getenv = {}, {}, os.getenv
	for name, value in pairs(package.loaded) do loaded[name] = value end
	for name in pairs(doubles) do preload[name] = package.preload[name] or false end
	local ok, failure = xpcall(function()
		for name, value in pairs(doubles) do
			package.loaded[name] = nil
			if type(value) == "function" then package.preload[name] = value
			elseif value ~= false then package.loaded[name] = value end
		end
		body()
	end, debug.traceback)
	os.getenv = getenv
	for name, value in pairs(preload) do package.preload[name] = value or nil end
	for name in pairs(package.loaded) do if loaded[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(loaded) do package.loaded[name] = value end
	if not ok then error(failure, 0) end
end

--- A double for a module whose load fails.
--- @return function loader
function M.unavailable()
	return function() error("module unavailable in this scenario") end
end

--- Answers the listed environment variables; the others read as unset.
--- @param values table Variable name -> value.
function M.environment(values)
	os.getenv = function(name) return values[name] end
end

--- Runs a call that must be refused and returns its message without position.
--- @param call function Refused call.
--- @param ... any Its arguments.
--- @return string message
function M.refusal(call, ...)
	local ok, message = pcall(call, ...)
	if ok then error("the call was admitted", 2) end
	return (tostring(message):gsub("^[^\n]-:%d+: ", ""))
end

return M
