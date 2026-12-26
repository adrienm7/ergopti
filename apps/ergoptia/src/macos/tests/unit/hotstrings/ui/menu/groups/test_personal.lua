--- tests/unit/hotstrings/ui/menu/groups/test_personal.lua

--- ==============================================================================
--- MODULE: Personal Hotstring Menu
--- DESCRIPTION:
--- The personal submenu: its counts, its editor and file rows, the default
--- section picker, the personal and custom sections and the tree of personal
--- files.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local KEYS = "menu.hotstrings."
local COUNTS = { group_counts = { personal = 5, custom = 1, personal_ext_work__zz = 1, autocorrection = 900 } }

local function editor()
	local owner = { opened = {}, sections = {}, closing = {} }
	owner.open = function(mode) owner.opened[#owner.opened + 1] = mode or "editor" end
	owner.set_default_section = function(name) owner.sections[#owner.sections + 1] = name or "none" end
	owner.set_close_on_add = function(value) owner.closing[#owner.closing + 1] = value end
	return owner
end

local SCOPE = "settings.engine.scope.personal_file_scope"

-- The file owner's admission has its own suite; here it answers as told.
local function with_personal(body)
	helpers.with_fresh_modules({ SCOPE }, function() Desk.run(function(desk, ctx)
		desk.admitted = true
		package.loaded[SCOPE] = { bind = function() return function() return desk.admitted end end }
		desk.formats[KEYS .. "default_category_prefix"] = "Default: "
		local Menu = require("hotstrings.ui.menu.hotstrings")
		desk.keymap.add_group("personal", { { name = "code_words", count = 3 }, { name = "-" },
			{ name = "mine", description = "Mine", count = 2 }, { name = "info", is_module_placeholder = true },
			"not a section" })
		desk.keymap.add_group("custom", { { name = "scratch", count = 1 } })
		desk.keymap.add_group("personal_ext_work__mail", { { name = "a_b", count = 5 }, { name = "-" },
			{ name = "c", count = 2 }, { name = "h", count = 40, is_module_placeholder = true }, { name = "d" } })
		desk.keymap.add_group("personal_ext_work__zz", { { name = "s", count = 1 } })
		desk.keymap.add_group("personal_ext_alone", { { name = "s" } })
		desk.keymap.add_group("personal_ext_empty", {})
		ctx.hotfiles = { "autocorrection", "personal", "personal_ext_work__zz", "personal_ext_work__mail",
			"personal_ext_alone", "personal_ext_empty" }
		ctx.hotfile_paths = { personal = "/virtual/personal.toml", personal_ext_alone = "/virtual/alone.toml" }
		ctx.hotstring_editor = editor()
		local function build(counts) return Menu.build_custom(ctx, counts or COUNTS) end
		local function rows(counts) return Rows.children(build(counts)) end
		body(desk, ctx, rows, build)
	end) end)
end

-- The submenu of a personal file or folder, found by the path of captions.
local function inside(rows, ...) return Rows.children(Rows.path(rows, ...)) end

local function picker(rows) return Rows.get(rows, "Default: ") end

helpers.describe("the personal submenu", function()
	helpers.it("counts the personal and custom entries only, and is ticked while any is on", function()
		with_personal(function(desk, _, _, build)
			local menu = build()
			helpers.assert_eq(menu.label, "category.personal (7)")
			helpers.assert_eq(menu.checked, true)
			helpers.assert_eq(build({}).label, "category.personal (0)")
			helpers.assert_eq(build({}).checked, nil)
			for _, name in ipairs({ "personal", "custom", "personal_ext_work__zz", "personal_ext_work__mail",
				"personal_ext_alone", "personal_ext_empty" }) do desk.keymap.groups[name] = false end
			helpers.assert_eq(build().checked, nil, "no open gate means no tick")
			desk.keymap.groups.personal_ext_alone = true
			helpers.assert_eq(build().checked, true)
		end)
	end)

	helpers.it("lists the personal sections, then the file tree, then the custom ones", function()
		with_personal(function(_, _, rows)
			local titles = table.concat(Rows.titles(rows()), "|")
			local wanted = { "code words (3)", "Mine (2)", "work (8)", "alone", "scratch (1)" }
			local from = 1
			for _, title in ipairs(wanted) do
				local found = titles:find(title, from, true)
				helpers.assert_true(found ~= nil, title .. " in order within " .. titles)
				from = found
			end
			helpers.assert_eq(Rows.find(rows(), "empty"), nil, "a file without any section has no row")
			helpers.assert_eq(Rows.find(rows(), "autocorrection"), nil)
		end)
	end)

	helpers.it("nests each file under its folders, with the entries that are on", function()
		with_personal(function(desk, _, rows)
			local folder = Rows.get(rows(), "work (8)")
			helpers.assert_eq(Rows.titles(Rows.children(folder)), { "mail (7)", "zz (1)" })
			helpers.assert_eq(Rows.path(rows(), "work", "mail", "a b").title, "a b (5)")
			desk.keymap.off["personal_ext_work__mail/a_b"] = true
			helpers.assert_eq(Rows.title(Rows.get(rows(), "work")), "work (3)")
			helpers.assert_true(Rows.find(rows(), "mail (2)") ~= nil)
		end)
	end)

	helpers.it("names a folder without any entry without a number", function()
		with_personal(function(desk, _, rows)
			desk.keymap.off["personal_ext_work__mail/a_b"] = true
			desk.keymap.off["personal_ext_work__mail/c"] = true
			desk.keymap.off["personal_ext_work__zz/s"] = true
			local folder = Rows.get(rows(), "work")
			helpers.assert_eq(Rows.title(folder), "work")
			helpers.assert_eq(Rows.titles(Rows.children(folder)), { "mail", "zz" })
		end)
	end)
end)

helpers.describe("switching personal sections and files", function()
	helpers.it("switches a personal section and a custom one", function()
		with_personal(function(desk, _, rows)
			Rows.click(Rows.get(rows(), "Mine (2)"))
			helpers.assert_eq(desk.keymap.off["personal/mine"], true)
			helpers.assert_eq(desk.features, { { "Mine", false } })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			helpers.assert_eq(Rows.get(rows(), "Mine (2)").checked, nil)
			Rows.click(Rows.get(rows(), "Mine (2)"))
			helpers.assert_eq(desk.keymap.off["personal/mine"], nil)
			Rows.click(Rows.get(rows(), "scratch (1)"))
			helpers.assert_eq(desk.keymap.off["custom/scratch"], true)
		end)
	end)

	helpers.it("announces nothing when a section switch is refused, unsaved or the engine will not start", function()
		with_personal(function(desk, _, rows)
			desk.keymap.refuse.disable_section = true
			Rows.click(Rows.get(rows(), "Mine (2)"))
			helpers.assert_eq({ desk.saves, #desk.features }, { 0, 0 })
			desk.keymap.refuse.disable_section, desk.save_answer = nil, false
			Rows.click(Rows.get(rows(), "Mine (2)"))
			helpers.assert_eq({ desk.redraws, #desk.features }, { 0, 0 })
			desk.keymap.refuse.start = true
			Rows.click(Rows.get(rows(), "Mine (2)"))
			helpers.assert_eq(desk.keymap.off["personal/mine"], true, "stays off")
			helpers.assert_eq(desk.keymap.count("enable_section"), 0)
		end)
	end)

	helpers.it("grays the sections of a switched-off group", function()
		with_personal(function(desk, _, rows)
			desk.keymap.groups.personal = false
			local row = Rows.get(rows(), "Mine (2)")
			helpers.assert_eq({ Rows.action(row), row.disabled }, { nil, true })
		end)
	end)

	helpers.it("switches a whole personal file from its commands", function()
		with_personal(function(desk, ctx, rows)
			Rows.click(Rows.get(inside(rows(), "alone"), KEYS .. "scope_disable_all"))
			helpers.assert_eq(desk.keymap.groups.personal_ext_alone, false)
			helpers.assert_eq(ctx.state.hotstrings.personal_ext_alone, false)
		end)
	end)

	helpers.it("switches every personal group from its top commands", function()
		with_personal(function(desk, _, rows)
			Rows.click(Rows.get(rows(), KEYS .. "scope_disable_all"))
			for _, name in ipairs({ "personal", "custom", "personal_ext_alone", "personal_ext_work__zz" }) do
				helpers.assert_eq(desk.keymap.groups[name], false, name)
			end
		end)
	end)
end)

helpers.describe("a personal file the owner no longer admits", function()
	helpers.it("switches neither a section nor the whole file", function()
		with_personal(function(desk, _, rows)
			desk.admitted = false
			Rows.click(Rows.get(inside(rows(), "alone"), "s"))
			Rows.click(Rows.get(inside(rows(), "alone"), KEYS .. "scope_disable_all"))
			helpers.assert_eq(desk.keymap.off["personal_ext_alone/s"], nil)
			helpers.assert_eq(desk.keymap.groups.personal_ext_alone, true)
			helpers.assert_eq(desk.saves, 0)
		end)
	end)

	helpers.it("switches nothing when the check itself fails", function()
		with_personal(function(desk, _, rows)
			package.loaded[SCOPE].bind = function() return function() error("gone", 0) end end
			Rows.click(Rows.get(inside(rows(), "alone"), "s"))
			helpers.assert_eq(desk.keymap.off["personal_ext_alone/s"], nil)
		end)
	end)
end)

helpers.describe("the editor and file rows", function()
	helpers.it("open the editor and its import dialog after the click", function()
		with_personal(function(desk, ctx, rows)
			Rows.click(Rows.get(rows(), KEYS .. "open_editor"))
			Rows.click(Rows.get(rows(), KEYS .. "import"))
			helpers.assert_eq(#ctx.hotstring_editor.opened, 0)
			Desk.drain(desk)
			helpers.assert_eq(ctx.hotstring_editor.opened, { "editor", "import" })
		end)
	end)

	helpers.it("open nothing for an editor gone before the work runs", function()
		with_personal(function(desk, ctx, rows)
			Rows.click(Rows.get(rows(), KEYS .. "open_editor"))
			Rows.click(Rows.get(rows(), KEYS .. "import"))
			local gone = ctx.hotstring_editor
			ctx.hotstring_editor = nil
			Desk.drain(desk)
			helpers.assert_eq(gone.opened, {})
		end)
	end)

	helpers.it("gray the editor rows without an editor", function()
		with_personal(function(_, ctx, rows)
			ctx.hotstring_editor = nil
			helpers.assert_eq(Rows.get(rows(), KEYS .. "open_editor").disabled, true)
		end)
	end)

	helpers.it("open the personal file, and a file of the tree", function()
		with_personal(function(desk, _, rows)
			Rows.click(Rows.get(rows(), KEYS .. "open_file"))
			Rows.click(Rows.get(inside(rows(), "alone"), KEYS .. "open_file"))
			Desk.drain(desk)
			helpers.assert_eq(desk.opened, { "/virtual/personal.toml", "/virtual/alone.toml" })
			local zz = Rows.path(rows(), "work", "zz")
			helpers.assert_eq(Rows.find(Rows.children(zz), KEYS .. "open_file"), nil, "no path, no row")
		end)
	end)

	helpers.it("keep the configuration rows usable while paused", function()
		with_personal(function(desk, ctx, rows)
			ctx.paused = true
			Rows.click(Rows.get(rows(), KEYS .. "open_editor"))
			Rows.click(Rows.get(rows(), "Mine (2)"))
			Desk.drain(desk)
			helpers.assert_eq(ctx.hotstring_editor.opened, { "editor" })
			helpers.assert_eq(desk.keymap.off["personal/mine"], true)
		end)
	end)
end)

helpers.describe("closing the editor after adding", function()
	helpers.it("ticks, tells the editor and saves", function()
		with_personal(function(desk, ctx, rows)
			local row = Rows.get(rows(), KEYS .. "close_on_add")
			helpers.assert_eq(row.checked == true, false)
			Rows.click(row)
			helpers.assert_eq(ctx.state.custom_close_on_add, true)
			helpers.assert_eq(ctx.hotstring_editor.closing, { true })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			helpers.assert_eq(Rows.get(rows(), KEYS .. "close_on_add").checked, true)
			desk.save_answer = false
			helpers.assert_eq(Rows.click(Rows.get(rows(), KEYS .. "close_on_add")), false)
			helpers.assert_eq(desk.redraws, 1)
		end)
	end)
end)

helpers.describe("the default section picker", function()
	helpers.it("offers none and each personal section, and records the choice", function()
		with_personal(function(desk, ctx, rows)
			local row = picker(rows())
			helpers.assert_eq(row.title, "Default: " .. KEYS .. "default_none")
			helpers.assert_eq(Rows.titles(Rows.children(row)),
				{ KEYS .. "default_none", "-", "code words", "Mine" })
			helpers.assert_eq(Rows.children(row)[1].checked, true)
			Rows.click(Rows.children(row)[4])
			helpers.assert_eq(ctx.state.custom_default_section, "mine")
			helpers.assert_eq(ctx.hotstring_editor.sections, { "mine" })
			helpers.assert_eq({ desk.saves, desk.redraws }, { 1, 1 })
			row = picker(rows())
			helpers.assert_eq(row.title, "Default: Mine")
			helpers.assert_eq({ Rows.children(row)[4].checked, Rows.children(row)[3].checked == true }, { true, false })
			Rows.click(Rows.children(row)[1])
			helpers.assert_eq(ctx.state.custom_default_section, nil)
			helpers.assert_eq(ctx.hotstring_editor.sections, { "mine", "none" })
			helpers.assert_eq(desk.redraws, 2)
		end)
	end)

	helpers.it("names a section without a description, and one that no longer exists", function()
		with_personal(function(_, ctx, rows)
			ctx.state.custom_default_section = "code_words"
			helpers.assert_eq(picker(rows()).title, "Default: code words")
			ctx.state.custom_default_section = "removed"
			helpers.assert_eq(picker(rows()).title, "Default: removed")
		end)
	end)

	helpers.it("redraws nothing when the choice cannot be saved", function()
		with_personal(function(desk, ctx, rows)
			desk.save_answer = false
			ctx.hotstring_editor = nil
			helpers.assert_eq(Rows.click(Rows.children(picker(rows()))[3]), false)
			helpers.assert_eq(Rows.click(Rows.children(picker(rows()))[1]), false)
			helpers.assert_eq(desk.redraws, 0)
		end)
	end)

	helpers.it("offers only none without a real personal section", function()
		with_personal(function(desk, _, rows)
			desk.keymap.sections.personal = { { name = "-" }, { name = "info", is_module_placeholder = true } }
			helpers.assert_eq(Rows.titles(Rows.children(picker(rows()))), { KEYS .. "default_none" })
		end)
	end)
end)
