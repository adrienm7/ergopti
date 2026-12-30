--- tests/support/menu/menu_mut_doubles.lua

--- ==============================================================================
--- MODULE: Menu Mutation Test Doubles (Linux)
--- DESCRIPTION:
--- Shared by the menu mutation tests: swaps package.loaded entries and globals
--- around one body and records what a module sends to the central logger.
--- ==============================================================================

local M = {}

--- Marks an entry that must be absent while the body runs.
M.ABSENT = setmetatable({}, { __name = "absent" })

--- Runs a body with package.loaded entries replaced, then puts them all back.
--- @param modules table Module name to double, or M.ABSENT.
--- @param body function
--- @return any The body's first result.
function M.with_modules(modules, body)
	local saved = {}
	for name, value in pairs(modules) do
		saved[name] = { value = package.loaded[name] }
		if value == M.ABSENT then package.loaded[name] = nil else package.loaded[name] = value end
	end
	local ok, result = pcall(body)
	for name, entry in pairs(saved) do package.loaded[name] = entry.value end
	if not ok then error(result, 0) end
	return result
end

--- Runs a body with fields of a table replaced, then puts them back.
--- @param target table
--- @param fields table Field name to value, or M.ABSENT.
--- @param body function
--- @return any The body's first result.
function M.with_fields(target, fields, body)
	local saved = {}
	for name, value in pairs(fields) do
		saved[name] = { value = rawget(target, name) }
		if value == M.ABSENT then rawset(target, name, nil) else rawset(target, name, value) end
	end
	local ok, result = pcall(body)
	for name, entry in pairs(saved) do rawset(target, name, entry.value) end
	if not ok then error(result, 0) end
	return result
end

--- A central logger double keeping each line as "level|tag|formatted text".
--- @return table logger
--- @return table lines
function M.logger()
	local lines = {}
	local logger = {}
	for _, level in ipairs({ "trace", "debug", "info", "start", "success", "done", "warn", "error" }) do
		logger[level] = function(tag, fmt, ...)
			lines[#lines + 1] = level .. "|" .. tag .. "|" .. string.format(fmt, ...)
		end
	end
	return logger, lines
end

return M
