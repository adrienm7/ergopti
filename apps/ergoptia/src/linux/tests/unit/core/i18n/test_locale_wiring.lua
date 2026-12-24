--- tests/unit/core/i18n/test_locale_wiring.lua

--- ==============================================================================
--- MODULE: Linux Locale Wiring
--- DESCRIPTION:
--- infra/locale hands the shared locale core the Linux ports and re-exports its
--- surface: where a catalogue is read from, what reaches the log, and that each
--- public name answers from the core.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAMES = { "core.i18n.engine.locale", "core.i18n.engine.core", "core.fs.engine.paths", "core.logger.engine.shim" }

--- Runs one case with a freshly wired locale module over its own catalogues.
--- @param shared function|nil Replaces Paths.shared.
--- @param body function Receives (locale, log, asked).
local function with_locale(shared, body)
	local saved = {}
	for _, name in ipairs(NAMES) do saved[name] = package.loaded[name] end
	local path = os.tmpname()
	local file = assert(io.open(path, "w"))
	assert(file:write('{"hello":"Bonjour","star":"key ★","blank":""}'))
	assert(file:close())
	local log, asked = {}, {}
	local logger = {}
	for _, level in ipairs({ "debug", "warn", "error", "info" }) do
		logger[level] = function(section, format, ...) log[#log + 1] = { level, section, format:format(...) } end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.fs.engine.paths"] = { shared = shared and function(relative) return shared(relative, path) end
		or function(relative) asked[#asked + 1] = relative; return path end }
	package.loaded["core.i18n.engine.locale"] = nil
	local ok, err = xpcall(function() body(require("core.i18n.engine.locale"), log, asked) end, debug.traceback)
	for _, name in ipairs(NAMES) do package.loaded[name] = saved[name] end
	os.remove(path)
	if not ok then error(err, 0) end
end

--- The levels logged, in order.
--- @param log table
--- @return table levels
local function levels(log)
	local found = {}
	for _, line in ipairs(log) do found[#found + 1] = line[1] end
	return found
end

helpers.describe("linux-locale-wiring", function()
	helpers.it("reads the catalogue of the current locale from the shared tree", function()
		with_locale(nil, function(Locale, log, asked)
			helpers.assert_eq(Locale.current_locale(), "fr")
			helpers.assert_eq(Locale.get("hello"), "Bonjour")
			helpers.assert_eq(asked[1], "core/i18n/data/locales/fr.json")
			helpers.assert_eq(levels(log), { "debug" })
			Locale.set_locale("de")
			helpers.assert_eq(Locale.current_locale(), "de")
			Locale.get("hello")
			helpers.assert_eq(asked[2], "core/i18n/data/locales/de.json")
		end)
	end)

	helpers.it("re-exports has, missing, all, catalogue and the display provider", function()
		with_locale(nil, function(Locale, log)
			helpers.assert_eq(Locale.has("hello"), true)
			helpers.assert_eq(Locale.has("blank"), false)
			helpers.assert_eq(Locale.has("absent"), false)
			helpers.assert_eq(Locale.all().hello, "Bonjour")
			helpers.assert_eq(Locale.catalogue().star, "key ★")
			helpers.assert_eq(Locale.missing("absent"), "absent")
			helpers.assert_eq(log[#log][1], "warn")
			helpers.assert_eq(log[#log][2], "i18n")
			Locale.set_display_provider(function(text, key) return text .. "|" .. key end)
			helpers.assert_eq(Locale.get("star"), "key ★|star")
		end)
	end)

	helpers.it("an unresolvable catalogue is reported and shows nothing", function()
		for label, shared in pairs({
			["no path"] = function() return nil end,
			["empty path"] = function() return "" end,
		}) do
			with_locale(shared, function(Locale, log)
				helpers.assert_eq(Locale.get("hello"), "", label)
				helpers.assert_eq(log[1][1], "error", label)
				helpers.assert_contains(log[1][3], "cannot resolve", label)
			end)
		end
		with_locale(nil, function(Locale, log)
			package.loaded["core.fs.engine.paths"] = { shared = "not a function" }
			helpers.assert_eq(Locale.get("hello"), "")
			helpers.assert_eq(log[1][1], "error")
		end)
	end)

	helpers.it("an unreadable catalogue is warned about", function()
		with_locale(function(_, path) return path .. "/absent" end, function(Locale, log)
			helpers.assert_eq(Locale.get("hello"), "")
			helpers.assert_eq(log[1][1], "warn")
		end)
	end)
end)
