--- tests/unit/hotstrings/engine/dynamic/typography/test_typography_settings.lua

--- ==============================================================================
--- MODULE: Typography Settings (Linux) — Unit Tests
--- DESCRIPTION:
--- The leaves of `hotstrings.typography` read from and written to the runner's
--- isolated config.toml, and their effect on the running layer: manifest
--- defaults when absent, a stored value of the wrong shape refused, the cleanup
--- marks, and a switch that applies at once. The menu rows built from them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("settings.engine.paths")
-- Fresh: an earlier suite may have loaded them over its own paths.
local Layer = helpers.load_module("hotstrings.engine.dynamic.typography.layer")
helpers.load_module("settings.engine.leaf_writer")
local Settings = helpers.load_module("hotstrings.engine.dynamic.typography.typography_settings")
local Rows = helpers.load_module("hotstrings.engine.dynamic.typography.rows")

--- Writes config.toml, or removes it when `text` is nil, and forgets what was read.
local function with_config(text)
	Settings._reset_for_tests()
	local path = Paths.config("config.toml")
	if text == nil then os.remove(path); return end
	os.execute("mkdir -p '" .. path:match("^(.*)/[^/]+$") .. "'")
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

helpers.describe("typography settings", function()
	helpers.it("typography is off by default, every kind ready, with the French rules", function()
		with_config(nil)
		helpers.assert_eq(Settings.current(), { active = false, apostrophe = true, quotes = true, spaces = true,
			ellipsis = true, dashes = true, language = "fr" })
		helpers.assert_eq(Settings.start(), true)
		helpers.assert_eq(Layer.is_on(), false)
		helpers.assert_throws(Settings.start)
	end)

	helpers.it("typography settings refuse a malformed leaf and mark the valid ones", function()
		with_config('[hotstrings.typography]\nactive = true\nquotes = "no"\nlanguage = "tlh"\n')
		local current = Settings.current()
		helpers.assert_eq(current.active, true)
		helpers.assert_eq(current.quotes, true, "a text is no switch: the default applies")
		helpers.assert_eq(current.language, "fr", "a language without rules: the default applies")
		local marked = {}
		Settings.mark_config_reads(require("core.text.engine.toml_codec").decode(
			'[hotstrings.typography]\ndashes = false\nlanguage = "tlh"\n'), function(...)
			marked[#marked + 1] = table.concat({ ... }, ".")
		end)
		helpers.assert_eq(marked, { "hotstrings.typography.dashes" })
	end)

	helpers.it("a switch written from the menu applies at once and is read back", function()
		with_config("")
		Settings.start()
		helpers.assert_eq(Settings.set("active", true), true)
		helpers.assert_eq(Layer.is_on(), true)
		helpers.assert_eq(Settings.set("language", "en"), true)
		helpers.assert_eq(Settings.set("active", false), true)
		helpers.assert_eq(Layer.is_on(), false)
		Settings._reset_for_tests()
		helpers.assert_eq(Settings.current().language, "en", "read back from the file")
		helpers.assert_throws(function() Settings.set("language", "tlh") end)
		with_config(nil)
	end)

	helpers.it("the menu rows show the settings and write through their port", function()
		local written = {}
		local ports = {
			t = function(key) return key == "common.label_value" and "{1}: {2}" or key end,
			settings = { active = false, apostrophe = true, language = "fr" }, languages = Settings.languages(),
			label = function(code) return "<" .. code .. ">" end, name = function(code) return code:upper() end,
			set = function(name, value) written[#written + 1] = name .. "=" .. tostring(value); return true end,
		}
		local switches = Rows.feature_rows(ports)
		local active = switches["hotstrings.typography.active"]()
		helpers.assert_eq(active.label, "menu.hotstrings.typography.active")
		helpers.assert_eq(active.checked, false)
		active.action()
		switches["hotstrings.typography.apostrophe"]().action()
		local items = Rows.language_rows(ports)[1].items
		helpers.assert_eq(#items, 22, "every interface language and French of Canada, in the order of the menus")
		helpers.assert_eq(items[6].label, "<fr-CA>", "a variant follows its language")
		helpers.assert_eq({ items[5].label, items[5].checked, items[3].label, items[3].checked },
			{ "<fr>", true, "<en>", false })
		items[3].action()
		helpers.assert_eq(written, { "active=true", "apostrophe=false", "language=en" })
	end)
end)
