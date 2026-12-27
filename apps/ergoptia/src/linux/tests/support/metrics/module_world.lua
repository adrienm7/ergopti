--- tests/support/metrics/module_world.lua

--- ==============================================================================
--- MODULE: Statistics Module World
--- DESCRIPTION:
--- Loads a statistics module afresh over doubles of its collaborators, with a
--- logger that records what the user's log would hold, then puts every module
--- back as it was.
--- ==============================================================================

local M = {}

local LOGGER = "core.logger.engine.shim"
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- A logger that keeps each line as { level, tag, text }.
--- @return table logger, table lines
function M.recorder()
	local lines, logger = {}, {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, message, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = select("#", ...) > 0 and string.format(message, ...) or message }
		end
	end
	return logger, lines
end

--- The lines of one level, joined.
--- @param lines table From recorder().
--- @param level string
--- @return string
function M.said(lines, level)
	local out = {}
	for _, line in ipairs(lines) do
		if line.level == level then out[#out + 1] = line.text end
	end
	return table.concat(out, "\n")
end

--- Every line must be filed under this tag: it is what a reader searches by.
--- @param lines table From recorder().
--- @param tag string
function M.assert_tag(lines, tag)
	assert(#lines > 0, "nothing was logged")
	for _, line in ipairs(lines) do
		assert(line.tag == tag, "logged under " .. tostring(line.tag) .. ", not " .. tag)
	end
end

--- Runs body over doubles and freshly loaded modules.
--- @param doubles table Module name to stand-in.
--- @param fresh table Array of module names to load again inside body.
--- @param body function body(lines): the recorded log lines.
function M.with(doubles, fresh, body)
	local logger, lines = M.recorder()
	local names = { LOGGER }
	for name in pairs(doubles) do names[#names + 1] = name end
	for _, name in ipairs(fresh) do names[#names + 1] = name end
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	for _, name in ipairs(fresh) do package.loaded[name] = nil end
	package.loaded[LOGGER] = logger
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local ok, failure = pcall(body, lines)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

return M
