--- tests/unit/onboarding/privacy_settings/test_privacy_settings_mutation.lua

--- ==============================================================================
--- MODULE: Privacy Settings URLs, Exact Behaviour
--- DESCRIPTION:
--- Pins every refusal of a malformed pane table, the one-time read of the real
--- table, the version boundary and the reading of the running macOS version.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local LEGACY = "x-apple.systempreferences:com.apple.preference.security?"
local EXTENSION = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?"
local MODULES = { "core.logger.engine.logger", "onboarding.adapters.privacy_settings" }

--- Runs a case against a fresh adapter with a recording logger.
--- @param fn function Receives the adapter and the lines.
local function with_privacy(fn)
	helpers.with_fresh_modules(MODULES, function()
		local saved = rawget(_G, "hs")
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		local ok, err = xpcall(function()
			fn(require("onboarding.adapters.privacy_settings"), lines)
		end, debug.traceback)
		_G.hs = saved
		if not ok then error(err, 0) end
	end)
end

--- A well-formed table a case then damages.
local function spec()
	return { schema = 1, forms = { legacy = "l:", extension = "e:" }, extension_from_major = 26,
		panes = { one = "Privacy_One" } }
end

--- What the validation accepts and refuses.
local function validation_cases()
	helpers.it("returns the very table it accepts", function()
		with_privacy(function(Privacy)
			local table_in = spec()
			helpers.assert_true(rawequal(Privacy.validate(table_in), table_in))
			table_in.extension_from_major = 27
			helpers.assert_true(rawequal(Privacy.validate(table_in), table_in), "any integer major is valid")
		end)
	end)

	helpers.it("refuses each malformation with its own reason, blamed on the caller", function()
		local cases = {
			{ function(s) s.schema = 2 end, "unsupported table" },
			{ function(s) s.forms = nil end, "forms.legacy and forms.extension are required" },
			{ function(s) s.forms.legacy = 1 end, "forms.legacy and forms.extension are required" },
			{ function(s) s.forms.extension = nil end, "forms.legacy and forms.extension are required" },
			{ function(s) s.extension_from_major = "26" end, "extension_from_major must be an integer" },
			{ function(s) s.extension_from_major = 26.5 end, "extension_from_major must be an integer" },
			{ function(s) s.panes = "x" end, "panes must be nonempty" },
			{ function(s) s.panes = {} end, "panes must be nonempty" },
			{ function(s) s.panes = { [1] = "Privacy_One" } end, "pane 1 has an invalid anchor" },
			{ function(s) s.panes.one = 3 end, "pane one has an invalid anchor" },
			{ function(s) s.panes.one = "xPrivacy_One" end, "pane one has an invalid anchor" },
			{ function(s) s.panes.one = "Privacy_One&x" end, "pane one has an invalid anchor" },
			{ function(s) s.panes.one = "Privacy_" end, "pane one has an invalid anchor" },
		}
		with_privacy(function(Privacy)
			for _, case in ipairs(cases) do
				local damaged = spec()
				case[1](damaged)
				local err = Log.raised(function() Privacy.validate(damaged) end)
				helpers.assert_contains(err, ": privacy panes: ")
				helpers.assert_contains(err, case[2])
				helpers.assert_contains(err, "test_privacy_settings_mutation.lua:")
			end
			helpers.assert_contains(Log.raised(function() Privacy.validate("x") end), "unsupported table")
		end)
	end)
end

--- The one read of the shipped table.
local function file_cases()
	helpers.it("reads the shared table once until it is reset", function()
		with_privacy(function(Privacy)
			local first = Privacy.table()
			helpers.assert_eq(first.extension_from_major, 26)
			helpers.assert_true(rawequal(Privacy.table(), first))
			Privacy._reset()
			local second = Privacy.table()
			helpers.assert_true(not rawequal(second, first))
			helpers.assert_eq(second, first)
		end)
	end)

	helpers.it("names the file it cannot open", function()
		with_privacy(function(Privacy)
			local open = io.open
			io.open = function() return nil end
			local ok, err = pcall(Privacy.table)
			io.open = open
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), ": privacy panes: cannot open ")
			helpers.assert_contains(tostring(err), "/../privacy_panes.json")
		end)
	end)

	helpers.it("closes the table file it read", function()
		with_privacy(function(Privacy)
			local open, closed = io.open, 0
			io.open = function(path, mode)
				local file = assert(open(path, mode))
				return {
					read = function(_, what) return file:read(what) end,
					close = function() closed = closed + 1; return file:close() end,
				}
			end
			local ok, err = pcall(Privacy.table)
			io.open = open
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(closed, 1)
		end)
	end)

	helpers.it("looks beside the current folder for a source loaded without one", function()
		with_privacy(function()
			local path = assert(package.searchpath("onboarding.adapters.privacy_settings", package.path))
			local file = assert(io.open(path, "r"))
			local source = file:read("*a")
			file:close()
			local Bare = assert(load(source, "@privacy_settings.lua"))()
			local open, asked = io.open, nil
			io.open = function(target) asked = target; return nil end
			local ok = pcall(Bare.table)
			io.open = open
			helpers.assert_eq(ok, false)
			helpers.assert_eq(asked, "./../privacy_panes.json")
		end)
	end)
end

helpers.describe("privacy settings: table validation", function()
	validation_cases()
	file_cases()
end)

helpers.describe("privacy settings: URLs for the running macOS", function()
	helpers.it("switches form exactly at the declared major, numbers only", function()
		with_privacy(function(Privacy)
			helpers.assert_eq(Privacy.url_for("accessibility", 25), LEGACY .. "Privacy_Accessibility")
			helpers.assert_eq(Privacy.url_for("accessibility", 26), EXTENSION .. "Privacy_Accessibility")
			helpers.assert_eq(Privacy.url_for("accessibility", "27"), LEGACY .. "Privacy_Accessibility")
			local err = Log.raised(function() Privacy.url_for("camera", 26) end)
			helpers.assert_contains(err, ": privacy panes: unknown pane camera")
			helpers.assert_contains(err, "test_privacy_settings_mutation.lua:")
		end)
	end)

	helpers.it("reads the major as a number, or nothing", function()
		with_privacy(function(Privacy)
			local version
			local host = { operatingSystemVersion = function()
				if version == "raise" then error("no host") end
				return version
			end }
			_G.hs = { host = host }
			version = { major = "26" }
			helpers.assert_eq(Privacy.os_major(), 26)
			for _, unreadable in ipairs({ "raise", 26, {}, { major = "Sonoma" } }) do
				version = unreadable
				helpers.assert_nil(Privacy.os_major())
			end
			for _, native in ipairs({ {}, { host = {} }, { host = 1 } }) do
				_G.hs = native
				helpers.assert_nil(Privacy.os_major())
			end
			_G.hs = nil
			helpers.assert_nil(Privacy.os_major())
		end)
	end)

	helpers.it("warns only when the version is unreadable, naming the pane", function()
		with_privacy(function(Privacy, lines)
			_G.hs = { host = { operatingSystemVersion = function() return { major = 26 } end } }
			helpers.assert_eq(Privacy.url("input_monitoring"), EXTENSION .. "Privacy_ListenEvent")
			helpers.assert_eq(lines, {})
			_G.hs = {}
			helpers.assert_eq(Privacy.url("input_monitoring"), LEGACY .. "Privacy_ListenEvent")
			helpers.assert_eq(lines, { "warn|onboarding.adapters.privacy_settings|The macOS version could not be read; "
				.. "the input_monitoring pane uses the legacy settings URL." })
		end)
	end)
end)
