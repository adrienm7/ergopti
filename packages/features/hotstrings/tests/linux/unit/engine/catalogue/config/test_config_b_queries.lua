--- tests/unit/hotstrings/engine/catalogue/config/test_config_b_queries.lua

--- ==============================================================================
--- MODULE: Hotstring Configuration Query Tests (Linux)
--- DESCRIPTION:
--- Asks the owner for its inherited delays, shipped categories, menu order,
--- palette rows and folder, and for the choices its cleanup must not offer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_b_world")

-- Ids the shared index does not order, so the fallback order is the whole answer.
local IDS = { "a", "b", "c", "d", "e", "f", "g", "h", "i", "k", "m", "z" }

helpers.describe("the category order of the menu", function()
	helpers.it("lists the categories the index does not order by name", function()
		local categories = {}
		for _, id in ipairs(IDS) do categories[id] = {} end
		World.booted({ categories = categories }, function(_, config)
			helpers.assert_eq(config.get_category_order(), IDS)
		end)
	end)
end)

helpers.describe("the inherited delay of a section", function()
	local declared = { mine = { delay = 2, sections = { hc = { delay = 3 } } }, plain = {} }

	helpers.it("takes the declared rung before any base", function()
		World.booted({ categories = declared }, function(_, config)
			helpers.assert_eq(config.inherited_delay("mine", "hc", 9), 3)
			helpers.assert_eq(config.inherited_delay("mine", "other", 9), 2)
			helpers.assert_eq(config.inherited_delay("plain", "hc", 9), 9)
			helpers.assert_eq(config.inherited_delay("plain", "hc"), config.get_base_delay())
		end)
	end)

	helpers.it("names a category it does not know", function()
		World.booted({ categories = declared }, function(_, config)
			local ok, err = pcall(config.inherited_delay, "gone", "hc")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("unknown hotstring category: gone", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("the shipped categories", function()
	helpers.it("are the root stems, the language packs and the bound ones", function()
		World.run(function(w)
			local root = require("core.fs.engine.paths").shared("hotstrings/data/catalogue")
			w.found[root] = { root .. "/rolls.toml", root .. "/french/only.toml", root .. "/notes.txt" }
			World.put(w, "ext/demo/manifest.toml", "[extension.hotstring_bindings.moved]\ncategory = \"moved\"\n"
				.. "feature_section = \"hotstrings.moved\"\nsource = \"common\"\n")
			w.roots = { { pack = w.dir .. "/ext/demo" } }
			w.found[w.dir .. "/ext/demo/hotstrings"] = { w.dir .. "/ext/demo/hotstrings/moved.toml" }
			World.boot(w)
			helpers.assert_eq(w.config.bundled_categories(), { rolls = true, moved = true,
				french_autocorrection = true, french_magickey = true,
				english_autocorrection = true, english_magickey = true })
		end)
	end)
end)

helpers.describe("the palette rows", function()
	helpers.it("say what each live hotstring types and where it comes from", function()
		local mappings = {
			{ trigger = "t", replacement = "r", group = "rolls", is_private = true },
			{ trigger = "a", replacement = "r", group = "rolls", action = "x" },
			{ trigger = "w", replacement = "r", group = "rolls", workflow = {} },
			{ trigger = "m", replacement = "r", group = "rolls", template = true },
			{ trigger = "k", replacement = "r", group = "rolls", has_key_tokens = true },
			{ trigger = "p", replacement = "r", group = "personal" },
			{ trigger = "f", replacement = "r", group = "rolls", personal_source = {} },
		}
		World.booted({ categories = { rolls = {}, personal = {} }, mappings = mappings,
			choices = "[hotstrings.groups]\nrolls = true\npersonal = true\n" }, function(_, config)
			local rows = {}
			for _, row in ipairs(config.palette_mappings()) do
				rows[row.trigger] = { row.kind, row.is_private, row.personal, row.output, row.record.trigger }
			end
			helpers.assert_eq(rows, {
				t = { "text", true, false, "r", "t" }, a = { "action", false, false, "r", "a" },
				w = { "action", false, false, "r", "w" }, m = { "template", false, false, "r", "m" },
				k = { "keys", false, false, "r", "k" }, p = { "text", false, true, "r", "p" },
				f = { "text", false, true, "r", "f" },
			})
		end)
	end)

	helpers.it("answers the folder the owner reads", function()
		World.booted({}, function(w, config) helpers.assert_eq(config.get_config_dir(), w.hot) end)
	end)
end)

helpers.describe("the choices the cleanup must keep", function()
	helpers.it("warns about one naming nothing this build ships", function()
		World.booted({ categories = { rolls = {} } }, function(w, config)
			local marked = {}
			config.mark_config_reads({ hotstrings = { groups = { rolls = true, gone = true } } },
				function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
			helpers.assert_eq(marked, { "hotstrings.groups.rolls" })
			helpers.assert_eq(World.logged(w, "warn", "no loaded hotstring category has this id"), 1)
		end)
	end)
end)

return helpers
