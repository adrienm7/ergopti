--- tests/support/hotstrings/log_recorder.lua

--- ==============================================================================
--- MODULE: Recording Logger
--- DESCRIPTION:
--- Loads one module over a logger that keeps what it says, so a test can read
--- which failure the module named.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LEVELS = { "start", "success", "info", "warn", "error" }

--- A logger keeping one « level source message » line per call.
--- @return table logger
--- @return function said The lines so far.
function M.recorder()
	local lines = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs(LEVELS) do
		logger[level] = function(source, format, ...)
			lines[#lines + 1] = level .. " " .. source .. " " .. format:format(...)
		end
	end
	return logger, function() return table.concat(lines, "\n") end
end

--- Runs `body` while modules loaded in it take the recording logger.
--- @param body function body(said)
function M.run(body)
	local logger, said = M.recorder()
	local shim = package.loaded["core.logger.engine.shim"]
	package.loaded["core.logger.engine.shim"] = logger
	local ok, problem = pcall(body, said, function() package.loaded["core.logger.engine.shim"] = shim end)
	package.loaded["core.logger.engine.shim"] = shim
	if not ok then error(problem, 0) end
end

return M
