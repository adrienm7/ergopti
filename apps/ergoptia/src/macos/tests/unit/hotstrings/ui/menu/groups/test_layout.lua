--- tests/unit/hotstrings/ui/menu/groups/test_layout.lua

--- ==============================================================================
--- MODULE: Hotstring Menu Captions And Order
--- DESCRIPTION:
--- Where the separators of the personal submenu fall, how a section is named in
--- another language or with the magic key, and what the shipped choices are.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."
local HEAD = { KEYS .. "scope_enable_all", KEYS .. "scope_disable_all", "-", KEYS .. "open_editor",
	KEYS .. "import", KEYS .. "open_file", "-", "Default: " .. KEYS .. "default_none", KEYS .. "close_on_add" }

local function with_personal(groups, body)
	Desk.run(function(desk, ctx)
		desk.formats[KEYS .. "default_category_prefix"] = "Default: "
		local Menu = require("hotstrings.ui.menu.hotstrings")
		ctx.hotfiles = {}
		for _, group in ipairs(groups) do
			desk.keymap.add_group(group[1], group[2])
			if group[1] ~= "custom" then ctx.hotfiles[#ctx.hotfiles + 1] = group[1] end
		end
		ctx.hotstring_editor = { open = function() end }
		local function rows() return Rows.children(Menu.build_custom(ctx, { group_counts = {} })) end
		body(desk, ctx, rows, Menu)
	end)
end

local function tail(rows)
	local titles = Rows.titles(rows)
	local out = {}
	for index = #HEAD + 1, #titles do out[#out + 1] = titles[index] end
	return out
end

local function head(rows)
	local titles = Rows.titles(rows)
	for index = #titles, #HEAD + 1, -1 do titles[index] = nil end
	return titles
end

local function one(name) return { name = name, count = 1 } end

helpers.describe("the parts of the personal submenu", function()
	helpers.it("are separated only where both sides have rows", function()
		with_personal({}, function(_, _, rows)
			helpers.assert_eq(head(rows()), HEAD)
			helpers.assert_eq(tail(rows()), {})
		end)
		with_personal({ { "personal", { one("a"), { name = "-" }, one("b") } } }, function(_, _, rows)
			helpers.assert_eq(tail(rows()), { "-", "a (1)", "-", "b (1)" })
		end)
		with_personal({ { "custom", { one("c") } } }, function(_, _, rows)
			helpers.assert_eq(tail(rows()), { "-", "c (1)" })
		end)
		with_personal({ { "personal_ext_file", { one("s") } } }, function(_, _, rows)
			helpers.assert_eq(tail(rows()), { "-", "file (1)" })
		end)
	end)

	helpers.it("show nothing for a group made of separators and placeholders only", function()
		local empty = { { name = "-" }, { name = "info", is_module_placeholder = true }, "text" }
		with_personal({ { "personal", empty }, { "custom", empty } }, function(_, _, rows)
			helpers.assert_eq(tail(rows()), {})
			local picker = Rows.get(rows(), "Default: ")
			helpers.assert_eq(Rows.titles(Rows.children(picker)), { KEYS .. "default_none" })
		end)
	end)

	helpers.it("leave the personal group out when its file is not loaded", function()
		with_personal({ { "custom", { one("c") } } }, function(desk, _, rows)
			desk.keymap.add_group("personal", { one("hidden") })
			helpers.assert_eq(Rows.find(rows(), "hidden"), nil)
		end)
	end)

	helpers.it("order folders before files, separated inside a folder only", function()
		with_personal({ { "personal_ext_a__z", { one("s") } }, { "personal_ext_a__b__c", { one("s") } },
			{ "personal_ext_solo", { one("s") } } }, function(_, _, rows)
			helpers.assert_eq(tail(rows()), { "-", "a (2)", "solo (1)" })
			local folder = Rows.children(Rows.get(rows(), "a (2)"))
			helpers.assert_eq(Rows.titles(folder), { "b (1)", "-", "z (1)" })
			helpers.assert_eq(Rows.titles(Rows.children(folder[1])), { "c (1)" })
		end)
	end)
end)

helpers.describe("the ticks of personal sections", function()
	helpers.it("are on for a section that is on, and the switch is offered at once", function()
		with_personal({ { "personal", { one("a") } } }, function(desk, ctx, rows)
			helpers.assert_eq(Rows.get(rows(), "a (1)").checked, true)
			ctx.paused = true
			helpers.assert_eq(Rows.get(rows(), "a (1)").checked, true)
			Rows.click(Rows.get(rows(), "a (1)"))
			helpers.assert_eq(desk.keymap.off["personal/a"], true)
		end)
	end)

	helpers.it("leave the parent unchecked for personal groups off and no custom section", function()
		with_personal({ { "personal", { one("a") } } }, function(desk, ctx, _, Menu)
			desk.keymap.groups.personal = false
			local menu = Menu.build_custom(ctx, { group_counts = { personal = 3 } })
			helpers.assert_eq(menu.checked, nil)
		end)
	end)
end)

helpers.describe("the deferred openings", function()
	helpers.it("wait for no more than the click itself", function()
		with_personal({ { "personal", { one("a") } } }, function(desk, ctx, rows)
			local delays = {}
			package.loaded["core.timing.engine.deferred_work"].after = function(seconds)
				delays[#delays + 1] = seconds
				return true
			end
			ctx.hotfile_paths = { personal = "/virtual/p.toml" }
			-- A fresh module reads the double's replaced function.
			package.loaded["hotstrings.ui.menu.custom"] = nil
			Rows.click(Rows.get(rows(), KEYS .. "open_editor"))
			Rows.click(Rows.get(rows(), KEYS .. "import"))
			Rows.click(Rows.get(rows(), KEYS .. "open_file"))
			helpers.assert_eq(delays, { 0, 0, 0 })
		end)
	end)
end)

local function with_locale(code, body)
	Desk.run(function(desk, ctx)
		local I18n = require("core.i18n.engine.i18n")
		local get_locale = I18n.get_locale
		I18n.get_locale = function() return code end
		desk.formats[KEYS .. "default_category_prefix"] = "Default: "
		ctx.applyTriggerChar = function(text) return (text:gsub("@", "★")) end
		local ok, err = xpcall(body, debug.traceback, desk, ctx, require("hotstrings.ui.menu.hotstrings"))
		I18n.get_locale = get_locale
		if not ok then error(err, 0) end
	end)
end

local DESCRIBED = {
	{ name = "one", description = { fr = "Un @", de = "Eins @" } },
	{ name = "only_english", description = { en = "English" } },
	{ name = "a_@_b", count = 2 },
}

helpers.describe("section captions", function()
	local function captions(code, expected)
		with_locale(code, function(desk, ctx, Menu)
			desk.keymap.add_group("magic_key", DESCRIBED)
			ctx.hotfiles = { "magic_key" }
			local category = Rows.children(Menu.build_groups(ctx, nil, {})[1])
			for _, caption in ipairs(expected) do
				helpers.assert_true(Rows.find(category, caption) ~= nil, code .. " shows " .. caption)
			end
			local bound = Menu.build_bound_section_rows(ctx, { { group = "magic_key", section = "a_@_b" },
				{ group = "magic_key", section = "one" } })
			helpers.assert_eq(bound[1].label, "a ★ b (2)", code)
			helpers.assert_eq(bound[2].label, expected[1], code)
		end)
	end

	helpers.it("follow the language, fall back on French, then on the section name", function()
		captions("de", { "Eins ★", "only english", "a ★ b (2)" })
		captions("es", { "Un ★", "only english", "a ★ b (2)" })
	end)

	helpers.it("name the default section the same way", function()
		with_locale("es", function(desk, ctx, Menu)
			desk.keymap.add_group("personal", DESCRIBED)
			ctx.hotfiles = { "personal" }
			local function picker(name)
				ctx.state.custom_default_section = name
				return Rows.title(Rows.get(Rows.children(Menu.build_custom(ctx, {})), "Default: "))
			end
			helpers.assert_eq(picker("one"), "Default: Un ★")
			helpers.assert_eq(picker("only_english"), "Default: only english")
			helpers.assert_eq(picker("a_@_b"), "Default: a ★ b")
		end)
	end)

	helpers.it("put the magic key into the names of personal sections and choices", function()
		with_locale("fr", function(desk, ctx, Menu)
			desk.keymap.add_group("personal", { { name = "a_@_b", count = 2 } })
			ctx.hotfiles = { "personal" }
			local rows = Rows.children(Menu.build_custom(ctx, {}))
			helpers.assert_true(Rows.find(rows, "a ★ b (2)") ~= nil)
			helpers.assert_eq(Rows.titles(Rows.children(Rows.get(rows, "Default: ")))[3], "a ★ b")
		end)
	end)
end)

helpers.describe("the hotstring menu module", function()
	helpers.it("ships the preview choices of the engine and an editor left open", function()
		Desk.run(function()
			local Menu = require("hotstrings.ui.menu.hotstrings")
			local engine = require("hotstrings.engine.expander").DEFAULT_STATE
			local defaults = Menu.DEFAULT_STATE
			helpers.assert_eq(defaults.custom_close_on_add, false)
			helpers.assert_eq(defaults.preview_star_enabled, engine.preview_star_enabled)
			helpers.assert_eq(defaults.preview_ai_enabled, engine.preview_ai_enabled)
			helpers.assert_eq({ defaults.terminator_states, defaults.delays, defaults.hotstrings }, { {}, {}, {} })
		end)
	end)

	helpers.it("answers for the parameter and personal menus too", function()
		Desk.run(function()
			local Menu = require("hotstrings.ui.menu.hotstrings")
			helpers.assert_eq(type(Menu.build_management), "function")
			helpers.assert_eq(type(Menu.build_custom), "function")
		end)
	end)

	helpers.it("draws personal information only for the module of that name", function()
		Desk.run(function(desk, ctx)
			local Menu = require("hotstrings.ui.menu.hotstrings")
			desk.keymap.add_group("magic_key", { { name = "pi", is_module_placeholder = true, description = "Other" } })
			ctx.hotfiles = { "magic_key" }
			ctx.module_sections = { magic_key = { pi = "another_module" } }
			ctx.personal_info = {}
			helpers.assert_eq(Rows.find(Menu.build_groups(ctx, nil, {}), "Other"), nil)
		end)
	end)
end)
