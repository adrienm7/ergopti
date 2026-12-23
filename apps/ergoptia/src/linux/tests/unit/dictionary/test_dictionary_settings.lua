--- tests/unit/dictionary/test_dictionary_settings.lua

--- ==============================================================================
--- MODULE: Dictionary Settings (Linux) — Unit Tests
--- DESCRIPTION:
--- The four leaves of `hotstrings.dictionary` read from and written to the
--- runner's isolated config.toml: manifest defaults when absent, a stored
--- value of the wrong shape refused, the cleanup marks, and a write read back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("settings.engine.paths")

local SETTINGS = "dictionary.engine.dictionary_settings"

--- Writes config.toml, or removes it when `text` is nil.
local function write_config(text)
	local path = Paths.config("config.toml")
	if text == nil then os.remove(path); return end
	os.execute("mkdir -p '" .. path:match("^(.*)/[^/]+$") .. "'")
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

helpers.describe("dictionary settings", function()
	helpers.it("dictionary settings read the manifest defaults when config.toml is silent", function()
		write_config(nil)
		local Settings = helpers.load_module(SETTINGS)
		local current = Settings.current()
		helpers.assert_eq(current.autocorrect, false)
		helpers.assert_eq(current.completion, false)
		helpers.assert_eq(current.languages, { "fr" })
		helpers.assert_eq(current.disabled_apps, {})
	end)

	helpers.it("dictionary settings keep valid leaves, refuse a malformed one and mark what they read", function()
		write_config('[hotstrings.dictionary]\nautocorrect = true\nlanguages = ["fr", "en"]\ndisabled_apps = "gimp"\n')
		local Settings = helpers.load_module(SETTINGS)
		local current = Settings.current()
		helpers.assert_eq(current.autocorrect, true)
		helpers.assert_eq(current.languages, { "en", "fr" }, "sorted")
		helpers.assert_eq(current.disabled_apps, {}, "a string is not a list: the default applies")
		local marked = {}
		Settings.mark_config_reads(require("core.text.engine.toml_codec").decode(
			'[hotstrings.dictionary]\ncompletion = true\ndisabled_apps = 3\n'), function(...)
			marked[#marked + 1] = table.concat({ ... }, ".")
		end)
		helpers.assert_eq(marked, { "hotstrings.dictionary.completion" }, "a refused leaf stays offered to the cleanup")
		write_config(nil)
	end)

	helpers.it("dictionary settings write a leaf and read it back", function()
		write_config("")
		local Settings = helpers.load_module(SETTINGS)
		helpers.assert_true(Settings.set("disabled_apps", { "Gimp", "firefox" }))
		helpers.assert_eq(Settings.current().disabled_apps, { "Gimp", "firefox" })
		helpers.assert_true(Settings.set("completion", true))
		Settings._reset_for_tests()
		helpers.assert_eq(Settings.current().completion, true, "read back from the file")
		helpers.assert_throws(function() Settings.set("languages", "fr") end)
		write_config(nil)
	end)
end)
