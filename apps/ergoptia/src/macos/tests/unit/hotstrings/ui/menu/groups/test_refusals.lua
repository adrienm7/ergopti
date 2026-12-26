--- tests/unit/hotstrings/ui/menu/groups/test_refusals.lua

--- ==============================================================================
--- MODULE: Refused Switches In The Hotstring Menus
--- DESCRIPTION:
--- What a click on a category, section or selection leaves behind when the
--- engine lacks the operation or the choice cannot be saved: nothing half
--- applied, and the user is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."

local function with_menus(body)
	Desk.run(function(desk, ctx)
		desk.formats[KEYS .. "default_category_prefix"] = "Default: "
		local Menu = require("hotstrings.ui.menu.hotstrings")
		desk.keymap.add_group("magic_key", { { name = "words" } })
		desk.keymap.add_group("leaf", {})
		desk.keymap.add_group("personal", { { name = "mine", count = 1 } })
		ctx.hotfiles = { "magic_key", "leaf", "personal" }
		local function category() return Rows.children(Menu.build_groups(ctx, nil, {})[1]) end
		local function leaf() return Menu.build_groups(ctx, nil, {})[2] end
		local function personal() return Rows.children(Menu.build_custom(ctx, { group_counts = {} })) end
		body(desk, ctx, { category = category, leaf = leaf, personal = personal }, Menu)
	end)
end

local CLICKS = {
	{ name = "a category without sections", missing = "disable_group",
		click = function(menus) Rows.click(menus.leaf()) end },
	{ name = "a section", missing = "disable_section",
		click = function(menus) Rows.click(Rows.get(menus.category(), "words")) end },
	{ name = "a personal section", missing = "disable_section",
		click = function(menus) Rows.click(Rows.get(menus.personal(), "mine (1)")) end },
	{ name = "a whole category", missing = "set_category_scope_enabled",
		click = function(menus) Rows.click(Rows.get(menus.category(), KEYS .. "scope_disable_all")) end },
	{ name = "a language", missing = "set_groups_sections_enabled",
		click = function(_, ctx, Menu) Rows.click(Menu.build_language_bulk_actions(ctx, { "magic_key" })[1]) end },
}

helpers.describe("a click the engine or the files refuse", function()
	helpers.it("saves and redraws nothing for an engine lacking the operation", function()
		for _, case in ipairs(CLICKS) do
			with_menus(function(desk, ctx, menus, Menu)
				desk.keymap[case.missing] = nil
				case.click(menus, ctx, Menu)
				helpers.assert_eq({ desk.saves, desk.redraws }, { 0, 0 }, case.name)
				helpers.assert_eq(#desk.notices, 1, case.name)
			end)
		end
	end)

	helpers.it("tells the user when the choice cannot be saved", function()
		for _, case in ipairs(CLICKS) do
			with_menus(function(desk, ctx, menus, Menu)
				desk.save_answer = false
				case.click(menus, ctx, Menu)
				helpers.assert_eq(#desk.notices, 1, case.name)
				helpers.assert_eq(desk.redraws, 0, case.name)
			end)
		end
	end)
end)

helpers.describe("the saved choices around a selection", function()
	local PACK = { id = "p", bound_files = { { binding = { category = "magic_key", sections = { "a", "b" } } } } }

	helpers.it("leaves a bound category's own switch untouched", function()
		with_menus(function(desk, ctx, _, Menu)
			desk.keymap.add_group("magic_key", { { name = "a" }, { name = "b" }, { name = "words" } })
			ctx.extension_packs = { PACK }
			ctx.state.hotstrings.magic_key = true
			local bound = Menu.bound_sections(ctx).p
			helpers.assert_eq(Menu.commit_extension_selection(ctx, {}, bound, false), true)
			helpers.assert_eq(ctx.state.hotstrings.magic_key, true)
			local names = {}
			for _, call in ipairs(desk.keymap.log) do
				if call[1] == "set_groups_sections_enabled" then
					for _, change in ipairs(call[2]) do names[#names + 1] = change.name end
				end
			end
			helpers.assert_eq(names, { "magic_key" }, "each category is changed once")
		end)
	end)

	helpers.it("ticks an extension whose only part is one bound section", function()
		with_menus(function(_, ctx, _, Menu)
			local row = Menu.build_extension_bulk_actions(ctx, {}, { { group = "magic_key", section = "words" } })[1]
			helpers.assert_eq(row.checked, true)
		end)
	end)

	helpers.it("finds each category through its file", function()
		with_menus(function(desk, ctx, _, Menu)
			ctx.hotfiles = { "/virtual/magic.toml" }
			ctx.get_group_name = function() return "magic_key" end
			helpers.assert_eq(Menu.commit_extension_selection(ctx, { "magic_key" }, {}, false), true)
			helpers.assert_eq(desk.keymap.off["magic_key/words"], true)
		end)
	end)
end)

helpers.describe("a category engine that cannot report its switch", function()
	helpers.it("draws the saved one", function()
		with_menus(function(desk, ctx, menus)
			desk.keymap.is_group_enabled = nil
			helpers.assert_eq(menus.leaf().checked, true)
			ctx.state.hotstrings.leaf = false
			helpers.assert_eq(menus.leaf().checked, nil)
		end)
	end)

	helpers.it("names a category with an empty description by its own name", function()
		with_menus(function(desk, _, menus)
			desk.keymap.descriptions.leaf = ""
			helpers.assert_eq(menus.leaf().label, "leaf (0)")
		end)
	end)
end)

helpers.describe("the module owner of a category", function()
	local function with_owner(owner, body)
		with_menus(function(desk, ctx, menus, Menu)
			desk.keymap.add_group("magic_key", { { name = "pi", is_module_placeholder = true },
				{ name = "unbound", is_module_placeholder = true }, { name = "words" } })
			ctx.module_sections = { magic_key = { pi = "personal_info" } }
			ctx.personal_info = owner
			body(desk, ctx, menus, Menu)
		end)
	end

	helpers.it("refuses the switch when it cannot be told to change", function()
		with_owner({ is_enabled = function() return true end }, function(desk, ctx, _, Menu)
			helpers.assert_eq(Menu.category_scope_fn(ctx, { "magic_key" }, true)(), false)
			helpers.assert_eq(desk.saves, 0)
		end)
	end)

	helpers.it("ignores a placeholder no module claims", function()
		local state = false
		with_owner({ is_enabled = function() return state end, set_enabled = function(value) state = value return true end },
			function(desk, ctx, _, Menu)
				helpers.assert_eq(Menu.category_scope_fn(ctx, { "magic_key" }, true)(), true)
				helpers.assert_eq({ state, desk.saves }, { true, 1 })
			end)
	end)
end)

helpers.describe("the personal information editor row", function()
	local SOURCE = "menu.engine.frames.personal_info_source"

	local function rows_drawn(current, editor)
		local titles
		helpers.with_fresh_modules({ SOURCE }, function()
			Desk.run(function(desk, ctx)
				package.loaded[SOURCE] = { read = function()
					return current, function() return editor end
				end }
				local Menu = require("hotstrings.ui.menu.hotstrings")
				desk.keymap.add_group("magic_key", { { name = "pi", is_module_placeholder = true } })
				ctx.hotfiles = { "magic_key" }
				ctx.module_sections = { magic_key = { pi = { mod_id = "personal_info", description = "Switch" } } }
				ctx.personal_info = { open_editor = function() end }
				titles = Rows.titles(Rows.children(Menu.build_groups(ctx, nil, {})[1]))
			end)
		end)
		return titles
	end

	local function has(titles, text)
		for _, title in ipairs(titles) do
			if title == text then return true end
		end
		return false
	end

	local function row() return { label = "Editor", action = function() end } end
	local function yes() return true end

	helpers.it("is drawn only from a plain declared row", function()
		helpers.assert_true(has(rows_drawn(yes, { row() }), "Editor"))
		local bad = {
			{ "no source", nil, { row() } },
			{ "a stale source", function() return false end, { row() } },
			{ "no rows", yes, nil },
			{ "a guarded list", yes, setmetatable({ row() }, {}) },
			{ "a second entry", yes, { row(), row() } },
			{ "a text entry", yes, { "Editor" } },
			{ "a guarded row", yes, { setmetatable(row(), {}) } },
			{ "a numeric caption", yes, { { label = 5, action = function() end } } },
			{ "an empty caption", yes, { { label = "", action = function() end } } },
			{ "no action", yes, { { label = "Editor" } } },
			{ "a disabled row", yes, { { label = "Editor", action = function() end, disabled = true } } },
			{ "an extra field", yes, { { label = "Editor", action = function() end, checked = true } } },
		}
		for _, case in ipairs(bad) do
			local titles = rows_drawn(case[2], case[3])
			helpers.assert_true(has(titles, "Switch"), case[1] .. " keeps the switch")
			helpers.assert_eq(has(titles, "Editor"), false, case[1])
		end
	end)
end)

helpers.describe("a declared frame that cannot be drawn", function()
	local function with_frame(frame, answer, body)
		with_menus(function(desk, ctx, menus, Menu)
			desk.keymap.add_group("personal", { { name = "mine", count = 1 } })
			desk.keymap.add_group("magic_key", { { name = "words" }, { name = "-" }, { name = "more" } })
			desk.keymap.add_group("personal_ext_work__file", { { name = "s" } })
			ctx.hotfiles = { "magic_key", "personal", "personal_ext_work__file" }
			ctx.hotfile_paths = { personal_ext_work__file = "/virtual/file.toml" }
			local Manifest = require("menu.engine.manifest_menu")
			local template_rows = Manifest.template_rows
			Manifest.template_rows = function(name, ...)
				if name == frame then return answer end
				return template_rows(name, ...)
			end
			local ok, err = xpcall(body, debug.traceback, ctx, menus, Menu)
			Manifest.template_rows = template_rows
			if not ok then error(err, 0) end
		end)
	end

	helpers.it("withholds the personal menu", function()
		local frames = { "hotstring_personal_default_frame", "hotstring_personal_default_parent",
			"hotstring_personal_controls_frame", "hotstring_personal_content_frame", "hotstring_personal_file_frame",
			"hotstring_personal_directory_frame", "hotstrings_parameter_boundary" }
		for _, frame in ipairs(frames) do
			with_frame(frame, nil, function(ctx, _, Menu)
				ctx.keymap.add_group("personal", { { name = "mine" }, { name = "-" }, { name = "more" } })
				helpers.assert_eq(Menu.build_custom(ctx, {}), nil, frame)
			end)
		end
	end)

	helpers.it("draws no category at all over a malformed section boundary", function()
		local bad = { false, {}, { { separator = true }, { separator = true } }, { "-" }, { { separator = false } },
			{ setmetatable({ separator = true }, {}) }, setmetatable({ { separator = true } }, {}),
			{ { separator = true }, extra = true }, { { separator = true, label = "x" } } }
		for index, answer in ipairs(bad) do
			with_frame("hotstrings_parameter_boundary", answer or nil, function(ctx, _, Menu)
				helpers.assert_eq(Menu.build_groups(ctx, nil, {}), {}, "boundary " .. index)
			end)
		end
	end)
end)
