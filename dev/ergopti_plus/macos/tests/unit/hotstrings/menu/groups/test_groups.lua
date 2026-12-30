--- tests/unit/hotstrings/menu/groups/test_groups.lua

--- ==============================================================================
--- MODULE: Hotstring Category Rows
--- DESCRIPTION:
--- The category rows of the hotstring menu and their section submenus: captions,
--- counts, ticks, what each click switches and what a refused switch leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local SECTION_ON_CLICK = "rolls_sfb"

-- One category with a described, an undescribed and a countless section, its
-- boundaries, and one leaf category without any section.
local function with_menu(body)
	Desk.run(function(desk, ctx)
		local Menu = require("hotstrings.ui.menu.hotstrings")
		desk.keymap.add_group("magic_key", {
			{ name = "-" },
			{ name = "first", description = { fr = "Premier", en = "First" }, count = 1200 },
			{ name = "-" },
			{ name = "-" },
			{ name = "rolls_sfb", count = 3 },
			{ name = "plain", description = "Plain words" },
			"not a section",
			{ name = "-" },
			{ name = "-" },
		})
		desk.keymap.add_group("rolls", {})
		desk.keymap.descriptions.magic_key = "Magic category"
		ctx.hotfiles = { "magic_key", "rolls" }
		local function groups(only, counts)
			return Menu.build_groups(ctx, only, counts or { group_counts = { magic_key = 1203, rolls = 0 } })
		end
		body(desk, ctx, groups, Menu)
	end)
end

local function section_row(rows, caption) return Rows.path(rows, "Magic category", caption) end

helpers.describe("the category rows", function()
	helpers.it("name each category, with the entries that are on", function()
		with_menu(function(_, _, groups)
			local rows = groups()
			local count = require("menu.engine.labels").fmt_count
			helpers.assert_eq(Rows.titles(rows), { "Magic category (" .. count(1203) .. ")", "rolls (0)" })
			helpers.assert_eq(rows[1].checked, true)
			helpers.assert_eq(rows[2].checked, true, "a category without sections is ticked by its switch")
			helpers.assert_eq(groups(nil, {})[1].label, "Magic category (0)")
			helpers.assert_eq(groups(nil, {})[1].checked, nil, "nothing on means no tick")
		end)
	end)

	helpers.it("draw only the requested ones, and never the personal files", function()
		with_menu(function(desk, ctx, groups)
			ctx.hotfiles = { "custom", "personal", "personal_ext_work", "magic_key", "rolls" }
			for _, name in ipairs(ctx.hotfiles) do desk.keymap.groups[name] = true end
			helpers.assert_eq(#groups(), 2)
			local only = groups({ rolls = true })
			helpers.assert_eq(Rows.titles(only), { "rolls (0)" })
			ctx.hotfiles = {}
			helpers.assert_eq(groups(), {})
			ctx.hotfiles = nil
			helpers.assert_eq(groups(), {})
		end)
	end)

	helpers.it("fall back on the saved switch when the engine does not know it", function()
		with_menu(function(desk, ctx, groups)
			desk.keymap.groups.rolls = nil
			helpers.assert_eq(groups()[2].checked, true)
			ctx.state.hotstrings.rolls = false
			helpers.assert_eq(groups()[2].checked, nil)
		end)
	end)

	helpers.it("switch a category without sections on a click and announce it", function()
		with_menu(function(desk, ctx, groups)
			Rows.click(groups()[2])
			helpers.assert_eq(desk.keymap.groups.rolls, false)
			helpers.assert_eq(ctx.state.hotstrings.rolls, false)
			helpers.assert_eq(desk.features, { { "rolls", false } })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			helpers.assert_eq(groups()[2].checked, nil)
			Rows.click(groups()[2])
			helpers.assert_eq(desk.keymap.groups.rolls, true)
			helpers.assert_eq(ctx.state.hotstrings.rolls, true)
			helpers.assert_eq(Rows.action(groups()[1]), nil, "a category with sections is switched inside")
		end)
	end)

	helpers.it("announce nothing when the switch is refused or cannot be saved", function()
		with_menu(function(desk, ctx, groups)
			desk.keymap.refuse.disable_group = true
			Rows.click(groups()[2])
			helpers.assert_eq(ctx.state.hotstrings.rolls, nil)
			helpers.assert_eq({ desk.saves, #desk.features }, { 0, 0 })
			desk.keymap.refuse.disable_group = nil
			desk.save_answer = false
			Rows.click(groups()[2])
			helpers.assert_eq({ #desk.features, desk.redraws }, { 0, 0 })
		end)
	end)
end)

helpers.describe("the section rows", function()
	helpers.it("keep the catalogue's order with single separators and no trailing one", function()
		with_menu(function(_, _, groups)
			local submenu = Rows.children(groups()[1])
			local titles = Rows.titles(submenu)
			local at = {}
			for index, title in ipairs(titles) do at[title] = index end
			local count = require("menu.engine.labels").fmt_count
			local first = at["Premier (" .. count(1200) .. ")"]
			helpers.assert_true(first ~= nil, table.concat(titles, "|"))
			helpers.assert_eq({ titles[first + 1], titles[first + 2], titles[first + 3] },
				{ "-", "rolls sfb (3)", "Plain words" })
			helpers.assert_eq(titles[first + 4], nil, "nothing follows the last section")
		end)
	end)

	helpers.it("tick the sections that are on", function()
		with_menu(function(desk, _, groups)
			helpers.assert_eq(section_row(groups(), "rolls sfb").checked, true)
			desk.keymap.off["magic_key/" .. SECTION_ON_CLICK] = true
			helpers.assert_eq(section_row(groups(), "rolls sfb").checked, nil)
		end)
	end)

	helpers.it("switch one section off and on again, saving and announcing it", function()
		with_menu(function(desk, _, groups)
			Rows.click(section_row(groups(), "rolls sfb"))
			helpers.assert_eq(desk.keymap.off["magic_key/rolls_sfb"], true)
			helpers.assert_eq(desk.features, { { "rolls sfb", false } })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			Rows.click(section_row(groups(), "rolls sfb"))
			helpers.assert_eq(desk.keymap.off["magic_key/rolls_sfb"], nil)
		end)
	end)

	helpers.it("announce nothing when a section is refused or cannot be saved", function()
		with_menu(function(desk, _, groups)
			desk.keymap.refuse.disable_section = true
			Rows.click(section_row(groups(), "rolls sfb"))
			helpers.assert_eq({ desk.saves, #desk.features }, { 0, 0 })
			desk.keymap.refuse.disable_section = nil
			desk.save_answer = false
			Rows.click(section_row(groups(), "rolls sfb"))
			helpers.assert_eq({ #desk.features, desk.redraws }, { 0, 0 })
		end)
	end)

	helpers.it("gray every section of a switched-off category", function()
		with_menu(function(desk, _, groups)
			desk.keymap.groups.magic_key = false
			local row = section_row(groups(), "rolls sfb")
			helpers.assert_eq({ row.disabled, Rows.action(row) }, { true, nil })
			helpers.assert_eq(groups()[1].checked, nil)
		end)
	end)
end)

helpers.describe("the category's own commands", function()
	helpers.it("offer to open the category's file, when it has one", function()
		with_menu(function(desk, ctx, groups)
			helpers.assert_eq(Rows.find(groups(), "menu.hotstrings.open_file"), nil)
			ctx.hotfile_paths = { magic_key = "" }
			helpers.assert_eq(Rows.find(groups(), "menu.hotstrings.open_file"), nil)
			ctx.hotfile_paths = { magic_key = "/virtual/magic.toml" }
			local row = Rows.get(groups(), "menu.hotstrings.open_file")
			Rows.click(row)
			helpers.assert_eq(#desk.opened, 0, "opened after the click has returned")
			Desk.drain(desk)
			helpers.assert_eq(desk.opened, { "/virtual/magic.toml" })
		end)
	end)

	helpers.it("open a category's file whatever word its path is", function()
		with_menu(function(desk, ctx, groups)
			-- Only a missing or empty path is refused, never a particular name.
			ctx.hotfile_paths = { magic_key = "mutated" }
			Rows.click(Rows.get(groups(), "menu.hotstrings.open_file"))
			Desk.drain(desk)
			helpers.assert_eq(desk.opened, { "mutated" })
		end)
	end)

	helpers.it("switch every section of the category from its two commands", function()
		with_menu(function(desk, _, groups)
			Rows.click(Rows.path(groups(), "Magic category", "menu.hotstrings.scope_disable_all"))
			helpers.assert_eq(desk.keymap.groups.magic_key, false)
			helpers.assert_eq(desk.keymap.off["magic_key/first"], true)
			Rows.click(Rows.path(groups(), "Magic category", "menu.hotstrings.scope_enable_all"))
			helpers.assert_eq(desk.keymap.groups.magic_key, true)
			helpers.assert_eq(desk.keymap.off["magic_key/first"], nil)
		end)
	end)
end)

helpers.describe("turning something on needs the typing engine", function()
	helpers.it("starts it first, and switches nothing when it cannot start", function()
		with_menu(function(desk, ctx, groups)
			desk.keymap.groups.rolls = false
			desk.keymap.off["magic_key/rolls_sfb"] = true
			desk.keymap.refuse.start = true
			Rows.click(groups()[2])
			Rows.click(section_row(groups(), "rolls sfb"))
			helpers.assert_eq(desk.keymap.groups.rolls, false)
			helpers.assert_eq(desk.keymap.off["magic_key/rolls_sfb"], true)
			helpers.assert_eq(desk.saves, 0)
			helpers.assert_eq(#desk.notices, 2, "the user is told why")
			desk.keymap.refuse.start = nil
			Rows.click(groups()[2])
			helpers.assert_eq(ctx.state.keymap, true)
			helpers.assert_eq(desk.keymap.groups.rolls, true)
		end)
	end)

	helpers.it("switches off without starting it", function()
		with_menu(function(desk, _, groups)
			Rows.click(groups()[2])
			Rows.click(section_row(groups(), "rolls sfb"))
			helpers.assert_eq(desk.keymap.count("start"), 0)
		end)
	end)
end)
