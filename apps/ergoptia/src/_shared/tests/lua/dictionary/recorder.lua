--- _shared/tests/lua/dictionary/recorder.lua

--- ==============================================================================
--- MODULE: Dictionary Test Recorder
--- DESCRIPTION:
--- What the driver tests of the dictionary owners share: a logger that keeps
--- each finished line, a scoped replacement of required modules, and the
--- refusal a function raises at its caller.
---
--- FEATURES & RATIONALE:
--- 1. The logger formats strictly: a line whose arguments do not fit its format
---    fails the test, where the real logger would only mark the line.
--- 2. A replacement never outlives its scope, even when the body raises: the
---    runners fail a module that leaves a double behind.
--- ==============================================================================

local M = {}

local VARIANTS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- A logger double that records every line.
--- @return table logger
--- @return table lines Each line as "variant tag message", in order.
function M.logger()
	local logger, lines = {}, {}
	for _, variant in ipairs(VARIANTS) do
		logger[variant] = function(tag, format, ...)
			lines[#lines + 1] = variant .. " " .. tag .. " " .. string.format(format, ...)
		end
	end
	return logger, lines
end

--- Empties a recorded list and returns what it held.
--- @param list table
--- @return table taken
function M.take(list)
	local taken = {}
	for index = 1, #list do taken[index], list[index] = list[index], nil end
	return taken
end

--- Runs a body with modules replaced, then puts the previous ones back.
--- @param replacements table Module name -> its replacement, or false to load it afresh.
--- @param body function
--- @return any The body's first result.
function M.with_modules(replacements, body)
	local previous = {}
	for name in pairs(replacements) do previous[name] = { value = package.loaded[name] } end
	for name, module in pairs(replacements) do package.loaded[name] = module or nil end
	local ok, result = xpcall(body, debug.traceback)
	for name, entry in pairs(previous) do package.loaded[name] = entry.value end
	if not ok then error(result, 0) end
	return result
end

--- The names of the global variables that exist now.
--- @return table set
function M.global_names()
	local names = {}
	for name in pairs(_G) do names[name] = true end
	return names
end

--- The global variables that appeared since a snapshot: an owner keeps its
--- state to itself, so two copies of it never share any.
--- @param before table What global_names() answered earlier.
--- @return table names Sorted.
function M.new_globals(before)
	local names = {}
	for name in pairs(_G) do
		if not before[name] then names[#names + 1] = tostring(name) end
	end
	table.sort(names)
	return names
end

--- The text of an error a call raises at its caller: the position it names must
--- lie inside `call`, not inside the refused module.
--- @param call function A function whose own body makes the refused call.
--- @return string message Without its position.
function M.refusal_at_caller(call)
	local ok, raised = pcall(call)
	if ok then error("expected a refusal, but the call returned", 2) end
	local info = debug.getinfo(call, "S")
	local prefix = info.short_src .. ":"
	if type(raised) ~= "string" or raised:sub(1, #prefix) ~= prefix then
		error("the refusal must name its caller, got: " .. tostring(raised), 2)
	end
	local line, message = raised:sub(#prefix + 1):match("^(%d+): (.*)$")
	line = tonumber(line)
	if line == nil or line < info.linedefined or line > info.lastlinedefined then
		error("the refusal must name the calling line, got: " .. raised, 2)
	end
	return message
end

return M
