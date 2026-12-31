--- tests/unit/core/i18n/test_macos_locale_mutation.lua

--- ==============================================================================
--- MODULE: macOS Locale Wiring Tests
--- DESCRIPTION:
--- The macOS wrapper wires the shared locale core to the JSON codec, the shared
--- path resolver (only for a file that exists) and the logger, and re-exports
--- its surface.
--- ==============================================================================

local helpers = require("tests.helpers")
local Wiring = require("tests.lua.i18n.locale_wiring_fixture")

local LOCALE, CORE = "core.i18n.engine.locale", "core.i18n.engine.core"
local PATHS, LOGGER, CODEC = "core.fs.engine.paths", "core.logger.engine.logger", "core.fs.adapters.json_codec"
local NAMES = { LOCALE, CORE, PATHS, LOGGER, CODEC }

local FR, EN, DE = "core/i18n/data/locales/fr.json", "core/i18n/data/locales/en.json", "core/i18n/data/locales/de.json"

local function write(content)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	assert(file:write(content))
	assert(file:close())
	return path
end

--- Loads a fresh wrapper over fake ports and runs the case.
--- @param files table Relative shared path -> answer of the resolver.
--- @param case function Receives the wrapper, the logs, the asked paths and decoded texts.
local function with_wrapper(files, case)
	local loaded = {}
	for _, name in ipairs(NAMES) do loaded[name] = package.loaded[name] end
	local asked, decoded = {}, {}
	local logger, logs = Wiring.recording_logger()
	package.loaded[LOGGER] = logger
	package.loaded[PATHS] = { shared = function(relative) asked[#asked + 1] = relative; return files[relative] end }
	local json = require("core.text.engine.json")
	package.loaded[CODEC] = { decode = function(raw) decoded[#decoded + 1] = raw; return json.decode(raw) end }
	package.loaded[CORE] = { init = function() end, get = function() return "stale" end }
	package.loaded[LOCALE] = nil
	local ok, detail = xpcall(function() case(require(LOCALE), logs, asked, decoded) end, debug.traceback)
	for _, name in ipairs(NAMES) do package.loaded[name] = loaded[name] end
	if not ok then error(detail, 0) end
end

helpers.describe("macOS locale wiring", function()
	helpers.it("re-exports every shared answer over the existing shared files", function()
		local files = {
			[FR] = write('{"both":"les deux","fr_only":"seul"}'),
			[EN] = write('{"both":"both","en_only":"only en"}'),
			[DE] = write('{"both":"beide"}'),
		}
		with_wrapper(files, function(Locale, logs, asked, decoded)
			helpers.assert_eq(Locale.current_locale(), "fr")
			helpers.assert_eq(Locale.get("both"), "les deux")
			helpers.assert_eq(asked, { FR })
			helpers.assert_eq(decoded, { '{"both":"les deux","fr_only":"seul"}' })
			Wiring.assert_surface(helpers, Locale, logs)
		end)
		for _, path in pairs(files) do os.remove(path) end
	end)

	helpers.it("leaves no catalogue open once it is read", function()
		local path = write('{"both":"les deux"}')
		local original, opened = io.open, {}
		io.open = function(name, ...)
			local handle, detail = original(name, ...)
			if name == path and handle then opened[#opened + 1] = handle end
			return handle, detail
		end
		local ok, detail = pcall(with_wrapper, { [FR] = path }, function(Locale)
			helpers.assert_eq(Locale.get("both"), "les deux")
		end)
		io.open = original
		os.remove(path)
		helpers.assert_true(ok, tostring(detail))
		helpers.assert_true(#opened > 0)
		for _, handle in ipairs(opened) do helpers.assert_eq(io.type(handle), "closed file") end
	end)

	local absent = os.tmpname()
	os.remove(absent)
	for _, case in ipairs({
		{ name = "no path", answer = nil },
		{ name = "an empty path", answer = "" },
		{ name = "a file that does not exist", answer = absent },
	}) do
		helpers.it("reports a catalogue the resolver answers with " .. case.name, function()
			with_wrapper({ [FR] = case.answer }, function(Locale, logs)
				helpers.assert_eq(Locale.all(), {})
				helpers.assert_eq(logs, {
					{ "error", "locale", "locale_path('%s'): file not found.", "fr" },
					{ "error", "locale", "locale_path('%s'): cannot resolve shared path.", "fr" },
				})
			end)
		end)
	end

	helpers.it("forwards a read failure as a warning with the path", function()
		-- A directory opens and cannot be read.
		with_wrapper({ [FR] = "/" }, function(Locale, logs)
			helpers.assert_eq(Locale.all(), {})
			helpers.assert_eq(logs, { { "warn", "locale", "Locale file could not be read: %s.", "/" } })
		end)
	end)
end)
