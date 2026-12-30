--- hotstrings/tests/macos/unit/ui/menu/test_rest_category_menu.lua

--- ==============================================================================
--- MODULE: Hotstring Category Menu Edges
--- DESCRIPTION:
--- Opening a category file, the captions of its sections, the personal
--- information editor row and what a refused switch or a partial engine leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.management")
local Desk = require("tests.support.hotstrings.menu_world.desk")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local OPEN = "menu.hotstrings.open_file"

local function menu() return require("hotstrings.ui.menu.hotstrings") end

local function category(w, sections, counts)
	w.km.add_group("demo", sections or { { name = "a_b" } })
	w.ctx.hotfiles = { "demo" }
	w.ctx.hotfile_paths = { demo = "/virtual/demo.toml" }
	return function()
		return menu().build_groups(w.ctx, nil, counts or { group_counts = { demo = 1 } })
	end
end

local function row(build, title) return Rows.get(build()[1].submenu, title) end

local function has(text, part) helpers.assert_true(text:find(part, 1, true) ~= nil, part .. " in: " .. text) end

local EDIT = "menu.shortcuts.edit_personal_info"
local FRAME = "personal_info_editor_frame"
local function information(w, rows_of)
	local build = category(w, { { name = "pi", is_module_placeholder = true },
		{ name = "no", is_module_placeholder = true } })
	w.ctx.module_sections = { demo = { pi = { mod_id = "personal_info", description = "Details" },
		no = { mod_id = "something_else", description = "Other" } } }
	local opened = {}
	w.ctx.personal_info = { open_editor = function() opened[#opened + 1] = true end }
	if rows_of then
		local Manifest = require("menu.engine.manifest_menu")
		local original = Manifest.template_rows
		Manifest.template_rows = function(key, ...)
			if key == FRAME then return rows_of() end
			return original(key, ...)
		end
	end
	return function() return build()[1].submenu end, opened
end
local function editor_row(w, shape)
	local build = information(w, shape)
	return Rows.find(build(), EDIT) or Rows.find(build(), "Edit")
end

helpers.describe("hotstring category menu: its file", function()
	helpers.it("opens the file after the menu closed and reports only a failure", function()
		World.run(function(w)
			local build = category(w)
			local delays = {}
			local deferred = package.loaded["core.timing.engine.deferred_work"]
			local after = deferred.after
			deferred.after = function(delay, body, label)
				delays[#delays + 1] = { delay, label }
				return after(delay, body, label)
			end
			Rows.click(row(build, OPEN))
			helpers.assert_eq(delays, { { 0, "menu_hotstrings.open_toml" } })
			helpers.assert_eq(#w.desk.opened, 0)
			Desk.drain(w.desk)
			helpers.assert_eq({ w.desk.opened, w.text("error") }, { { "/virtual/demo.toml" }, "" })
			w.desk.open_answer = false
			Rows.click(row(build, OPEN))
			Desk.drain(w.desk)
			has(w.text("error"), "could not be opened")
		end)
	end)

	helpers.it("reports a launcher that raises", function()
		World.run(function(w)
			package.loaded["core.process.adapters.shell_runner"].open = function() error("no launcher", 0) end
			local build = category(w)
			Rows.click(row(build, OPEN))
			Desk.drain(w.desk)
			has(w.text("error"), "could not be opened")
		end)
	end)

	helpers.it("has no open row for a category registered with an empty path", function()
		World.run(function(w)
			local build = category(w)
			w.ctx.hotfile_paths.demo = ""
			helpers.assert_nil(Rows.find(build()[1].submenu, OPEN))
		end)
	end)
end)

helpers.describe("hotstring category menu: captions and counts", function()
	helpers.it("names a section by its description, the French one, else its name", function()
		World.run(function(w)
			local i18n = require("core.i18n.engine.i18n")
			local locale = i18n.get_locale
			i18n.get_locale = function() return "de" end
			local build = category(w, { { name = "a_b", description = { fr = "Bonjour" } },
				{ name = "c_d", description = {} }, { name = "e_f", description = 4 } })
			w.ctx.applyTriggerChar = function(text) return "<" .. text .. ">" end
			local titles = Rows.titles(build()[1].submenu)
			i18n.get_locale = locale
			local last = #titles
			helpers.assert_eq({ titles[last - 2], titles[last - 1], titles[last] }, { "<Bonjour>", "<c d>", "<e f>" })
		end)
	end)

	helpers.it("counts nothing for a category the counter does not list", function()
		World.run(function(w)
			local build = category(w, nil, { group_counts = {} })
			helpers.assert_eq(build()[1].label, "demo (0)")
		end)
	end)

	helpers.it("draws no submenu for a category without sections, and marks it a switch", function()
		World.run(function(w)
			local build = category(w, {})
			local item = build()[1]
			helpers.assert_eq(item.submenu, nil)
			local RowEntries = require("menu.engine.rows.row_entries")
			helpers.assert_eq(RowEntries.is_switch(item), true)
			build = category(w)
			helpers.assert_eq(RowEntries.is_switch(build()[1]), false)
		end)
	end)

	helpers.it("draws one boundary between sections and none around them", function()
		World.run(function(w)
			local build = category(w, { { name = "-" }, { name = "one" }, { name = "-" }, { name = "-" },
				{ name = "two" }, { name = "-" }, "stray" })
			local titles = Rows.titles(build()[1].submenu)
			local from
			for index, title in ipairs(titles) do
				if title == "one" then from = index end
			end
			local tail = {}
			for index = from - 1, #titles do tail[#tail + 1] = titles[index] end
			helpers.assert_eq(tail, { "-", "one", "-", "two" })
		end)
	end)
end)

helpers.describe("hotstring category menu: shared entry points", function()
	helpers.it("gives the section rows of an extension their spelled captions", function()
		World.run(function(w)
			w.km.add_group("demo", { { name = "a_b", count = 2 } })
			w.ctx.applyTriggerChar = function(text) return "<" .. text .. ">" end
			local rows = menu().build_bound_section_rows(w.ctx, { { group = "demo", section = "a_b" } })
			helpers.assert_eq(rows[1].label, "<a b> (2)")
		end)
	end)

	helpers.it("shares the parameter and personal submenus", function()
		World.run(function()
			for _, name in ipairs({ "build_management", "build_custom", "category_scope_fn" }) do
				helpers.assert_type(menu()[name], "function", name)
			end
		end)
	end)

	helpers.it("starts from the engine's preview choices and an open editor", function()
		World.run(function()
			local state = menu().DEFAULT_STATE
			local engine = require("hotstrings.engine.expander").DEFAULT_STATE
			helpers.assert_eq(state.preview_star_enabled, engine.preview_star_enabled)
			helpers.assert_eq({ state.custom_close_on_add, state.hotstrings, state.delays }, { false, {}, {} })
		end)
	end)
end)

helpers.describe("hotstring category menu: refusals", function()
end)

helpers.describe("hotstring category menu: refusals by name", function()
	helpers.it("names each switch that did not commit and refuses a missing writer", function()
		World.run(function(w)
			local build = category(w)
			w.km.disable_section = nil
			Rows.click(row(build, "a b"))
			has(w.text("error"), "toggle hotstring section")
			has(w.text("error"), "did not commit (false)")
		end)
		World.run(function(w)
			local build = category(w, {})
			w.km.disable_group = nil
			Rows.click(build()[1])
			has(w.text("error"), "toggle hotstring group")
			has(w.text("error"), "did not commit (false)")
		end)
		World.run(function(w)
			local build = category(w, {})
			local item = build()[1]
			w.ctx.keymap = nil
			Rows.click(item)
			has(w.text("error"), "did not commit (false)")
		end)
	end)

	helpers.it("names a refused language and extension choice", function()
		World.run(function(w)
			category(w)
			w.km.refuse.set_groups_sections_enabled = true
			local all = menu().build_language_bulk_actions(w.ctx, { "demo" })[1]
			Rows.click(all)
			has(w.text("error"), "set language hotstring sections")
			menu().commit_extension_selection(w.ctx, { "demo" }, {}, false)
			has(w.text("error"), "extension hotstring selection")
		end)
	end)

	helpers.it("refuses an engine without a batch writer, quietly for an extension", function()
		World.run(function(w)
			category(w)
			local all = menu().build_language_bulk_actions(w.ctx, { "demo" })[1]
			w.km.set_groups_sections_enabled = nil
			helpers.assert_eq(menu().commit_extension_selection(w.ctx, { "demo" }, {}, false), false)
			helpers.assert_eq({ #w.desk.notices, w.text("error") }, { 0, "" })
			Rows.click(all)
			has(w.text("error"), "did not commit (false)")
		end)
	end)
end)

helpers.describe("hotstring category menu: personal information", function()
	helpers.it("draws the switch only for its own module", function()
		World.run(function(w)
			local rows = information(w)
			helpers.assert_true(Rows.find(rows(), "Details") ~= nil)
			helpers.assert_nil(Rows.find(rows(), "Other"))
		end)
	end)
end)

helpers.describe("hotstring category menu: the editor declaration", function()
	helpers.it("adds the editor row only when it is one plain command", function()
		local function action() end
		local cases = {
			plain = { { { label = "Edit", action = action } }, true },
			extra = { { { label = "Edit", action = action, checked = true } }, false },
			greyed = { { { label = "Edit", action = action, disabled = true } }, false },
			empty_label = { { { label = "", action = action } }, false },
			no_action = { { { label = "Edit" } }, false },
			two = { { { label = "Edit", action = action }, { label = "Edit2", action = action } }, false },
		}
		for name, case in pairs(cases) do
			World.run(function(w)
				local build = information(w, function() return case[1] end)
				local titles = Rows.titles(build())
				local drawn = 0
				for _, title in ipairs(titles) do
					if title == "Edit" or title == "" or title == "Edit2" then drawn = drawn + 1 end
				end
				helpers.assert_eq(drawn, case[2] and 1 or 0, name)
			end)
		end
	end)

	helpers.it("opens nothing once the declaration is withdrawn", function()
		World.run(function(w)
			local rows, opened = information(w)
			local root = require("menu.engine.manifest_menu").get_root()
			local declared = root[FRAME]
			local edit = Rows.get(rows(), EDIT)
			root[FRAME] = nil
			helpers.assert_eq(Rows.click(edit), false)
			helpers.assert_eq(#w.desk.deferred, 0)
			root[FRAME] = declared
			local labels = {}
			local deferred = package.loaded["core.timing.engine.deferred_work"]
			local after = deferred.after
			deferred.after = function(delay, body, label)
				labels[#labels + 1] = label
				return after(delay, body, label)
			end
			Rows.click(edit)
			root[FRAME] = nil
			Desk.drain(w.desk)
			root[FRAME] = declared
			helpers.assert_eq({ labels, #opened }, { { "menu_hotstrings.open_personal_info" }, 0 })
		end)
	end)
end)
