--- tests/unit/hotstrings/ui/menu/groups/test_extensions.lua

--- ==============================================================================
--- MODULE: Extension And Language Selection Rows
--- DESCRIPTION:
--- The sections an installed extension binds inside a bundled category, its
--- all-sections checkbox and the language one: what they list, tick and switch,
--- and what stays unchanged when the engine or the save refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local PACK = { id = "layout", name = "Layout", toml_files = {}, bound_files = {
	{ binding = { category = "magic_key", sections = { "repeats", "extra" } } },
	{ binding = { category = "rolls" } },
} }

local function with_extension(body)
	Desk.run(function(desk, ctx)
		local Menu = require("hotstrings.ui.menu.hotstrings")
		desk.keymap.add_group("magic_key", { { name = "repeats", description = "Repeats", count = 4 },
			{ name = "extra" }, { name = "words", count = 9 } })
		desk.keymap.add_group("autocorrection", { { name = "accents" }, { name = "-" },
			{ name = "info", is_module_placeholder = true } })
		ctx.hotfiles = { "magic_key", "autocorrection" }
		ctx.extension_packs = { PACK, { id = "other" } }
		body(desk, ctx, Menu)
	end)
end

local function off(desk, path) return desk.keymap.off[path] == true end

helpers.describe("the sections an extension binds", function()
	helpers.it("are listed by extension and left out of their category", function()
		with_extension(function(_, ctx, Menu)
			local by_extension, by_group = Menu.bound_sections(ctx)
			helpers.assert_eq(by_extension, { layout = { { group = "magic_key", section = "repeats" },
				{ group = "magic_key", section = "extra" } } })
			helpers.assert_eq(by_group, { magic_key = { repeats = true, extra = true } })
			local category = Rows.children(Menu.build_groups(ctx, nil, { group_counts = {} })[1])
			helpers.assert_eq(Rows.find(category, "Repeats"), nil)
			helpers.assert_true(Rows.find(category, "words") ~= nil)
			ctx.extension_packs = nil
			helpers.assert_eq({ Menu.bound_sections(ctx) }, { {}, {} })
		end)
	end)

	helpers.it("are drawn with their tick, count and the total that is on", function()
		with_extension(function(desk, ctx, Menu)
			local bound = Menu.bound_sections(ctx).layout
			local rows, total = Menu.build_bound_section_rows(ctx, bound)
			helpers.assert_eq(Rows.titles(rows), { "Repeats (4)", "extra" })
			helpers.assert_eq({ rows[1].checked, rows[2].checked, total }, { true, true, 4 })
			desk.keymap.off["magic_key/repeats"] = true
			rows, total = Menu.build_bound_section_rows(ctx, bound)
			helpers.assert_eq({ rows[1].checked, total }, { nil, 0 })
		end)
	end)

	helpers.it("are grayed while their category is off", function()
		with_extension(function(desk, ctx, Menu)
			desk.keymap.groups.magic_key = false
			local rows, total = Menu.build_bound_section_rows(ctx, Menu.bound_sections(ctx).layout)
			helpers.assert_eq({ rows[1].disabled, rows[1].action, total }, { true, nil, 0 })
		end)
	end)

	helpers.it("switch one bound section, saving and redrawing", function()
		with_extension(function(desk, ctx, Menu)
			local rows = Menu.build_bound_section_rows(ctx, Menu.bound_sections(ctx).layout)
			helpers.assert_eq(Rows.click(rows[1]), true)
			helpers.assert_eq({ off(desk, "magic_key/repeats"), off(desk, "magic_key/extra") }, { true, false })
			helpers.assert_eq(desk.keymap.groups.magic_key, true, "the category stays on")
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			helpers.assert_eq(Rows.click(rows[1]), true)
			helpers.assert_eq(off(desk, "magic_key/repeats"), false)
			desk.keymap.groups.magic_key = false
			helpers.assert_eq(Rows.click(rows[1]), false, "a category switched off since is left alone")
		end)
	end)

	helpers.it("list nothing before the engine exists", function()
		with_extension(function(_, ctx, Menu)
			local bound = Menu.bound_sections(ctx).layout
			ctx.keymap = nil
			local rows, total = Menu.build_bound_section_rows(ctx, bound)
			helpers.assert_eq({ #rows, total }, { 0, 0 })
		end)
	end)
end)

helpers.describe("the extension's all-sections checkbox", function()
	local function checkbox(ctx, Menu, groups, bound)
		return Menu.build_extension_bulk_actions(ctx, groups, bound or Menu.bound_sections(ctx).layout)[1]
	end

	helpers.it("switches its categories and bound sections off and back on", function()
		with_extension(function(desk, ctx, Menu)
			local row = checkbox(ctx, Menu, { "autocorrection" })
			helpers.assert_eq(row.checked, true)
			helpers.assert_eq(Rows.click(row), true)
			helpers.assert_eq(desk.keymap.groups.autocorrection, false)
			helpers.assert_eq(ctx.state.hotstrings.autocorrection, false)
			helpers.assert_eq({ off(desk, "magic_key/repeats"), off(desk, "magic_key/words") }, { true, false })
			helpers.assert_eq(desk.redraws, 1)
			row = checkbox(ctx, Menu, { "autocorrection" })
			helpers.assert_eq(row.checked == true, false)
			helpers.assert_eq(Rows.click(row), true)
			helpers.assert_eq(desk.keymap.groups.autocorrection, true)
			helpers.assert_eq(off(desk, "magic_key/repeats"), false)
		end)
	end)

	helpers.it("is ticked only when everything it covers is on", function()
		with_extension(function(desk, ctx, Menu)
			local function ticked(groups, bound) return checkbox(ctx, Menu, groups, bound).checked == true end
			helpers.assert_eq(ticked({}, {}), false, "nothing to cover")
			helpers.assert_eq(ticked({ "autocorrection" }, {}), true)
			helpers.assert_eq(ticked({}), true)
			desk.keymap.off["autocorrection/accents"] = true
			helpers.assert_eq(ticked({ "autocorrection" }, {}), false)
			desk.keymap.off["autocorrection/accents"] = nil
			desk.keymap.groups.autocorrection = false
			helpers.assert_eq(ticked({ "autocorrection" }, {}), false)
			desk.keymap.off["magic_key/extra"] = true
			helpers.assert_eq(ticked({}), false)
			desk.keymap.off["magic_key/extra"] = nil
			desk.keymap.groups.magic_key = false
			helpers.assert_eq(ticked({}), false)
		end)
	end)

	helpers.it("restores the saved choice when the engine or the save refuses", function()
		for _, refusal in ipairs({ "engine", "save" }) do
			with_extension(function(desk, ctx, Menu)
				if refusal == "engine" then desk.keymap.refuse.set_groups_sections_enabled = true
				else desk.save_answer = false end
				helpers.assert_eq(Rows.click(checkbox(ctx, Menu, { "autocorrection" })), false)
				helpers.assert_eq(ctx.state.hotstrings.autocorrection, nil, refusal)
				helpers.assert_eq(desk.keymap.groups.autocorrection, true, refusal)
				helpers.assert_eq(desk.redraws, 0, refusal)
			end)
		end
	end)

	helpers.it("changes nothing for an engine without batches, an unknown section or a failed start", function()
		with_extension(function(desk, ctx, Menu)
			helpers.assert_eq(Menu.commit_extension_selection(ctx, {}, { { group = "ghost", section = "x" } }, false),
				false)
			desk.keymap.refuse.start = true
			helpers.assert_eq(Menu.commit_extension_selection(ctx, { "autocorrection" }, {}, true), false)
			helpers.assert_eq(desk.keymap.count("set_groups_sections_enabled"), 0)
			helpers.assert_eq(Menu.commit_extension_selection(ctx, { "autocorrection" }, {}, false), true,
				"switching off needs no start")
			desk.keymap.set_groups_sections_enabled = nil
			helpers.assert_eq(Menu.commit_extension_selection(ctx, { "autocorrection" }, {}, false), false)
			ctx.keymap = nil
			helpers.assert_eq(Menu.commit_extension_selection(ctx, { "autocorrection" }, {}, false), false)
		end)
	end)
end)

helpers.describe("a language's all-sections checkbox", function()
	local function row(ctx, Menu)
		return Menu.build_language_bulk_actions(ctx, { "magic_key", "autocorrection" })[1]
	end

	helpers.it("switches every section of its categories except an extension's", function()
		with_extension(function(desk, ctx, Menu)
			helpers.assert_eq(row(ctx, Menu).checked, true)
			Rows.click(row(ctx, Menu))
			helpers.assert_eq({ desk.keymap.groups.magic_key, desk.keymap.groups.autocorrection }, { false, false })
			helpers.assert_eq({ off(desk, "magic_key/words"), off(desk, "autocorrection/accents") }, { true, true })
			helpers.assert_eq(off(desk, "magic_key/repeats"), false, "the extension keeps its own")
			helpers.assert_eq(ctx.state.hotstrings, { magic_key = false, autocorrection = false })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			Rows.click(row(ctx, Menu))
			helpers.assert_eq(desk.keymap.groups.magic_key, true)
			helpers.assert_eq(off(desk, "magic_key/words"), false)
		end)
	end)

	helpers.it("redraws nothing when refused, and does not switch on without the engine", function()
		with_extension(function(desk, ctx, Menu)
			desk.save_answer = false
			Rows.click(row(ctx, Menu))
			helpers.assert_eq(desk.redraws, 0)
			desk.save_answer = true
			desk.keymap.groups.magic_key = false
			desk.keymap.refuse.start = true
			local calls = desk.keymap.count("set_groups_sections_enabled")
			Rows.click(row(ctx, Menu))
			helpers.assert_eq(desk.keymap.count("set_groups_sections_enabled"), calls)
		end)
	end)
end)
