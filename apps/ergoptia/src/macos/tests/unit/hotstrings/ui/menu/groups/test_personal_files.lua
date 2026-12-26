--- tests/unit/hotstrings/ui/menu/groups/test_personal_files.lua

--- ==============================================================================
--- MODULE: Personal Files And Module Choices
--- DESCRIPTION:
--- Personal files found on disk in the menu tree, their refusals, unreadable
--- folders, and the personal information module a category switch covers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")
local Files = require("hotstrings.engine.catalogue.personal_files")

local KEYS = "menu.hotstrings."
local NOTES = Files.describe({ "work", "notes.toml" }).id
local SCOPE = "settings.engine.scope.personal_file_scope"
local PREFERENCES = "settings.engine.preferences.preferences"
local PERSONAL = "hotstrings.engine.catalogue.personal_hotstrings"
local CONFIG = "hotstrings.ui.hotstrings_config_window"
local CONTROLS = "settings.engine.preferences.personal_file_controls"

-- The publication owner of a personal file's own settings.
local function controls_owner(desk)
	return {
		capture = function() return { record = { content = "" }, native = { current = function() return true end } } end,
		apply = function(_, _, field, value) desk.published = { field, value } return true end,
	}
end

local function with_files(body)
	helpers.with_fresh_modules({ SCOPE, PREFERENCES, PERSONAL, CONFIG, CONTROLS }, function()
		Desk.run(function(desk, ctx)
			desk.admitted, desk.choices_available, desk.blocked = true, true, {}
			desk.formats[KEYS .. "default_category_prefix"] = "Default: "
			package.loaded[SCOPE] = { bind = function() return function() return desk.admitted end end }
			package.loaded[PREFERENCES] = { personal_choices_available = function() return desk.choices_available end }
			package.loaded[PERSONAL] = { unavailable_directories = function() return desk.blocked end,
				adoption_current = function() return true end }
			package.loaded[CONTROLS] = controls_owner(desk)
			local Menu = require("hotstrings.ui.menu.hotstrings")
			desk.keymap.add_group(NOTES, { { name = "greetings", count = 4 } })
			ctx.hotfiles = { NOTES }
			ctx.personal_files = { { name = NOTES, admitted = true } }
			body(desk, ctx, function() return Rows.children(Menu.build_custom(ctx, { group_counts = {} })) end, Menu)
		end)
	end)
end

helpers.describe("a personal file in the menu", function()
	helpers.it("is filed under its folder and named without its extension", function()
		with_files(function(_, _, rows)
			local folder = Rows.get(rows(), "work (4)")
			helpers.assert_eq(Rows.titles(Rows.children(folder)), { "notes (4)" })
			helpers.assert_true(Rows.find(Rows.children(folder), "greetings (4)") ~= nil)
		end)
	end)

	helpers.it("keeps its row while it has no section", function()
		with_files(function(desk, _, rows)
			desk.keymap.sections[NOTES] = {}
			helpers.assert_eq(Rows.titles(Rows.children(Rows.get(rows(), "work"))), { "notes" })
		end)
	end)

	helpers.it("says when the file cannot be used", function()
		with_files(function(_, ctx, rows)
			ctx.personal_files[1].admitted = false
			local row = Rows.path(rows(), "work", "notes (4)")
			helpers.assert_eq(Rows.title(row), "notes (4) — " .. KEYS .. "personal_source_unavailable")
		end)
	end)

	helpers.it("refuses a section whose choice the preferences cannot hold", function()
		with_files(function(desk, _, rows)
			desk.choices_available = false
			Rows.click(Rows.get(rows(), "greetings (4)"))
			helpers.assert_eq(desk.keymap.off[NOTES .. "/greetings"], nil)
			helpers.assert_eq(desk.saves, 0)
			desk.choices_available = true
			Rows.click(Rows.get(rows(), "greetings (4)"))
			helpers.assert_eq(desk.keymap.off[NOTES .. "/greetings"], true)
		end)
	end)

	helpers.it("lists a folder that could not be read", function()
		with_files(function(desk, _, rows)
			desk.blocked = { { label = "locked/" } }
			local row = Rows.get(rows(), "locked/")
			helpers.assert_true(Rows.children(row) ~= nil, "it explains itself in a submenu")
		end)
	end)

	helpers.it("switches nothing when the whole file is no longer admitted", function()
		with_files(function(desk, ctx, rows)
			desk.admitted = false
			Rows.click(Rows.get(rows(), KEYS .. "scope_disable_all"))
			helpers.assert_eq(desk.keymap.groups[NOTES], true)
			helpers.assert_eq(desk.saves, 0)
			desk.admitted = true
			Rows.click(Rows.get(rows(), KEYS .. "scope_disable_all"))
			helpers.assert_eq(desk.keymap.groups[NOTES], false)
			helpers.assert_eq(ctx.state.hotstrings[NOTES], false)
		end)
	end)
end)

local function information_owner(enabled)
	local owner = { enabled = enabled, accept = true }
	owner.is_enabled = function() return owner.enabled end
	owner.set_enabled = function(value)
		if not owner.accept then return false end
		owner.enabled = value
		return true
	end
	return owner
end

local function with_module(enabled, body)
	Desk.run(function(desk, ctx)
		local Menu = require("hotstrings.ui.menu.hotstrings")
		desk.keymap.add_group("magic_key", { { name = "pi", is_module_placeholder = true }, { name = "words" } })
		desk.keymap.add_group("other", { { name = "pi", is_module_placeholder = true } })
		ctx.module_sections = { magic_key = { pi = { mod_id = "personal_info" } }, other = { pi = "personal_info" } }
		ctx.personal_info = information_owner(enabled)
		body(desk, ctx, Menu)
	end)
end

local function switch(ctx, Menu, enabled) return Menu.category_scope_fn(ctx, { "magic_key", "other" }, enabled)() end

helpers.describe("a category switch over the personal information module", function()
	helpers.it("switches the module with its category and saves it", function()
		with_module(false, function(desk, ctx, Menu)
			helpers.assert_eq(switch(ctx, Menu, true), true)
			helpers.assert_eq(ctx.personal_info.enabled, true)
			helpers.assert_eq(ctx.state.personal_info, true)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
		end)
	end)

	helpers.it("puts the module back when the choice cannot be saved", function()
		with_module(false, function(desk, ctx, Menu)
			desk.save_answer = false
			ctx.state.hotstrings.magic_key = true
			helpers.assert_eq(switch(ctx, Menu, true), false)
			helpers.assert_eq(ctx.personal_info.enabled, false)
			helpers.assert_eq(ctx.state.personal_info, nil)
			helpers.assert_eq(ctx.state.hotstrings, { magic_key = true })
			helpers.assert_eq(desk.redraws, 0)
		end)
	end)

	helpers.it("changes nothing when the module refuses or cannot be read", function()
		with_module(false, function(desk, ctx, Menu)
			ctx.personal_info.accept = false
			helpers.assert_eq(switch(ctx, Menu, true), false)
			ctx.personal_info.is_enabled = function() return "yes" end
			helpers.assert_eq(switch(ctx, Menu, true), false)
			ctx.personal_info = nil
			helpers.assert_eq(switch(ctx, Menu, true), false)
			helpers.assert_eq(desk.saves, 0)
		end)
	end)

	helpers.it("ticks the checkbox only while the module is on too", function()
		for _, enabled in ipairs({ true, false }) do
			with_module(enabled, function(_, ctx, Menu)
				helpers.assert_eq(Menu.all_sections_on(ctx, { "magic_key" }), enabled)
				ctx.personal_info = nil
				helpers.assert_eq(Menu.all_sections_on(ctx, { "magic_key" }), false, "an unreadable module")
			end)
		end
	end)
end)

helpers.describe("the all-sections answer", function()
	helpers.it("is no for nothing, a group off or a section off", function()
		with_module(true, function(desk, ctx, Menu)
			helpers.assert_eq(Menu.all_sections_on(ctx, {}), false)
			helpers.assert_eq(Menu.all_sections_on(ctx, { "magic_key" }), true)
			desk.keymap.off["magic_key/words"] = true
			helpers.assert_eq(Menu.all_sections_on(ctx, { "magic_key" }), false)
			desk.keymap.off["magic_key/words"] = nil
			desk.keymap.groups.magic_key = false
			helpers.assert_eq(Menu.all_sections_on(ctx, { "magic_key" }), false)
			desk.keymap.groups.magic_key = true
			desk.keymap.is_section_enabled = nil
			helpers.assert_eq(Menu.all_sections_on(ctx, { "magic_key" }), false)
		end)
	end)
end)

helpers.describe("the settings of one personal file", function()
	local function file_row(rows, caption)
		return Rows.get(Rows.children(Rows.path(rows(), "work", "notes")), caption)
	end

	helpers.it("switches the file off and back on, saving each", function()
		with_files(function(desk, ctx, rows)
			helpers.assert_eq(file_row(rows, "menu.common.enabled").checked, true)
			helpers.assert_eq(Rows.click(file_row(rows, "menu.common.enabled")), true)
			helpers.assert_eq(desk.keymap.groups[NOTES], false)
			helpers.assert_eq(ctx.state.hotstrings[NOTES], false)
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			helpers.assert_eq(file_row(rows, "menu.common.enabled").checked, false)
			helpers.assert_eq(Rows.click(file_row(rows, "menu.common.enabled")), true)
			helpers.assert_eq(desk.keymap.groups[NOTES], true)
		end)
	end)

	helpers.it("keeps the previous switch when it cannot be saved or is refused", function()
		for _, refusal in ipairs({ "save", "admission", "choices" }) do
			with_files(function(desk, ctx, rows)
				local row = file_row(rows, "menu.common.enabled")
				if refusal == "save" then desk.save_answer = false
				elseif refusal == "admission" then desk.admitted = false
				else desk.choices_available = false end
				Rows.click(row)
				helpers.assert_eq(desk.keymap.groups[NOTES], true, refusal)
				helpers.assert_eq(ctx.state.hotstrings[NOTES], nil, refusal)
				helpers.assert_eq(desk.redraws, 0, refusal)
			end)
		end
	end)

	helpers.it("switches its preview bubble and opens the settings window", function()
		with_files(function(desk, _, rows)
			Rows.click(file_row(rows, "hs_config.label_tooltip"))
			helpers.assert_eq(desk.published, { "show_tooltip", false })
			local opened = 0
			package.loaded[CONFIG] = { open = function() opened = opened + 1 return true end }
			Rows.click(file_row(rows, "hs_config.label_priority"))
			helpers.assert_eq(opened, 1)
		end)
	end)

	helpers.it("is not offered for a file that cannot be used", function()
		with_files(function(desk, ctx, rows)
			ctx.personal_files[1].admitted = false
			local row = file_row(rows, "menu.common.enabled")
			if Rows.action(row) then Rows.click(row) end
			helpers.assert_eq(desk.keymap.groups[NOTES], true)
		end)
	end)
end)

helpers.describe("the groups the personal submenu covers", function()
	helpers.it("orders files by their caption, whatever their registered name", function()
		with_files(function(desk, ctx, rows)
			local zeta = Files.describe({ "zeta.toml" }).id
			desk.keymap.add_group(zeta, {})
			desk.keymap.add_group("personal_ext_alpha", { { name = "a" } })
			ctx.hotfiles = { zeta, "personal_ext_alpha" }
			local titles = Rows.titles(rows())
			helpers.assert_eq({ titles[#titles - 1], titles[#titles] }, { "alpha", "zeta" })
		end)
	end)

	helpers.it("leaves the custom group alone while the engine has none", function()
		with_files(function(desk, ctx, _, Menu)
			desk.keymap.groups[NOTES] = false
			local menu = Menu.build_custom(ctx, { group_counts = { custom = 3 } })
			helpers.assert_eq(menu.label, "category.personal (3)")
			helpers.assert_eq(menu.checked, nil, "no gate of its own is open")
			Rows.click(Rows.get(Rows.children(menu), KEYS .. "scope_disable_all"))
			helpers.assert_eq(ctx.state.hotstrings.custom, nil)
		end)
	end)

	helpers.it("follows the saved switch of a custom group the engine does not report", function()
		with_files(function(desk, ctx, rows)
			desk.keymap.add_group("custom", { { name = "c" } })
			desk.keymap.groups.custom = nil
			helpers.assert_eq(Rows.get(rows(), "c").disabled, nil)
			ctx.state.hotstrings.custom = false
			helpers.assert_eq(Rows.get(rows(), "c").disabled, true)
		end)
	end)

	helpers.it("includes the personal group only when its own file is loaded", function()
		with_files(function(desk, _, rows)
			desk.keymap.add_group("personal", { { name = "hidden" } })
			helpers.assert_eq(Rows.find(rows(), "hidden"), nil)
		end)
	end)

	helpers.it("draws no personal menu when a section row cannot be drawn", function()
		with_files(function(_, ctx, _, Menu)
			local Manifest = require("menu.engine.manifest_menu")
			local check_row = Manifest.check_row
			Manifest.check_row = function(array, ...)
				if array == "hotstring_personal_section_choice" then return nil end
				return check_row(array, ...)
			end
			local menu = Menu.build_custom(ctx, { group_counts = {} })
			Manifest.check_row = check_row
			helpers.assert_eq(menu, nil)
		end)
	end)

	helpers.it("does not switch a file whose source was replaced on disk", function()
		with_files(function(desk, ctx, rows)
			package.loaded[PERSONAL].adoption_current = function() return false end
			Rows.click(Rows.get(Rows.children(Rows.path(rows(), "work", "notes")), "menu.common.enabled"))
			helpers.assert_eq(desk.keymap.groups[NOTES], true)
			helpers.assert_eq(ctx.state.hotstrings[NOTES], nil)
			helpers.assert_eq(desk.saves, 0)
		end)
	end)
end)
