--- tests/unit/hotstrings/engine/catalogue/test_extension_inline_choices.lua

--- ==============================================================================
--- MODULE: Extension Group Choices Written Inline
--- DESCRIPTION:
--- An extension pack's category name carries colons, so config.toml holds it as
--- a quoted key. When its section choices are one inline table, switching them
--- must edit that table in place and keep what it does not own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Choices = require("tests.support.hotstrings.choices")

local PACK = "ext:p:b"

local CATEGORIES = {
	[PACK] = { id = PACK, sections_order = { "x", "y" }, sections = { x = { count = 1 }, y = { count = 1 } } },
}

--- Runs body against a config manager over one extension category and a private
--- config.toml holding `source`.
--- @param source string Initial configuration bytes.
--- @param body function body(Config, path)
local function with_config(source, body)
	local saved_loader = package.loaded["hotstrings.engine.loader"]
	package.loaded["hotstrings.engine.loader"] = {
		find_toml_files = function() return {} end,
		list_subdirs = function() return {} end,
		read_file = function() return nil end,
		load_catalogue = function()
			return { committed = true, errors = 0, categories = CATEGORIES, mappings = {
				{ trigger = "xx", replacement = "first", group = PACK, section = "x" },
				{ trigger = "yy", replacement = "second", group = PACK, section = "y" },
			} }
		end,
	}
	local ok, err = pcall(function()
		local Config = helpers.load_module("hotstrings.engine.catalogue.config")
		Choices.with_file(Config, source, function(path)
			Config.init(require("hotstrings.engine.matcher").new(), "virtual.toml", nil)
			local _, committed = Config.load_all()
			helpers.assert_true(committed, "the fixture catalogue must publish")
			body(Config, path)
		end)
	end)
	package.loaded["hotstrings.engine.loader"] = saved_loader
	package.loaded["hotstrings.engine.catalogue.config"] = nil
	if not ok then error(err, 0) end
end

local HEADER = "[hotstrings.modules]\n"
local NEIGHBOUR = "[private]\ncredential = \"retain-fixture-value\"\n"

helpers.describe("extension pack section choices held in one inline table", function()
	helpers.it("enables every section and keeps the choice it does not own", function()
		with_config(HEADER .. "\"ext:p:b\" = { x = true, kept = true } # mine\n" .. NEIGHBOUR, function(Config, path)
			helpers.assert_eq(Config.set_category_scope_enabled({ PACK }, true), true)
			local decoded = require("core.text.engine.toml_codec").decode(Choices.read(path))
			local modules = decoded.hotstrings.modules[PACK]
			helpers.assert_eq(modules.x, true)
			helpers.assert_eq(modules.y, true)
			helpers.assert_eq(modules.kept, true)
			helpers.assert_eq(decoded.private.credential, "retain-fixture-value")
			helpers.assert_eq(Config.is_section_checked(PACK, "y"), true)
		end)
	end)

	helpers.it("disables a chosen section by removing it from the table", function()
		with_config(HEADER .. "\"ext:p:b\" = { x = true, kept = true }\n" .. NEIGHBOUR, function(Config, path)
			helpers.assert_eq(Config.set_category_scope_enabled({ PACK }, false), true)
			local decoded = require("core.text.engine.toml_codec").decode(Choices.read(path))
			local modules = decoded.hotstrings.modules[PACK]
			helpers.assert_nil(modules.x)
			helpers.assert_eq(modules.kept, true)
			helpers.assert_eq(Config.is_section_checked(PACK, "x"), false)
		end)
	end)
end)
