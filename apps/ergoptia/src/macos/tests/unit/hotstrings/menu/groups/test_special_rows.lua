--- tests/unit/hotstrings/menu/groups/test_special_rows.lua

--- ==============================================================================
--- MODULE: Personal Information And Dynamic Category Rows
--- DESCRIPTION:
--- The rows a category draws besides its sections: the personal information
--- switch and editor, the programmable hotstrings of the dynamic category, and
--- the name of an extension's own category.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local EDIT = "menu.shortcuts.edit_personal_info"

local function information_owner()
	local owner = { calls = {} }
	for _, name in ipairs({ "enable", "disable", "open_editor" }) do
		owner[name] = function() owner.calls[#owner.calls + 1] = name end
	end
	return owner
end

local function with_information(description, body)
	Desk.run(function(desk, ctx)
		local Menu = require("hotstrings.ui.menu.hotstrings")
		desk.keymap.add_group("magic_key", { { name = "pi", is_module_placeholder = true },
			{ name = "other", is_module_placeholder = true } })
		ctx.hotfiles = { "magic_key" }
		ctx.module_sections = { magic_key = { pi = { mod_id = "personal_info", description = description },
			other = "something_else" } }
		ctx.personal_info = information_owner()
		ctx.applyTriggerChar = function(text) return (text:gsub("@", "★")) end
		local function rows() return Rows.children(Menu.build_groups(ctx, nil, { group_counts = {} })[1]) end
		body(desk, ctx, rows)
	end)
end

helpers.describe("the personal information rows", function()
	helpers.it("name the switch in the user's language and magic key", function()
		with_information({ fr = "Infos @", en = "Details @" }, function(_, ctx, rows)
			local row = Rows.get(rows(), "Infos ★")
			helpers.assert_eq(row.checked, nil)
			ctx.state.personal_info = true
			helpers.assert_eq(Rows.get(rows(), "Infos ★").checked, true)
		end)
	end)

	helpers.it("switch the expansion on and off, saving and announcing it", function()
		with_information("Details", function(desk, ctx, rows)
			Rows.click(Rows.get(rows(), "Details"))
			helpers.assert_eq(ctx.state.personal_info, true)
			helpers.assert_eq(ctx.personal_info.calls, { "enable" })
			helpers.assert_eq(desk.features, { { "Details", true } })
			Rows.click(Rows.get(rows(), "Details"))
			helpers.assert_eq(ctx.state.personal_info, false)
			helpers.assert_eq(ctx.personal_info.calls, { "enable", "disable" })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 2, 2 })
		end)
	end)

	helpers.it("announce nothing when the choice cannot be saved", function()
		with_information("Details", function(desk, ctx, rows)
			desk.save_answer = false
			ctx.personal_info.enable = nil
			helpers.assert_eq(Rows.click(Rows.get(rows(), "Details")), false)
			helpers.assert_eq({ #desk.features, desk.redraws }, { 0, 0 })
		end)
	end)

	helpers.it("open the editor once the menu has closed", function()
		with_information("Details", function(desk, ctx, rows)
			Rows.click(Rows.get(rows(), EDIT))
			helpers.assert_eq(ctx.personal_info.calls, {})
			Desk.drain(desk)
			helpers.assert_eq(ctx.personal_info.calls, { "open_editor" })
		end)
	end)

	helpers.it("open nothing from a row whose menu declaration changed since it was drawn", function()
		with_information("Details", function(desk, ctx, rows)
			local row = Rows.get(rows(), EDIT)
			local renderer = package.loaded["menu.engine.manifest_menu"]
			package.loaded["menu.engine.manifest_menu"] = {}
			local clicked = table.pack(pcall(Rows.click, row))
			package.loaded["menu.engine.manifest_menu"] = renderer
			helpers.assert_eq(clicked, { true, false, n = 2 })
			helpers.assert_eq(#desk.deferred, 0, "no opening is scheduled")
			Desk.drain(desk)
			helpers.assert_eq(ctx.personal_info.calls, {})
		end)
	end)

	helpers.it("are left out without an owner for them", function()
		with_information("Details", function(_, ctx, rows)
			ctx.personal_info = nil
			helpers.assert_eq(Rows.find(rows(), "Details"), nil)
			helpers.assert_eq(Rows.find(rows(), EDIT), nil)
		end)
	end)
end)

helpers.describe("the dynamic hotstrings category", function()
	local function with_dynamic(enabled, body)
		helpers.with_fresh_modules({ "hotstrings.engine.dynamic" }, function()
			Desk.run(function(desk, ctx)
				package.loaded["hotstrings.engine.dynamic"] = {
					DEFAULT_STATE = {},
					user_code_is_enabled = function() return enabled end,
					user_code_count = function() return 7 end,
					user_code_problem = function() return nil end,
				}
				local Menu = require("hotstrings.ui.menu.hotstrings")
				desk.keymap.add_group("dynamichotstrings", { { name = "date", count = 2 } })
				ctx.hotfiles = { "dynamichotstrings" }
				body(desk, ctx, function()
					return Menu.build_groups(ctx, nil, { group_counts = { dynamichotstrings = 2 } })[1]
				end)
			end)
		end)
	end

	helpers.it("counts the user's own hotstrings while they are on", function()
		with_dynamic(true, function(desk, _, group)
			helpers.assert_eq(group().label, "dynamichotstrings (9)")
			desk.keymap.groups.dynamichotstrings = false
			helpers.assert_eq(group().label, "dynamichotstrings (2)")
		end)
		with_dynamic(false, function(_, _, group)
			helpers.assert_eq(group().label, "dynamichotstrings (2)")
		end)
	end)

	helpers.it("offers the programmable hotstrings below its sections", function()
		with_dynamic(false, function(_, _, group)
			local titles = Rows.titles(Rows.children(group()))
			helpers.assert_eq(titles[#titles], "menu.hotstrings.user_code.title")
			helpers.assert_eq(titles[#titles - 1], "date (2)")
		end)
	end)
end)

helpers.describe("an extension's own category", function()
	helpers.it("is named by its file, not by its registry key", function()
		Desk.run(function(desk, ctx)
			local Menu = require("hotstrings.ui.menu.hotstrings")
			local key = require("hotstrings.engine.extensions").category_key("pack", "my_words")
			desk.keymap.add_group(key, {})
			ctx.hotfiles = { key }
			helpers.assert_eq(Menu.build_groups(ctx, nil, {})[1].label, "my words (0)")
		end)
	end)
end)
