--- tests/support/hotstrings/seams.lua

--- ==============================================================================
--- MODULE: Hotstring Test Seams (Linux suite)
--- DESCRIPTION:
--- Two seams several hotstring test files share: replacing modules for the
--- length of one case, and recording what the central logger was told.
--- ==============================================================================

local M = {}

--- Runs `body` with the named modules replaced, then puts the originals back.
--- @param stubs table name -> module; `false` makes the module impossible to load.
--- @param body function
function M.with_modules(stubs, body)
	local loaded, preload = {}, {}
	for name, stub in pairs(stubs) do
		loaded[name], preload[name] = package.loaded[name], package.preload[name]
		package.loaded[name] = stub or nil
		if stub == false then
			package.preload[name] = function() error("absent in this case", 0) end
		end
	end
	local ok, failure = pcall(body)
	for name in pairs(stubs) do
		package.loaded[name], package.preload[name] = loaded[name], preload[name]
	end
	if not ok then error(failure, 0) end
end

--- Runs `body` and returns every line the logger received, formatted.
--- @param body function
--- @return table lines `"level|message"` strings in call order.
function M.logs(body)
	local Logger = require("core.logger.engine.shim")
	local levels = { "trace", "done", "debug", "info", "start", "success", "warn", "error" }
	local originals, lines = {}, {}
	for _, level in ipairs(levels) do
		originals[level] = Logger[level]
		Logger[level] = function(_, format, ...)
			lines[#lines + 1] = level .. "|" .. string.format(format, ...)
		end
	end
	local ok, failure = pcall(body)
	for _, level in ipairs(levels) do Logger[level] = originals[level] end
	if not ok then error(failure, 0) end
	return lines
end

--- The tags the logger was given while `body` ran.
--- @param body function
--- @return table tags Distinct tags, sorted.
function M.tags(body)
	local Logger = require("core.logger.engine.shim")
	local levels = { "trace", "done", "debug", "info", "start", "success", "warn", "error" }
	local originals, seen, tags = {}, {}, {}
	for _, level in ipairs(levels) do
		originals[level] = Logger[level]
		Logger[level] = function(tag)
			if not seen[tag] then seen[tag], tags[#tags + 1] = true, tag end
		end
	end
	local ok, failure = pcall(body)
	for _, level in ipairs(levels) do Logger[level] = originals[level] end
	if not ok then error(failure, 0) end
	table.sort(tags)
	return tags
end

--- The lines of one level.
--- @param lines table From `M.logs`.
--- @param level string
--- @return table messages
function M.level(lines, level)
	local found = {}
	for _, line in ipairs(lines) do
		local kind, message = line:match("^(%a+)|(.*)$")
		if kind == level then found[#found + 1] = message end
	end
	return found
end

return M
