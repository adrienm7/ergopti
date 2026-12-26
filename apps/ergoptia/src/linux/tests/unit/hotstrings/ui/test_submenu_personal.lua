--- tests/unit/hotstrings/ui/test_submenu_personal.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Personal Section Test (Linux driver)
--- DESCRIPTION:
--- The personal section: the editor and import rows, the editor's preferences,
--- and the list of the user's own categories.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")

local find, at = World.find, World.at

local EDITOR, IMPORT = "menu.hotstrings.open_editor", "menu.hotstrings.import"
local CLOSE, DEFAULT = "menu.hotstrings.close_on_add", "default "
local EMPTY = "menu.hotstrings.no_group_loaded"
local PREF_FAILED = { "dialog.personal_info.save_failed_title", "common.error_title" }

--- The rows of the personal section.
local function section(world)
	local rows = world.rows()
	local _, from = find(rows, "§menu.hotstrings.personal_header")
	local _, to = find(rows, "§menu.extensions.header")
	local out = {}
	for index = from + 1, to - 2 do out[#out + 1] = rows[index] end
	return out
end

--- The user's own pack with two sections.
local function own_pack(world)
	world.texts["category.personal"] = "Own"
	world.groups = { "personal" }
	world.categories.personal = { count = 3, sections_order = { "work", "home" },
		sections = { work = { count = 2, description = "Work" }, home = { count = 1, description = "Home" } } }
end





-- ===============================
-- ===============================
-- ======= 1/ The controls =======
-- ===============================
-- ===============================

helpers.describe("personal hotstring controls (linux)", function()
	helpers.it("shows the editor, the default section, closing on add and the own packs", function()
		World.run(function(world)
			own_pack(world)
			world.prefs = { default_section = "home", auto_close = true }
		end, function(world)
			local rows = section(world)
			helpers.assert_eq(World.titles(rows),
				{ EDITOR, IMPORT, DEFAULT .. "home", CLOSE, "-", "Own (3)" })
			helpers.assert_eq(at(rows, CLOSE).checked, true)
			helpers.assert_eq(World.titles(at(rows, DEFAULT).menu), { "common.none", "work", "home" })
			helpers.assert_eq(at(rows, DEFAULT, "home").checked, true)
			helpers.assert_eq(at(rows, DEFAULT, "work").checked, false)
			helpers.assert_eq(at(rows, DEFAULT, "common.none").checked, false)
		end)
	end)

	helpers.it("shows no default and no closing on add while neither is set", function()
		for _, unset in ipairs({ "", "nil" }) do
			World.run(function(world)
				own_pack(world)
				world.prefs = { default_section = unset == "" and "" or nil }
			end, function(world)
				local rows = section(world)
				helpers.assert_true(find(rows, DEFAULT .. "common.none") ~= nil, World.text(rows))
				helpers.assert_eq(at(rows, DEFAULT, "common.none").checked, true)
				helpers.assert_eq(at(rows, CLOSE).checked, false)
			end)
		end
	end)

	helpers.it("saves a picked default section and closing on add", function()
		World.run(own_pack, function(world)
			local rows = section(world)
			helpers.assert_eq(at(rows, DEFAULT, "work").fn(), true)
			helpers.assert_eq(at(rows, DEFAULT, "common.none").fn(), true)
			helpers.assert_eq(at(rows, CLOSE).fn(), true)
			helpers.assert_eq(Owners.calls(world, "set_pref"), { { "default_section", "work" },
				{ "default_section", "" }, { "auto_close", true } })
			helpers.assert_eq(world.changes, 3)
			helpers.assert_eq(world.errors, {})
		end)
		World.run(function(world) own_pack(world); world.prefs.auto_close = true end, function(world)
			at(section(world), CLOSE).fn()
			helpers.assert_eq(Owners.calls(world, "set_pref"), { { "auto_close", false } })
		end)
		World.run(function(world) own_pack(world); world.ctx.on_menu_changed = nil end, function(world)
			helpers.assert_eq(at(section(world), CLOSE).fn(), true)
		end)
	end)

	helpers.it("reports a preference it cannot save", function()
		for _, refusal in ipairs({ false, "yes" }) do
			World.run(function(world) own_pack(world); world.answers.set_pref = refusal end, function(world)
				helpers.assert_eq(at(section(world), DEFAULT, "work").fn(), false)
				helpers.assert_eq(world.errors, { PREF_FAILED })
				helpers.assert_eq(World.logged(world, "error"), { "Hotstring editor preference could not be saved." })
				helpers.assert_eq(world.changes, 0)
			end)
		end
	end)
end)

helpers.describe("personal hotstring editor rows (linux)", function()
	helpers.it("offers only the empty default without the user's own pack", function()
		for _, strip in ipairs({ function(world) world.config.get_category = nil end, function() end,
			function(world) world.categories.personal = {} end }) do
			World.run(strip, function(world)
				helpers.assert_eq(World.titles(at(section(world), DEFAULT).menu), { "common.none" })
			end)
		end
	end)

	helpers.it("opens the editor and the import", function()
		World.run(nil, function(world)
			local rows = section(world)
			at(rows, EDITOR).fn()
			helpers.assert_eq(world.shown, { "hotstring_editor" })
			helpers.assert_eq(at(rows, IMPORT).fn(), "imported")
			helpers.assert_true(rawequal(Owners.calls(world, "open_import")[1][1], world.ctx.webview))
		end)
	end)

	helpers.it("greys the editor and the import without a webview manager", function()
		for _, webview in ipairs({ false, "text", { show = true } }) do
			World.run(function(world) world.ctx.webview = webview or nil end, function(world)
				local rows = section(world)
				helpers.assert_eq(at(rows, EDITOR).disabled, true)
				helpers.assert_eq(at(rows, IMPORT).disabled, true)
			end)
		end
	end)

	helpers.it("draws each of the editor and import rows that is declared", function()
		for index, expected in ipairs({ IMPORT, EDITOR }) do
			World.run(function(world)
				world.manifest = function(root) table.remove(root.personal_hotstring_commands, index) end
			end, function(world)
				local rows = section(world)
				helpers.assert_eq(rows[1].title, expected)
				helpers.assert_eq(rows[2].title, DEFAULT .. "common.none")
			end)
		end
	end)

	helpers.it("keeps the editor rows and says why the preferences are missing", function()
		for _, bridge in ipairs({ false, { open_import = function() end }, { get_pref = "no" } }) do
			World.run(function(world)
				world.modules["hotstrings.ui.hotstring_editor.bridge"] = bridge
			end, function(world)
				local rows = section(world)
				helpers.assert_eq(World.titles(rows), { EDITOR, IMPORT, "-", EMPTY })
				helpers.assert_contains(table.concat(World.logged(world, "error"), "\n"),
					"The hotstring editor bridge is unavailable — its preferences cannot be shown.")
			end)
		end
	end)

	helpers.it("draws no menu when a declared default choice cannot be drawn", function()
		World.run(function(world)
			own_pack(world)
			world.manifest = function(root) root.hotstring_personal_default_choice = {} end
		end, function(world)
			helpers.assert_nil(world.build())
		end)
	end)
end)

helpers.describe("personal hotstring frames and packs (linux)", function()
	helpers.it("draws an empty personal section when one of its frames is not declared", function()
		for _, key in ipairs({ "hotstring_personal_default_frame", "hotstring_personal_default_parent",
			"hotstring_personal_controls_frame", "hotstring_personal_content_frame" }) do
			World.run(function(world)
				own_pack(world)
				world.manifest = function(root) root[key] = {} end
			end, function(world)
				local text = World.text(world.rows())
				helpers.assert_contains(text, "§menu.hotstrings.personal_header")
				local errors = World.logged(world, "error")
				helpers.assert_eq(#errors, 1, table.concat(errors, "\n"))
				helpers.assert_nil(text:find(EDITOR, 1, true), key)
				helpers.assert_nil(text:find("Own (3)", 1, true), key)
			end)
		end
	end)

	helpers.it("stops at an undeclared frame with an empty list too", function()
		World.run(function(world)
			world.manifest = function(root) root.hotstring_personal_content_frame = {} end
		end, function(world)
			world.rows()
			local errors = World.logged(world, "error")
			helpers.assert_eq(#errors, 1, table.concat(errors, "\n"))
		end)
	end)

	helpers.it("says no group is loaded, on a row that does nothing", function()
		World.run(nil, function(world)
			local rows = section(world)
			local empty = rows[#rows]
			helpers.assert_eq(empty.title, EMPTY)
			helpers.assert_eq(type(empty.fn), "function")
			local calls = #world.calls
			helpers.assert_nil(empty.fn())
			helpers.assert_eq(#world.calls, calls)
		end)
		World.run(own_pack, function(world)
			local rows = section(world)
			helpers.assert_nil((find(rows, EMPTY)))
		end)
	end)

	helpers.it("lists only what the user wrote: no classified, language or extension pack", function()
		World.run(function(world)
			own_pack(world)
			world.packs = { { id = "fr", locale = "fr", categories = { "words" } } }
			world.groups = { "rolls", "autocorrection", "dynamic_hotstrings", "fr_words", "ext:a:b", "personal" }
			for _, id in ipairs(world.groups) do
				world.categories[id] = world.categories[id] or { description = "Pack " .. id }
			end
		end, function(world)
			local rows = section(world)
			local titles = World.titles(rows)
			helpers.assert_eq({ titles[#titles - 1], titles[#titles] }, { "-", "Own (3)" })
		end)
	end)
end)
