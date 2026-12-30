--- tests/unit/hotstrings/ui/test_submenu_personal_files.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Personal File Test (Linux driver)
--- DESCRIPTION:
--- One personal file's category: its controls, what each click writes, what
--- closes when the file is no longer the one the menu was drawn for, and the
--- rows of empty and unreadable sources.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")

local find, at = World.find, World.at

local ENABLED, DELAY, TOOLTIP = "menu.common.enabled", "hs_config.label_delay", "hs_config.label_tooltip"
local GONE = " — menu.hotstrings.personal_source_unavailable"
local SOURCE = PersonalFiles.describe({ "work", "mail.toml" })
local NAME = "work / mail"

--- One loaded personal file with a section, bound while world.bound holds.
local function file(world)
	world.bound, world.blocked, world.show_tooltip = true, {}, false
	world.groups = { SOURCE.id }
	world.categories[SOURCE.id] = { count = 2, personal_source = SOURCE, sections_order = { "s" },
		sections = { s = { count = 2, description = "Signature" } } }
	world.config.personal_file_scope_binding = function(id)
		world.asked_binding = id
		return { current = function() return world.bound end }
	end
	world.config.personal_metadata_controls = function(id) return { file = world.blocked, id = id } end
	world.config.resolve = function(id) return { show_tooltip = id == SOURCE.id and world.show_tooltip } end
end

--- The file's submenu rows.
local function rows_of(world) return at(world.rows(), NAME).menu end





-- ===============================
-- ===============================
-- ======= 1/ A bound file =======
-- ===============================
-- ===============================

helpers.describe("personal file category (linux)", function()
	helpers.it("shows its name, its file controls first and its sections", function()
		World.run(file, function(world)
			local row = at(world.rows(), NAME)
			helpers.assert_eq(row.title, NAME .. " (2)")
			local titles = World.titles(row.menu)
			helpers.assert_eq({ titles[1], titles[2], titles[3], titles[4], titles[5], titles[6] },
				{ ENABLED, DELAY, "hs_config.label_priority", "hs_config.label_color", TOOLTIP,
					"menu.hotstrings.scope_enable_all" })
			helpers.assert_eq(at(row.menu, ENABLED).checked, true)
			helpers.assert_eq(at(row.menu, TOOLTIP).checked, false)
			helpers.assert_eq(world.asked_binding, SOURCE.id)
			helpers.assert_nil(at(row.menu, DELAY).disabled)
		end)
		World.run(function(world) file(world); world.show_tooltip = true; world.gates[SOURCE.id] = false end,
			function(world)
				helpers.assert_eq(at(rows_of(world), TOOLTIP).checked, true)
				helpers.assert_eq(at(rows_of(world), ENABLED).checked, false)
			end)
	end)

	helpers.it("names a file without a label after its last component", function()
		local hidden = PersonalFiles.describe({ "work", ".toml" })
		local bare = PersonalFiles.describe({ ".toml" })
		World.run(function(world)
			world.groups = { bare.id }
			world.categories[bare.id] = { personal_source = bare }
		end, function(world)
			helpers.assert_true(find(world.rows(), ".toml (0)") ~= nil, World.text(world.rows()))
		end)
		World.run(function(world)
			world.groups = { hidden.id }
			world.categories[hidden.id] = { personal_source = hidden }
		end, function(world)
			helpers.assert_true(find(world.rows(), "work /  (0)") ~= nil, World.text(world.rows()))
		end)
	end)

	helpers.it("treats a source it cannot vouch for as an ordinary pack", function()
		World.run(function(world)
			file(world)
			world.categories[SOURCE.id].personal_source = { id = SOURCE.id }
			world.categories[SOURCE.id].description = "Loose"
		end, function(world)
			helpers.assert_true(find(world.rows(), "Loose (2)") ~= nil, World.text(world.rows()))
		end)
		World.run(function(world)
			world.groups = { "plain" }
			world.categories.plain = { personal_source = SOURCE, description = "Plain" }
		end, function(world)
			local row = at(world.rows(), "Plain (0)")
			helpers.assert_nil((find(row.menu, ENABLED)))
		end)
	end)
end)

helpers.describe("personal file controls (linux)", function()
	for _, case in ipairs({ { false, "enable_group" }, { true, "disable_group" } }) do
		local on, writer = case[1], case[2]
		helpers.it("switches the file " .. (on and "off" or "on") .. " and announces it", function()
			World.run(function(world) file(world); world.gates[SOURCE.id] = on end, function(world)
				helpers.assert_eq(at(rows_of(world), ENABLED).fn(), true)
				helpers.assert_eq(Owners.calls(world, writer), { { SOURCE.id } })
				helpers.assert_eq(world.features, { { NAME, not on } })
				helpers.assert_eq(world.changes, 1)
			end)
			World.run(function(world)
				file(world)
				world.gates[SOURCE.id] = on
				world.answers[writer] = "yes"
			end, function(world)
				helpers.assert_eq(at(rows_of(world), ENABLED).fn(), false)
				helpers.assert_eq(world.features, {})
				helpers.assert_eq(world.changes, 0)
			end)
		end)
	end

	helpers.it("never takes the opposite switch when the catalogue lacks one, and says so", function()
		for writer, opposite in pairs({ enable_group = "disable_group", disable_group = "enable_group" }) do
			World.run(function(world)
				file(world)
				world.gates[SOURCE.id] = writer == "disable_group"
				world.config[writer] = nil
			end, function(world)
				helpers.assert_eq(at(rows_of(world), ENABLED).fn(), false)
				helpers.assert_eq(#Owners.calls(world, opposite), 0)
				helpers.assert_contains(table.concat(World.logged(world, "error"), "\n"), "the catalogue lacks its method.")
			end)
		end
	end)

	helpers.it("writes the tooltip switch", function()
		World.run(file, function(world)
			helpers.assert_eq(at(rows_of(world), TOOLTIP).fn(), true)
			helpers.assert_eq(Owners.calls(world, "set_personal_metadata"), { { SOURCE.id, nil, "show_tooltip", true } })
			helpers.assert_eq(world.changes, 1)
		end)
		World.run(function(world) file(world); world.answers.set_personal_metadata = "yes" end, function(world)
			helpers.assert_eq(at(rows_of(world), TOOLTIP).fn(), false)
		end)
		World.run(function(world) file(world); world.ctx.on_menu_changed = nil end, function(world)
			helpers.assert_eq(at(rows_of(world), TOOLTIP).fn(), true)
		end)
	end)

	helpers.it("opens the settings window to edit the other fields", function()
		World.run(file, function(world)
			helpers.assert_eq(at(rows_of(world), DELAY).fn(), true)
			helpers.assert_eq(world.shown, { "hotstrings_config_window" })
		end)
		for _, webview in ipairs({ false, { show = 1 }, { show = function() return "yes" end } }) do
			World.run(function(world) file(world); world.ctx.webview = webview or nil end, function(world)
				helpers.assert_eq(at(rows_of(world), DELAY).fn(), false)
				helpers.assert_eq(world.changes, 0)
			end)
		end
	end)

	helpers.it("grays a field the file declares itself, and every field without controls", function()
		World.run(function(world) file(world); world.blocked.delay = true end, function(world)
			local row = at(rows_of(world), DELAY)
			helpers.assert_eq(row.title, DELAY .. " — menu.hotstrings.personal_metadata_unavailable")
			helpers.assert_eq(row.disabled, true)
			helpers.assert_nil(at(rows_of(world), "hs_config.label_color").disabled)
		end)
		World.run(function(world) file(world); world.config.personal_metadata_controls = nil end, function(world)
			helpers.assert_eq(at(rows_of(world), DELAY).disabled, true)
			helpers.assert_nil(at(rows_of(world), ENABLED).disabled)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ A file that left =======
-- ===================================
-- ===================================

helpers.describe("personal file that is no longer the drawn one (linux)", function()
	helpers.it("says so and closes its bulk rows", function()
		for _, strip in ipairs({ function(world) world.bound = false end,
			function(world) world.bound = "yes" end,
			function(world) world.config.personal_file_scope_binding = nil end,
			function(world) world.config.personal_file_scope_binding = function() return "stale" end end,
			function(world) world.config.personal_file_scope_binding = function() return { current = true } end end }) do
			World.run(function(world) file(world); strip(world) end, function(world)
				local row = at(world.rows(), NAME)
				helpers.assert_eq(row.title, NAME .. " (2)" .. GONE)
				helpers.assert_eq(at(row.menu, "menu.hotstrings.scope_enable_all").disabled, true)
				helpers.assert_eq(at(row.menu, "menu.hotstrings.scope_disable_all").disabled, true)
				helpers.assert_true(find(row.menu, "healthcheck.state.unavailable") ~= nil)
			end)
		end
	end)

	helpers.it("writes nothing once the file left after the menu was drawn", function()
		World.run(file, function(world)
			local rows = rows_of(world)
			world.bound = false
			helpers.assert_eq(at(rows, "Signature (2)").fn(), false)
			helpers.assert_eq(at(rows, "menu.hotstrings.scope_enable_all").fn(), false)
			helpers.assert_eq(at(rows, ENABLED).fn(), false)
			helpers.assert_eq(Owners.calls(world, "toggle_section"), {})
			helpers.assert_eq(Owners.calls(world, "set_category_scope_enabled"), {})
			helpers.assert_eq(Owners.calls(world, "disable_group"), {})
		end)
	end)

	helpers.it("writes a bound file's section and whole scope", function()
		World.run(file, function(world)
			helpers.assert_eq(at(rows_of(world), "Signature (2)").fn(), true)
			helpers.assert_eq(at(rows_of(world), "menu.hotstrings.scope_disable_all").fn(), true)
			helpers.assert_eq(#Owners.calls(world, "toggle_section"), 1)
			helpers.assert_eq(#Owners.calls(world, "set_category_scope_enabled"), 1)
		end)
	end)
end)

helpers.describe("empty and unreadable personal sources (linux)", function()
	helpers.it("lists each empty source once, marked when it cannot be bound", function()
		local empty = PersonalFiles.describe({ "empty.toml" })
		World.run(function(world)
			file(world)
			world.config.personal_file_sources = function()
				return { { descriptor = SOURCE }, { descriptor = empty }, { descriptor = empty },
					{ descriptor = { id = "forged" } } }
			end
		end, function(world)
			local titles = World.titles(world.rows())
			local text = table.concat(titles, "|")
			helpers.assert_contains(text, "close_on_add|-|" .. NAME .. " (2)|empty (0)|-|")
		end)
		for _, strip in ipairs({ function(world) world.config.personal_file_scope_binding = nil end,
			function(world) world.config.personal_file_scope_binding = function() return nil end end }) do
			World.run(function(world)
				world.config.personal_file_sources = function() return { { descriptor = empty } } end
				strip(world)
			end, function(world)
				local row = at(world.rows(), "empty (0)")
				helpers.assert_eq(row.title, "empty (0)" .. GONE)
			end)
		end
	end)

	helpers.it("counts an empty source and an unreadable folder as content", function()
		local sources = {
			personal_file_sources = { { descriptor = PersonalFiles.describe({ "empty.toml" }) } },
			personal_unavailable_directories = { { label = "Locked folder" } },
		}
		for name, listed in pairs(sources) do
			World.run(function(world) world.config[name] = function() return listed end end, function(world)
				local text = World.text(world.rows())
				local shown = name == "personal_file_sources" and "empty (0)" or "Locked folder"
				helpers.assert_contains(text, "close_on_add|-|" .. shown)
				local _, from = text:find("§menu.hotstrings.personal_header", 1, true)
				local section = text:sub(from, text:find("§menu.extensions.header", 1, true))
				helpers.assert_nil(section:find("menu.hotstrings.no_group_loaded", 1, true), text)
			end)
		end
	end)

	helpers.it("lists an unreadable folder with its grayed reason", function()
		World.run(function(world)
			world.config.personal_unavailable_directories = function() return { { label = "Locked folder" } } end
		end, function(world)
			local row = at(world.rows(), "Locked folder")
			helpers.assert_eq(#row.menu, 1)
			helpers.assert_eq(row.menu[1].disabled, true)
		end)
	end)
end)
