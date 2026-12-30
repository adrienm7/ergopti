--- tests/support/platform/input_adapters_world.lua

--- ==============================================================================
--- MODULE: Input Adapter World
--- DESCRIPTION:
--- Loads one input adapter over an explicit hs table and explicit module doubles,
--- with a logger that keeps every line it was given, then restores the module
--- cache and the hs global, even when a case fails.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LOGGER = "core.logger.engine.logger"
local LEVELS = { "trace", "debug", "info", "start", "done", "success", "warn", "error" }

--- A logger double that renders and keeps every line, as the real one does.
--- @return table logger `lines` holds { level, tag, text } records in order.
local function recording_logger()
	local logger = helpers.make_logger_stub()
	logger.lines = {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(tag, format, ...)
			assert(type(tag) == "string" and tag ~= "", "every log line names its module")
			logger.lines[#logger.lines + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end
	logger.pcall = function(tag, callback, ...)
		local outcome = table.pack(pcall(callback, ...))
		if not outcome[1] then logger.error(tag, "Protected call failed: %s", tostring(outcome[2])) end
		return table.unpack(outcome, 1, outcome.n)
	end
	logger.callback = function(tag, label, callback, ...)
		if type(callback) ~= "function" then
			logger.error(tag, "Callback '%s' is not callable.", label)
			return false
		end
		return xpcall(callback, debug.traceback, ...)
	end
	--- Counts the lines of one level, or those holding a text.
	--- @param level string
	--- @param needle string|nil Plain text the line must hold.
	--- @return integer
	function logger.count(level, needle)
		local count = 0
		for _, line in ipairs(logger.lines) do
			if line.level == level and (needle == nil or line.text:find(needle, 1, true)) then count = count + 1 end
		end
		return count
	end
	return logger
end

--- Runs one case against a freshly loaded adapter.
--- @param name string Module of the adapter.
--- @param world table { hs?: table, modules?: table<string, table>, reload?: string[] }.
--- @param callback function Receives the adapter and the recording logger.
function M.with_adapter(name, world, callback)
	local doubles = { [LOGGER] = recording_logger() }
	for module_name, double in pairs(world.modules or {}) do doubles[module_name] = double end
	local owned = { name }
	for module_name in pairs(doubles) do owned[#owned + 1] = module_name end
	for _, module_name in ipairs(world.reload or {}) do owned[#owned + 1] = module_name end
	helpers.with_fresh_modules(owned, function()
		for module_name, double in pairs(doubles) do package.loaded[module_name] = double end
		local previous_hs = rawget(_G, "hs")
		_G.hs = world.hs or {}
		local outcome = table.pack(xpcall(function()
			callback(require(name), doubles[LOGGER])
		end, debug.traceback))
		_G.hs = previous_hs
		if not outcome[1] then error(outcome[2], 0) end
	end)
end

return M
