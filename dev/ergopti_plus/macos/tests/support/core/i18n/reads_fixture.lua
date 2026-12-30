--- tests/support/core/i18n/reads_fixture.lua

--- ==============================================================================
--- MODULE: i18n Reads Fixture
--- DESCRIPTION:
--- A fresh i18n over a recorded settings read, locale backend and system locale.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

--- A logger double recording every line as { level, tag, message }.
--- @param f table Fixture; f.logs receives the lines.
--- @return table logger
function M.recording_logger(f)
	local logger = helpers.make_logger_stub()
	f.logs = {}
	for _, level in ipairs({ "trace", "done", "debug", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, message) f.logs[#f.logs + 1] = { level, tag, message } end
	end
	logger.pcall = function(_, fn) fn() end
	return logger
end

--- The levels logged so far, after proving each line carries the module's tag
--- and a message.
--- @param f table Fixture.
--- @return string levels Space-separated, in order.
function M.levels(f)
	local levels = {}
	for index, line in ipairs(f.logs) do
		helpers.assert_eq(line[2], "i18n", "tag of line " .. index)
		helpers.assert_true(type(line[3]) == "string" and line[3] ~= "", "message of line " .. index)
		levels[index] = line[1]
	end
	return table.concat(levels, " ")
end

local MODULES = {
	"core.i18n.engine.i18n", "core.logger.engine.logger", "core.fs.adapters.storage",
	"core.events.timer_scheduler", "core.i18n.engine.locale", "hs",
}

--- Loads a fresh i18n over recording doubles and runs one case.
--- @param options table { saved, system (raw macOS locale), host (replaces hs.host) }
--- @param body function Receives the fixture.
function M.with_i18n(options, body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { saved = options.saved, strings = {}, injected = {}, set_calls = {}, warns = 0, has_answer = nil }
		local logger = M.recording_logger(f)
		local record = logger.warn
		logger.warn = function(...)
			f.warns = f.warns + 1
			record(...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.storage"] = { get = function(key)
			f.read_key = key
			return f.saved
		end }
		package.loaded["core.events.timer_scheduler"] = {}
		package.loaded["core.i18n.engine.locale"] = {
			get = function(key) return f.strings[key] end,
			missing = function(key) return "missing:" .. key end,
			has = function() return f.has_answer end,
		}
		local host = { locale = { current = function() return options.system end } }
		if options.host ~= nil then host = options.host or nil end
		local previous = rawget(_G, "hs")
		_G.hs = { host = host }
		local ok, err = xpcall(function()
			f.i18n = require("core.i18n.engine.i18n")
			f.inject = function() f.i18n.set_locale_injector(function(code) f.injected[#f.injected + 1] = code end) end
			body(f)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

return M
