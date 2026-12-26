--- tests/unit/hotstrings/ui/test_submenu_categories.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Category Test (Linux driver)
--- DESCRIPTION:
--- One category of the Hotstrings submenu: its caption and tick, its sections,
--- the boundaries between them, its bulk and file rows, and what a click writes,
--- announces or reports when it is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")
local RowEntries = require("menu.engine.rows.row_entries")

local find, at = World.find, World.at

local FAILURE = { "dialog.bulk_toggle.save_failed", "common.error_title" }

--- The catalogue most cases draw: one category with two parted sections.
local function catalogue(world)
	world.ctx.dyn_hotstrings = Owners.dynamic(world)
	world.groups = { "autocorrection" }
	world.categories = { autocorrection = { count = 9, path = "/packs/a.toml", description = { en = "Auto", fr = "Auto FR" },
		sections_order = { "-", "first", "-", "-", "bound", "ghost", "second", "-" },
		sections = { first = { count = 1, description = "First" },
			bound = { count = 5, description = "Bound", extension = { id = "ext", name = "Ext" } },
			second = { count = 2, description = { en = "Second", fr = "Deuxième" } } } } }
	world.active = { autocorrection = 3 }
end

--- The category's submenu row.
local function category(world) return at(world.rows(), "Auto (3)") end





-- ================================
-- ================================
-- ======= 1/ What it shows =======
-- ================================
-- ================================

helpers.describe("Hotstrings category row (linux)", function()
	helpers.it("shows the active count, its rows and each section once between boundaries", function()
		World.run(catalogue, function(world)
			local row = category(world)
			helpers.assert_eq(row.title, "Auto (3)")
			helpers.assert_eq(row.checked, true)
			helpers.assert_eq(World.titles(row.menu), { "menu.hotstrings.scope_enable_all",
				"menu.hotstrings.scope_disable_all", "menu.hotstrings.open_file", "-", "First (1)", "-", "Second (2)" })
			helpers.assert_eq(at(row.menu, "First (1)").checked, true)
			helpers.assert_eq(RowEntries.of(row), "autocorrection")
			helpers.assert_eq(RowEntries.of(at(row.menu, "First (1)")), "first")
			helpers.assert_true(RowEntries.is_switch(at(row.menu, "First (1)")))
		end)
	end)

	helpers.it("grays and keeps the ticks of a closed category", function()
		World.run(function(world)
			catalogue(world)
			world.gates.autocorrection = false
			world.unchecked["autocorrection.second"] = true
		end, function(world)
			local row = category(world)
			helpers.assert_eq(row.checked, false)
			helpers.assert_eq(at(row.menu, "First (1)").checked, true)
			helpers.assert_eq(at(row.menu, "First (1)").disabled, true)
			helpers.assert_eq(at(row.menu, "Second (2)").checked, false)
		end)
	end)

	helpers.it("is unchecked when it fires nothing or its gate cannot be read", function()
		for _, strip in ipairs({ function(world) world.active.autocorrection = 0 end,
			function(world) world.config.is_group_enabled = nil end }) do
			World.run(function(world) catalogue(world); strip(world) end, function(world)
				local row = at(world.rows(), "Auto (")
				helpers.assert_eq(row.checked, false)
			end)
		end
	end)

	helpers.it("reads the ticks from whichever section reader the configuration has", function()
		World.run(function(world)
			catalogue(world)
			world.config.is_section_checked = nil
			world.unchecked["autocorrection.second"] = true
		end, function(world)
			local row = category(world)
			helpers.assert_eq(at(row.menu, "First (1)").checked, true)
			helpers.assert_eq(at(row.menu, "Second (2)").checked, false)
		end)
		World.run(function(world)
			catalogue(world)
			world.config.is_section_checked, world.config.is_section_enabled = nil, nil
		end, function(world)
			helpers.assert_eq(at(category(world).menu, "First (1)").checked, false)
		end)
	end)

	helpers.it("counts the file's total without a live count, and zero without either", function()
		World.run(function(world) catalogue(world); world.config.active_count = nil end, function(world)
			helpers.assert_eq(at(world.rows(), "Auto (").title, "Auto (9)")
		end)
		World.run(function(world)
			catalogue(world)
			world.config.active_count = nil
			world.categories.autocorrection.count = nil
		end, function(world)
			helpers.assert_eq(at(world.rows(), "Auto (").title, "Auto (0)")
		end)
	end)
end)

helpers.describe("Hotstrings category names and counts (linux)", function()
	helpers.it("counts a section without a count as empty, and ticks a single hotstring", function()
		World.run(function(world)
			catalogue(world)
			world.categories.autocorrection.sections.first.count = nil
			world.active.autocorrection = 1
		end, function(world)
			local row = at(world.rows(), "Auto (1)")
			helpers.assert_eq(row.checked, true)
			helpers.assert_true(find(row.menu, "First (0)") ~= nil, World.text(row.menu))
		end)
	end)

	helpers.it("treats an empty translated name as no name", function()
		World.run(function(world)
			world.groups = { "hollow" }
			world.categories.hollow = { description = { en = "" }, sections_order = { "s" },
				sections = { s = { count = 1, description = "S" } } }
		end, function(world)
			helpers.assert_true(find(world.rows(), "menu.hotstrings.unnamed_entry (0)") ~= nil, World.text(world.rows()))
		end)
	end)

	helpers.it("names a category and its sections as unnamed, and says so once each", function()
		World.run(function(world)
			world.ctx.dyn_hotstrings = Owners.dynamic(world)
			world.groups = { "nameless", "empty", "blank", "gone" }
			world.categories = {
				nameless = { sections_order = { "s" }, sections = { s = { count = 1 } } },
				empty = { description = {}, sections_order = { "s" }, sections = { s = { count = 1, description = "" } } },
				blank = { description = "", sections_order = { "t" }, sections = { t = { description = { fr = "Seul" } } } },
			}
		end, function(world)
			local rows = world.rows()
			helpers.assert_eq(World.text(rows):match("menu%.hotstrings%.unnamed_entry %(0%)") ~= nil, true, World.text(rows))
			local unnamed = 0
			for _, row in ipairs(rows) do
				if row.title:find("menu.hotstrings.unnamed_entry", 1, true) == 1 then
					unnamed = unnamed + 1
					helpers.assert_true(find(row.menu, "menu.hotstrings.unnamed_entry (") ~= nil
						or unnamed == 4, "its section is unnamed too: " .. World.text(row.menu))
				end
			end
			helpers.assert_eq(unnamed, 4)
			local errors = World.logged(world, "error")
			table.sort(errors)
			local expected = {}
			for _, entry in ipairs({ "category 'blank'", "category 'empty'", "category 'gone'", "category 'nameless'",
				"section 's'", "section 't'" }) do
				expected[#expected + 1] = "Hotstring " .. entry .. " has no description in its file; the tray names it as unnamed."
			end
			helpers.assert_eq(errors, expected)
			world.logs = {}
			world.rows()
			helpers.assert_eq(#World.logged(world, "error"), 6, "the next build reports them again")
		end)
	end)

	helpers.it("takes the translated family name of a plain-string pack", function()
		World.run(function(world)
			world.groups = { "personal", "other" }
			world.categories = { personal = { description = "raw" }, other = { description = "Plain words" } }
			world.texts["category.personal"] = "My hotstrings"
		end, function(world)
			local rows = world.rows()
			helpers.assert_true(find(rows, "My hotstrings (0)") ~= nil, World.text(rows))
			helpers.assert_true(find(rows, "Plain words (0)") ~= nil, World.text(rows))
		end)
	end)
end)

helpers.describe("Hotstrings category languages and records (linux)", function()
	helpers.it("names packs and sections in the user's language, else English", function()
		for locale, names in pairs({ fr = { "Auto FR", "Deuxième (2)" }, de = { "Auto", "Second (2)" } }) do
			World.run(function(world) catalogue(world); world.locale = locale end, function(world)
				local row = at(world.rows(), names[1] .. " (3)")
				helpers.assert_true(find(row.menu, names[2]) ~= nil, World.text(row.menu))
			end)
		end
	end)

	helpers.it("names packs in English when the language cannot be read", function()
		for _, broken in ipairs({ function(i18n) i18n.get_locale = nil end,
			function(i18n) i18n.get_locale = function() return "" end end,
			function(i18n) i18n.get_locale = function() return 7 end end, false }) do
			World.run(function(world)
				catalogue(world)
				world.categories.autocorrection.sections_order = {}
				world.locale = "fr"
				local i18n = world.modules["core.i18n.engine.i18n"]
				if broken then broken(i18n) else world.modules["core.i18n.engine.i18n"] = false end
			end, function(world)
				helpers.assert_true(find(world.rows(), "Auto (3)") ~= nil, World.text(world.rows()))
			end)
		end
	end)

	helpers.it("draws a category that is loaded without its record", function()
		for _, strip in ipairs({ function(world) world.categories = {} end,
			function(world) world.config.get_category = nil end,
			function(world) world.categories.autocorrection.sections_order = nil end,
			function(world) world.categories.autocorrection.sections = nil end }) do
			World.run(function(world)
				catalogue(world)
				world.texts["category.autocorrection"] = "Auto"
				world.categories.autocorrection.description = nil
				strip(world)
			end, function(world)
				local row = at(world.rows(), "Auto (3)")
				helpers.assert_eq(World.titles(row.menu)[1], "menu.hotstrings.scope_enable_all")
				helpers.assert_nil(find(row.menu, "First (1)"))
			end)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Section boundaries =======
-- =====================================
-- =====================================

--- Makes the renderer answer the declared boundary with the given rows.
local function boundary_is(rows)
	return function(world)
		catalogue(world)
		local template = world.renderer.template_rows
		world.renderer.template_rows = function(key, ...)
			if key == "hotstrings_parameter_boundary" then return rows end
			return template(key, ...)
		end
	end
end

helpers.describe("Hotstrings category boundaries (linux)", function()
	helpers.it("needs no boundary for a category listing only separators", function()
		World.run(function(world)
			boundary_is(nil)(world)
			world.categories.autocorrection.sections_order = { "-", "-" }
		end, function(world)
			helpers.assert_true(find(world.rows(), "Auto (3)") ~= nil, World.text(world.rows()))
		end)
	end)

	helpers.it("publishes no language holding a category it cannot part", function()
		for _, rows in ipairs({ {}, { { separator = true }, extra = true },
			{ { separator = true, label = "x" } } }) do
			World.run(function(world)
				boundary_is(rows)(world)
				world.packs = { { id = "fr", locale = "fr", categories = { "words" } } }
				world.groups = { "fr_words" }
				world.categories.fr_words = world.categories.autocorrection
			end, function(world)
				helpers.assert_nil((find(world.rows(), "🇫🇷 Français")), World.text(world.rows()))
			end)
		end
	end)

	helpers.it("withholds a category whose declared boundary is not one plain rule", function()
		local marked = setmetatable({ { separator = true } }, {})
		for _, case in ipairs({ { rows = "none" }, { rows = marked }, { rows = {} },
			{ rows = { { separator = true }, { separator = true } } }, { rows = { true } },
			{ rows = { setmetatable({ separator = true }, {}) } }, { rows = { { separator = "yes" } } },
			{ rows = { { separator = true }, extra = true }, quiet = true },
			{ rows = { { separator = true, label = "x" } }, quiet = true } }) do
			World.run(boundary_is(case.rows ~= "none" and case.rows or nil), function(world)
				local rows = world.rows()
				helpers.assert_nil(find(rows, "Auto ("), World.text(rows))
				if not case.quiet then
					local errors = table.concat(World.logged(world, "error"), "\n")
					helpers.assert_true(errors:find("Declared hotstring section boundary unavailable.", 1, true) ~= nil, errors)
				end
			end)
		end
	end)

	helpers.it("needs no boundary for a category without one", function()
		World.run(function(world)
			boundary_is(nil)(world)
			world.categories.autocorrection.sections_order = { "first", "second" }
		end, function(world)
			helpers.assert_eq(at(category(world).menu, "Second (2)").title, "Second (2)")
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ What it writes =======
-- =================================
-- =================================

helpers.describe("Hotstrings category clicks (linux)", function()
	helpers.it("toggles one section and announces its new state", function()
		World.run(catalogue, function(world)
			world.config.toggle_section = function(id, name)
				world.unchecked[id .. "." .. name] = true
				return true
			end
			helpers.assert_eq(at(category(world).menu, "First (1)").fn(), true)
			helpers.assert_eq(world.features, { { "First", false } })
		end)
		for _, checked_reader in ipairs({ true, false }) do
			World.run(function(world)
				catalogue(world)
				if not checked_reader then world.config.is_section_checked = nil end
			end, function(world)
				helpers.assert_eq(at(category(world).menu, "Second (2)").fn(), true)
				helpers.assert_eq(Owners.calls(world, "toggle_section"), { { "autocorrection", "second" } })
				helpers.assert_eq(world.features, { { "Second", true } })
			end)
		end
		World.run(function(world)
			catalogue(world)
			world.config.is_section_checked, world.config.is_section_enabled = nil, nil
		end, function(world)
			at(category(world).menu, "First (1)").fn()
			helpers.assert_eq(world.features, { { "First", false } })
		end)
	end)

	helpers.it("reports a refused or failing section write", function()
		for answer, reason in pairs({ [false] = "owner-not-committed", raise = "owner-error", missing = "owner-not-committed" }) do
			World.run(function(world)
				catalogue(world)
				if answer == "missing" then world.config.toggle_section = nil
				else world.answers.toggle_section = answer end
			end, function(world)
				helpers.assert_eq(at(category(world).menu, "First (1)").fn(), false)
				helpers.assert_eq(world.errors, { FAILURE })
				helpers.assert_eq(World.logged(world, "error"),
					{ "Hotstring section toggle refused for 'autocorrection.first' (" .. reason .. ")." })
				helpers.assert_eq(world.features, {})
			end)
		end
	end)
end)

helpers.describe("Hotstrings category scope and file rows (linux)", function()
	for title, enabled in pairs({ ["menu.hotstrings.scope_enable_all"] = true,
		["menu.hotstrings.scope_disable_all"] = false }) do
		helpers.it("writes the whole category " .. (enabled and "on" or "off"), function()
			World.run(catalogue, function(world)
				helpers.assert_eq(at(category(world).menu, title).fn(), true)
				helpers.assert_eq(Owners.calls(world, "set_category_scope_enabled"), { { { "autocorrection" }, enabled } })
				helpers.assert_eq(world.features, { { "Auto", enabled } })
			end)
			for answer, reason in pairs({ [false] = "owner-not-committed", raise = "owner-error" }) do
				World.run(function(world)
					catalogue(world)
					world.answers.set_category_scope_enabled = answer
				end, function(world)
					helpers.assert_eq(at(category(world).menu, title).fn(), false)
					helpers.assert_eq(world.errors, { FAILURE })
					helpers.assert_eq(World.logged(world, "error"),
						{ "Hotstring category scope refused for 'autocorrection' (" .. reason .. ")." })
					helpers.assert_eq(world.features, {})
				end)
			end
		end)
	end

	helpers.it("opens the pack's own file, when something can open it", function()
		World.run(catalogue, function(world)
			helpers.assert_eq(at(category(world).menu, "menu.hotstrings.open_file").fn(), true)
			helpers.assert_eq(world.opened, { "/packs/a.toml" })
		end)
		World.run(function(world) catalogue(world); world.ctx.on_open_file = nil end, function(world)
			local row = at(category(world).menu, "menu.hotstrings.open_file")
			helpers.assert_eq(row.disabled, true)
		end)
		World.run(function(world) catalogue(world); world.categories.autocorrection.path = nil end, function(world)
			helpers.assert_nil(find(category(world).menu, "menu.hotstrings.open_file"))
		end)
		World.run(function(world)
			catalogue(world)
			world.manifest = function(root) root.hotstring_file_commands = {} end
		end, function(world)
			helpers.assert_nil(find(category(world).menu, "menu.hotstrings.open_file"))
			helpers.assert_eq(World.titles(category(world).menu)[1], "menu.hotstrings.scope_enable_all")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Manifest classes =======
-- ===================================
-- ===================================

helpers.describe("Hotstrings manifest classes (linux)", function()
	helpers.it("lists the standard class under both spellings of its ids", function()
		World.run(function(world)
			world.groups = { "magic_key", "distancesreduction", "rolls", "mine" }
			world.categories = { magic_key = { description = "Magic" }, mine = { description = "Mine" },
				distancesreduction = { description = "Distances" }, rolls = { description = "Rolls" } }
			world.manifest = function(root)
				root.hotstring_groups.standard = { "distances_reduction", "magic_key" }
			end
		end, function(world)
			local titles = World.titles(world.rows())
			local text = table.concat(titles, "|")
			helpers.assert_true(text:find("§menu.hotstrings.header_common|Magic (0)|Distances (0)|", 1, true) ~= nil, text)
			helpers.assert_nil(text:find("Distances (0)|menu.hotstrings.no_group_loaded", 1, true), text)
		end)
	end)

	helpers.it("says no group is loaded when the standard class is empty", function()
		World.run(nil, function(world)
			helpers.assert_true(find(world.rows(), "menu.hotstrings.no_group_loaded") ~= nil)
		end)
		for _, strip in ipairs({
			function(world) world.renderer.status_rows = nil end,
			function(world)
				world.manifest = function(root)
					for _, row in ipairs(root.hotstrings_menu) do
						if row.id == "hotstring_categories_standard" then row.status_rows = nil end
					end
				end
			end,
		}) do
			World.run(strip, function(world)
				local text = World.text(world.rows())
				helpers.assert_true(text:find("header_common|category.dynamic_hotstrings", 1, true) ~= nil, text)
				helpers.assert_true(find(world.rows(), "menu.hotstrings.palette") ~= nil)
				helpers.assert_nil(table.concat(World.logged(world, "error"), "\n"):find("raised", 1, true))
			end)
		end
	end)

	helpers.it("classifies nothing when the manifest declares no class", function()
		World.run(function(world)
			world.groups = { "magic_key" }
			world.categories = { magic_key = { description = "Magic" } }
			world.manifest = function(root) root.hotstring_groups = nil end
		end, function(world)
			local text = World.text(world.rows())
			helpers.assert_true(text:find("header_common|menu.hotstrings.no_group_loaded", 1, true) ~= nil, text)
			helpers.assert_true(text:find("menu.hotstrings.close_on_add|-|Magic (0)", 1, true) ~= nil, text)
		end)
	end)

	helpers.it("draws without a group list", function()
		for _, strip in ipairs({ function(c) c.get_groups = nil end, function(c) c.get_groups = function() return nil end end,
			function(c) c.language_packs = nil end }) do
			World.run(function(world) strip(world.config) end, function(world)
				helpers.assert_true(find(world.rows(), "menu.hotstrings.palette") ~= nil)
			end)
		end
	end)
end)
