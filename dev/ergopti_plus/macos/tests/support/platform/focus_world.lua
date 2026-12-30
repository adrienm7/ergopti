--- tests/support/platform/focus_world.lua

--- ==============================================================================
--- MODULE: Focus And System Adapter World
--- DESCRIPTION:
--- Loads one platform adapter over a native namespace a test describes, with a
--- logger that keeps what was reported, and builds the native objects
--- Hammerspoon hands out: userdata whose methods answer, answer nothing or raise.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local LOGGERS = { "core.logger.engine.logger", "core.logger.engine.shim" }
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "evidence", "warn", "error" }

--- A native method that raises, as an accessibility read of a closed window does.
function M.raises() error("native refusal", 0) end

--- A native method that has no answer.
function M.nothing() return nil end

--- Builds a native object. Each entry is a method: a function is called as it
--- is, any other value is what the method answers.
--- @param answers table Method name to answer.
--- @return userdata object
function M.object(answers)
	local methods = {}
	for name, answer in pairs(answers) do
		methods[name] = type(answer) == "function" and answer or function() return answer end
	end
	local object = assert(io.tmpfile())
	assert(object:close())
	return debug.setmetatable(object, { __index = methods })
end

--- A logger that keeps the level and the module of every line, formatting each
--- as the real one does so that a broken line still fails.
--- @return table logger
--- @return function reported Returns the "level module" lines since its last call,
---   then their joined texts, and forgets them.
local function recording_logger()
	local logger, lines, texts = helpers.make_logger_stub(), {}, {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(module, format, ...)
			texts[#texts + 1] = string.format(format, ...)
			lines[#lines + 1] = level .. " " .. module
		end
	end
	return logger, function()
		local taken, text = lines, table.concat(texts, "\n")
		lines, texts = {}, {}
		return taken, text
	end
end

--- The real timing registry, for a world whose files and folders are doubles.
--- @return table timings
function M.real_timings()
	local name = "core.timing.engine.timings"
	local previous = package.loaded[name]
	helpers.provide_timings()
	local timings = package.loaded[name]
	package.loaded[name] = previous
	return timings
end

--- Runs body while the process environment answers these variables only.
--- @param variables table Name to value.
--- @param body function
function M.with_environment(variables, body)
	local getenv = os.getenv
	os.getenv = function(name) return variables[name] end
	local ok, err = xpcall(body, debug.traceback)
	os.getenv = getenv
	if not ok then error(err, 0) end
end

--- Runs body over a freshly loaded adapter, then restores every module and `hs`.
--- @param name string Module under test.
--- @param world table { native = overrides of the hs stub, modules = module doubles by name }
--- @param body function (adapter, reported, native)
function M.with_adapter(name, world, body)
	local owned = { name, table.unpack(LOGGERS) }
	for module in pairs(world.modules or {}) do owned[#owned + 1] = module end
	helpers.with_stub_scope(owned, function()
		local logger, reported = recording_logger()
		for _, module in ipairs(LOGGERS) do package.loaded[module] = logger end
		for module, double in pairs(world.modules or {}) do package.loaded[module] = double end
		local adapter = helpers.load_with_stubs(name, world.native)
		-- The loader installs its own baseline of some modules: the test's wins.
		for module, double in pairs(world.modules or {}) do package.loaded[module] = double end
		-- What its dependencies said while loading is not the adapter's report.
		reported()
		body(adapter, reported, rawget(_G, "hs"))
	end)
end

return M
