--- tests/unit/hotstrings/engine/catalogue/config/test_rest_a_order.lua

--- ==============================================================================
--- MODULE: Category order without an index, and look-alike language names (Linux)
--- DESCRIPTION:
--- An index that cannot give an order leaves the categories listed by name, with
--- a warning, and is closed once read. A user file whose name only begins like
--- a language folder stays one of the user's sources.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")

local INDEX = "hotstrings/data/catalogue/_index.toml"
local WARNING = "declares no readable category order"

--- Boots a catalogue of three categories, then points the index at `content`.
--- @param content string|boolean Index bytes, or false for no index at all.
--- @param body function body(world, order)
local function ordered(content, body)
	World.run(function(w)
		w.categories = { zeta = {}, alpha = {}, magickey = {} }
		World.boot(w)
		w.shared[INDEX] = content and World.put(w, "index.toml", content) or false
		body(w, w.config.get_category_order())
	end)
end

helpers.describe("the category order of an index (linux-category-order)", function()
	helpers.it("lists by name, and says so, when no order can be read", function()
		for name, content in pairs({ absent = false, ["without a menu"] = "[languages]\norder = []\n",
			["without an order"] = "[menu]\ntitle = \"x\"\n", ["with a text for order"] = "[menu]\ncategories_order = \"zeta\"\n" }) do
			ordered(content, function(w, order)
				helpers.assert_eq(order, { "alpha", "magickey", "zeta" }, name)
				helpers.assert_eq(World.logged(w, "warn", WARNING), 1, name)
			end)
		end
	end)

	helpers.it("follows a declared order without warning", function()
		ordered("[menu]\ncategories_order = [\"zeta\"]\n", function(w, order)
			helpers.assert_eq(order, { "zeta", "alpha", "magickey" })
			helpers.assert_eq(World.logged(w, "warn", WARNING), 0)
		end)
	end)

	helpers.it("closes the index it opened", function()
		ordered("[menu]\ncategories_order = []\n", function(w)
			local reader = require("core.fs.engine.regular_file_reader")
			local real, closed = reader.open_source, 0
			reader.open_source = function(path)
				local handle = assert(real(path))
				return {
					read = function(_, format) return handle:read(format) end,
					close = function() closed = closed + 1; return handle:close() end,
				}
			end
			local ok, problem = pcall(w.config.get_category_order)
			reader.open_source = real
			helpers.assert_true(ok, tostring(problem))
			helpers.assert_eq(closed, 1)
		end)
	end)
end)

helpers.describe("a user file named like a language (linux-language-folders)", function()
	helpers.it("stays one of the user's sources", function()
		World.run(function(w)
			local mine = w.hot .. "/french_words.toml"
			w.found[w.hot] = { mine }
			World.boot(w)
			local listed = false
			for _, source in ipairs(w.paths) do
				if (type(source) == "table" and source.path or source) == mine then listed = true end
			end
			helpers.assert_true(listed, "french_words.toml is not inside the french folder")
		end)
	end)
end)

return helpers
