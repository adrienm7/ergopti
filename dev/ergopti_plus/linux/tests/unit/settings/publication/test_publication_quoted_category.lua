--- tests/unit/settings/publication/test_publication_quoted_category.lua

--- ==============================================================================
--- MODULE: Scope Publication, Quoted Category Identities (Linux)
--- DESCRIPTION:
--- An extension pack's category id holds colons, so its section table is a
--- quoted TOML path. A restore must still write the section choices it plans.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.scope_world")
local Codec = require("core.text.engine.toml_codec")

helpers.describe("hotstrings scope: extension pack categories", function()
	helpers.it("restores the sections of a category whose table path is quoted", function()
		World.run(function(w)
			w.categories, w.bundled = { ["ext:pack:rolls"] = { sections = { one = {} } } }, {}
			local ok, detail = w.new().apply("recommended")
			helpers.assert_eq(ok, true, tostring(detail))
			local hotstrings = Codec.decode(w.disk[w.config_path]).hotstrings
			helpers.assert_eq(hotstrings.groups["ext:pack:rolls"], true)
			helpers.assert_eq(((hotstrings.modules or {})["ext:pack:rolls"] or {}).one, true,
				"the section choice is written, not removed")
		end)
	end)
end)
