--- tests/unit/core/i18n/test_linux_locale_mutation.lua

--- ==============================================================================
--- MODULE: Linux Locale Wiring Tests
--- DESCRIPTION:
--- The Linux wrapper wires the shared locale core to the vendored JSON decoder,
--- the shared path resolver and the logger, and re-exports its surface. Each
--- case loads the wrapper over fake paths and a recording logger, then reads
--- real files.
--- ==============================================================================

local helpers = require("tests.helpers")
local Wiring = require("tests.lua.i18n.locale_wiring_fixture")

local LOCALE, CORE = "core.i18n.engine.locale", "core.i18n.engine.core"
local PATHS, LOGGER, JSON = "core.fs.engine.paths", "core.logger.engine.shim", "core.text.engine.json"
local NAMES = { LOCALE, CORE, PATHS, LOGGER, JSON }

local function write(content)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	assert(file:write(content))
	assert(file:close())
	return path
end

--- Runs a case with the named modules restored afterwards.
--- @param case function
local function isolated(case)
	local loaded, preload = {}, {}
	for _, name in ipairs(NAMES) do loaded[name], preload[name] = package.loaded[name], package.preload[name] end
	local ok, detail = xpcall(case, debug.traceback)
	for _, name in ipairs(NAMES) do package.loaded[name], package.preload[name] = loaded[name], preload[name] end
	if not ok then error(detail, 0) end
end

--- Loads a fresh wrapper over fake paths and a recording logger.
--- @param files table Relative shared path -> real file path.
--- @return table wrapper
--- @return table logs { level, section, fmt, ... }
--- @return table asked Relative paths asked of the resolver.
local function load_wrapper(files)
	local asked = {}
	local logger, logs = Wiring.recording_logger()
	package.loaded[LOGGER] = logger
	package.loaded[PATHS] = { shared = function(relative) asked[#asked + 1] = relative; return files[relative] end }
	package.loaded[LOCALE] = nil
	return require(LOCALE), logs, asked
end

local FR, EN, DE = "core/i18n/data/locales/fr.json", "core/i18n/data/locales/en.json", "core/i18n/data/locales/de.json"

helpers.describe("Linux locale wiring", function()
	helpers.it("re-exports every shared answer over the files the shared resolver names", function()
		isolated(function()
			local files = {
				[FR] = write('{"both":"les deux","fr_only":"seul"}'),
				[EN] = write('{"both":"both","en_only":"only en"}'),
				[DE] = write('{"both":"beide"}'),
			}
			local Locale, logs, asked = load_wrapper(files)
			helpers.assert_eq(Locale.current_locale(), "fr")
			helpers.assert_eq(Locale.get("both"), "les deux")
			helpers.assert_eq(asked, { FR })
			Wiring.assert_surface(helpers, Locale, logs)
			for _, path in pairs(files) do os.remove(path) end
		end)
	end)

	helpers.it("starts from a fresh shared core, not one a caller left loaded", function()
		isolated(function()
			package.loaded[CORE] = { init = function() end, get = function() return "stale" end }
			local path = write('{"k":"v"}')
			local Locale = load_wrapper({ [FR] = path })
			helpers.assert_eq(Locale.get("k"), "v")
			os.remove(path)
		end)
	end)

	for _, case in ipairs({
		{ name = "the resolver answers nothing", paths = { shared = function() return nil end } },
		{ name = "the resolver module has no shared()", paths = { shared = "data" } },
		{ name = "the resolver module does not load", paths = false },
	}) do
		helpers.it("reports an unresolved catalogue when " .. case.name, function()
			isolated(function()
				local Locale, logs = load_wrapper({})
				package.loaded[PATHS] = case.paths or nil
				if not case.paths then package.preload[PATHS] = function() error("no paths") end end
				helpers.assert_eq(Locale.all(), {})
				helpers.assert_eq(logs, { { "error", "locale", "locale_path('%s'): cannot resolve shared path.", "fr" } })
			end)
		end)
	end

	helpers.it("forwards a read failure as a warning with the path", function()
		isolated(function()
			local path = os.tmpname()
			os.remove(path)
			local Locale, logs = load_wrapper({ [FR] = path })
			helpers.assert_eq(Locale.all(), {})
			helpers.assert_eq(logs, { { "warn", "locale", "Locale file could not be read: %s.", path } })
		end)
	end)

	for _, case in ipairs({
		{ name = "is not a table", module = true },
		{ name = "has no decode function", module = { decode = "x" } },
	}) do
		helpers.it("refuses a JSON decoder that " .. case.name, function()
			isolated(function()
				package.loaded[LOCALE], package.loaded[JSON] = nil, case.module
				local ok, detail = pcall(require, LOCALE)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(detail), ": locale: JSON decoder unavailable")
			end)
		end)
	end
end)
