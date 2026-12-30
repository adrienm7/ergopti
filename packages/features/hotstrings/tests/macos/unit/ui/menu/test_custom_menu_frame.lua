--- hotstrings/tests/macos/unit/ui/menu/test_custom_menu_frame.lua

--- ==============================================================================
--- MODULE: Personal Hotstrings Menu — Whole Frame
--- DESCRIPTION:
--- The personal menu as a user reads it: its counted and ticked parent row, the
--- editor, import and file rows, the default-section picker and the section
--- rows of the personal and dynamic groups, then what each of those rows does.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.menu_world.custom")
local Rows = require("tests.support.hotstrings.menu_world.rows")

local COUNTS = { group_counts = { personal = 1200, custom = 3, other = 50 } }

local function standard(w)
	w.group("personal", {
		{ name = "a_b", count = 1200 }, { name = "-" }, { name = "module", is_module_placeholder = true },
		"stray", { name = "c_d", description = "Cee" }, { name = "e_f", description = "", count = 0 },
	}, true, "/p/personal.toml")
	w.group("custom", { { name = "z_z", count = 3 } })
end

local function caption(w, default_name)
	w.ctx.state.custom_default_section = default_name
	return Rows.title(Rows.get({ w.build(COUNTS) }, "Default: "))
end

local function row(w, title) return Rows.get({ w.build(COUNTS) }, title) end
local function calls(w) return w.editor_calls end

helpers.describe("personal hotstrings menu: whole frame", function()
	helpers.it("draws the counted parent, the controls, the picker and every section", function()
		World.run(function(w)
			standard(w)
			w.km.off["personal/c_d"] = true
			World.assert_tree({ w.build(COUNTS) }, {
				"category.personal (1 203) [x]",
				"  menu.hotstrings.scope_enable_all *",
				"  menu.hotstrings.scope_disable_all *",
				"  -",
				"  menu.hotstrings.open_editor *",
				"  menu.hotstrings.import *",
				"  menu.hotstrings.open_file *",
				"  -",
				"  Default: menu.hotstrings.default_none",
				"    menu.hotstrings.default_none [x] *",
				"    -",
				"    a b [ ] *",
				"    Cee [ ] *",
				"    e f [ ] *",
				"  menu.hotstrings.close_on_add [ ] *",
				"  -",
				"  a b (1 200) [x] *",
				"  -",
				"  Cee *",
				"  e f (0) [x] *",
				"  -",
				"  z z (3) [x] *",
			})
		end)
	end)

	helpers.it("applies the magic key spelling to every section caption", function()
		World.run(function(w)
			standard(w)
			w.ctx.applyTriggerChar = function(text) return "<" .. text .. ">" end
			local rows = { w.build(COUNTS) }
			helpers.assert_true(Rows.find(rows, "<a b> (1 200)") ~= nil, "section row")
			helpers.assert_true(Rows.find(rows, "<Cee>") ~= nil, "picker and section rows")
		end)
	end)
end)

helpers.describe("personal hotstrings menu: gates and ticks", function()
	helpers.it("grays the sections of a switched-off group and unchecks an empty family", function()
		World.run(function(w)
			w.group("personal", { { name = "one", count = 1 } }, false)
			w.group("custom", {}, false)
			w.ctx.state.custom_close_on_add = true
			World.assert_tree({ w.build({ group_counts = { personal = 1 } }) }, {
				"category.personal (1)",
				"  menu.hotstrings.scope_enable_all *",
				"  menu.hotstrings.scope_disable_all *",
				"  -",
				"  menu.hotstrings.open_editor *",
				"  menu.hotstrings.import *",
				"  menu.hotstrings.open_file *",
				"  -",
				"  Default: menu.hotstrings.default_none",
				"    menu.hotstrings.default_none [x] *",
				"    -",
				"    one [ ] *",
				"  menu.hotstrings.close_on_add [x] *",
				"  -",
				"  one (1) [x] (off)",
			})
		end)
	end)

	helpers.it("ticks the family when any one gate is open and it holds a hotstring", function()
		World.run(function(w)
			w.group("custom", {}, false)
			w.group("personal", { { name = "one" } }, false)
			w.group("personal_ext_work", { { name = "two" } }, true)
			helpers.assert_eq(w.build({ group_counts = { personal = 2 } }).checked, true)
			helpers.assert_eq(w.build({ group_counts = {} }).checked, nil)
			helpers.assert_eq(w.build(nil).checked, nil)
			helpers.assert_eq(w.build(nil).label, "category.personal (0)")
			helpers.assert_eq(w.build({}).label, "category.personal (0)")
		end)
	end)

	helpers.it("ticks the family for the dynamic group alone only when it lists sections", function()
		World.run(function(w)
			w.group("custom", { { name = "z" } }, true)
			helpers.assert_eq(w.build({ group_counts = { custom = 1 } }).checked, true)
			w.km.sections.custom = nil
			helpers.assert_eq(w.build({ group_counts = { custom = 1 } }).checked, nil)
		end)
	end)
end)

helpers.describe("personal hotstrings menu: empty frames", function()
	helpers.it("draws only the controls when nothing is loaded", function()
		World.run(function(w)
			w.ctx.hotfile_paths = nil
			World.assert_tree({ w.build(nil) }, {
				"category.personal (0)",
				"  menu.hotstrings.scope_enable_all *",
				"  menu.hotstrings.scope_disable_all *",
				"  -",
				"  menu.hotstrings.open_editor *",
				"  menu.hotstrings.import *",
				"  menu.hotstrings.open_file *",
				"  -",
				"  Default: menu.hotstrings.default_none",
				"    menu.hotstrings.default_none [x] *",
				"  menu.hotstrings.close_on_add [ ] *",
			})
		end)
	end)

	helpers.it("draws the controls without an engine", function()
		World.run(function(w)
			w.ctx.keymap = nil
			w.ctx.hotfiles = { "personal" }
			local parent = w.build(COUNTS)
			helpers.assert_eq(parent.checked, true, "the saved gate answers without an engine")
			helpers.assert_true(Rows.find({ parent }, "menu.hotstrings.close_on_add") ~= nil)
		end)
	end)
end)

helpers.describe("personal hotstrings menu: default section caption", function()
	helpers.it("names the chosen section by its description, else by its spaced name", function()
		World.run(function(w)
			w.group("personal", {
				"stray", { name = "a_b", description = "Alpha" }, { name = "c_d" }, { name = "e_f", description = "" },
				{ name = "g_h", description = 5 }, { name = "i_j", description = {} },
				{ name = "k_l", description = { fr = "Bonjour" } },
				{ name = "m_n", description = { fr = "Salut", [require("core.i18n.engine.i18n").get_locale()] = "Hello" } },
			})
			w.ctx.applyTriggerChar = function(text) return "<" .. text .. ">" end
			helpers.assert_eq(caption(w, "a_b"), "Default: <Alpha>")
			helpers.assert_eq(caption(w, "c_d"), "Default: <c d>")
			helpers.assert_eq(caption(w, "e_f"), "Default: <e f>")
			helpers.assert_eq(caption(w, "g_h"), "Default: <g h>")
			helpers.assert_eq(caption(w, "i_j"), "Default: <i j>")
			helpers.assert_eq(caption(w, "m_n"), "Default: <Hello>")
			helpers.assert_eq(caption(w, "gone"), "Default: gone")
			helpers.assert_eq(caption(w, nil), "Default: menu.hotstrings.default_none")
			w.km.sections.personal = nil
			helpers.assert_eq(caption(w, "a_b"), "Default: a_b")
		end)
	end)

	helpers.it("falls back to the French description of the chosen section", function()
		World.run(function(w)
			local i18n = require("core.i18n.engine.i18n")
			local locale = i18n.get_locale
			i18n.get_locale = function() return "de" end
			w.group("personal", { { name = "k_l", description = { fr = "Bonjour" } } })
			local shown = caption(w, "k_l")
			i18n.get_locale = locale
			helpers.assert_eq(shown, "Default: Bonjour")
		end)
	end)

	helpers.it("offers no picker choice for separators and module placeholders only", function()
		World.run(function(w)
			w.group("personal", { { name = "-" }, { name = "module", is_module_placeholder = true }, "stray" })
			local picker = Rows.get({ w.build(nil) }, "Default: ")
			helpers.assert_eq(Rows.titles(Rows.children(picker)), { "menu.hotstrings.default_none" })
			local all = Rows.titles(w.build(nil).submenu)
			helpers.assert_eq(all[#all], "menu.hotstrings.close_on_add", "no section row and no boundary")
		end)
	end)
end)

helpers.describe("personal hotstrings menu: controls", function()
	helpers.it("opens the editor and its import dialog after the menu closed", function()
		World.run(function(w)
			standard(w)
			Rows.click(row(w, "menu.hotstrings.open_editor"))
			Rows.click(row(w, "menu.hotstrings.import"))
			helpers.assert_eq(#calls(w), 0, "nothing runs inside the click")
			require("tests.support.hotstrings.menu_world.desk").drain(w.desk)
			helpers.assert_eq(calls(w), { { "open", false }, { "open", "import" } })
		end)
	end)

	helpers.it("grays the editor rows without an editor and survives one gone or failing", function()
		World.run(function(w)
			local Desk = require("tests.support.hotstrings.menu_world.desk")
			local editor = w.ctx.hotstring_editor
			local open, import = row(w, "menu.hotstrings.open_editor"), row(w, "menu.hotstrings.import")
			w.ctx.hotstring_editor = nil
			Rows.click(open)
			Rows.click(import)
			Desk.drain(w.desk)
			for _, value in ipairs({ false, {}, { open = true } }) do
				w.ctx.hotstring_editor = value or nil
				for _, title in ipairs({ "menu.hotstrings.open_editor", "menu.hotstrings.import" }) do
					helpers.assert_eq(row(w, title).disabled, true, title)
				end
			end
			w.ctx.hotstring_editor = editor
			editor.open = function() error("webview refused", 0) end
			Rows.click(row(w, "menu.hotstrings.open_editor"))
			Rows.click(row(w, "menu.hotstrings.import"))
			Desk.drain(w.desk)
		end)
	end)

	helpers.it("opens the personal file and reports a file that will not open", function()
		World.run(function(w)
			local Desk = require("tests.support.hotstrings.menu_world.desk")
			local Logger = require("core.logger.engine.logger")
			local errors, original = 0, Logger.error
			Logger.error = function() errors = errors + 1 end
			standard(w)
			Rows.click(row(w, "menu.hotstrings.open_file"))
			helpers.assert_eq(#w.desk.opened, 0, "nothing runs inside the click")
			Desk.drain(w.desk)
			local opened_quietly = errors
			w.desk.open_answer = false
			Rows.click(row(w, "menu.hotstrings.open_file"))
			Desk.drain(w.desk)
			local after_refusal = errors
			package.loaded["core.process.adapters.shell_runner"].open = function() error("no launcher", 0) end
			Logger.error = original
			helpers.assert_eq(w.desk.opened, { "/p/personal.toml", "/p/personal.toml" })
			helpers.assert_eq(opened_quietly, 0)
			helpers.assert_eq(after_refusal, 1)
		end)
	end)

	helpers.it("reports a launcher that raises and opens nothing without a path", function()
		World.run(function(w)
			local Desk = require("tests.support.hotstrings.menu_world.desk")
			local Logger = require("core.logger.engine.logger")
			local errors, original = 0, Logger.error
			package.loaded["core.process.adapters.shell_runner"].open = function() error("no launcher", 0) end
			standard(w)
			Logger.error = function() errors = errors + 1 end
			Rows.click(row(w, "menu.hotstrings.open_file"))
			Desk.drain(w.desk)
			Logger.error = original
			helpers.assert_eq(errors, 1)
			for _, paths in ipairs({ false, {}, { personal = "" }, { personal = 7 } }) do
				w.ctx.hotfile_paths = paths or nil
				helpers.assert_eq(Rows.click(row(w, "menu.hotstrings.open_file")), false)
			end
			helpers.assert_eq(#w.desk.deferred, 0)
		end)
	end)
end)

helpers.describe("personal hotstrings menu: saved preferences", function()
	helpers.it("toggles close-on-add, tells the editor, saves and redraws", function()
		World.run(function(w)
			standard(w)
			Rows.click(row(w, "menu.hotstrings.close_on_add"))
			helpers.assert_eq(w.ctx.state.custom_close_on_add, true)
			Rows.click(row(w, "menu.hotstrings.close_on_add"))
			helpers.assert_eq(w.ctx.state.custom_close_on_add, false)
			helpers.assert_eq(calls(w), { { "close", true }, { "close", false } })
			helpers.assert_eq({ w.desk.saves, w.desk.redraws }, { 2, 2 })
			w.desk.save_answer = false
			helpers.assert_eq(Rows.click(row(w, "menu.hotstrings.close_on_add")), false)
			helpers.assert_eq(w.desk.redraws, 2, "a refused save does not redraw")
		end)
	end)

	helpers.it("sets and clears the default section through the editor and the save", function()
		World.run(function(w)
			standard(w)
			local function picker() return Rows.children(row(w, "Default: ")) end
			Rows.click(picker()[4])
			helpers.assert_eq(w.ctx.state.custom_default_section, "c_d")
			helpers.assert_eq(picker()[4].checked, true)
			helpers.assert_eq(picker()[1].checked, false)
			Rows.click(picker()[1])
			helpers.assert_eq(w.ctx.state.custom_default_section, nil)
			helpers.assert_eq(calls(w), { { "default", "c_d" }, { "default", false } })
			helpers.assert_eq({ w.desk.saves, w.desk.redraws }, { 2, 2 })
			w.desk.save_answer = false
			helpers.assert_eq(Rows.click(picker()[4]), false)
			helpers.assert_eq(Rows.click(picker()[1]), false)
			helpers.assert_eq(w.desk.redraws, 2)
		end)
	end)

	helpers.it("saves the choices when there is no editor or it cannot take them", function()
		World.run(function(w)
			standard(w)
			local editors = { false, {}, { set_default_section = 1, set_close_on_add = 1 },
				{ set_default_section = function() error("closed", 0) end,
					set_close_on_add = function() error("closed", 0) end } }
			for _, value in ipairs(editors) do
				w.ctx.hotstring_editor = value or nil
				local before = w.desk.saves
				Rows.click(row(w, "menu.hotstrings.close_on_add"))
				local picker = Rows.children(row(w, "Default: "))
				Rows.click(picker[3])
				Rows.click(picker[1])
				helpers.assert_eq(w.desk.saves, before + 3)
			end
		end)
	end)
end)

helpers.describe("personal hotstrings menu: a paused script, a refused frame, any file path", function()
	helpers.it("grays the grayed controls of a paused script without an action", function()
		World.run(function(w)
			standard(w)
			w.ctx.paused = true
			local rows = w.build(COUNTS).submenu
			helpers.assert_true(Rows.action(Rows.get(rows, "menu.hotstrings.open_editor")) ~= nil)
			helpers.assert_true(Rows.action(Rows.get(rows, "menu.hotstrings.close_on_add")) ~= nil,
				"configuration stays open while paused")
		end)
	end)

	helpers.it("keeps the grayed editor rows of a paused script clickable", function()
		World.run(function(w)
			standard(w)
			w.ctx.paused = true
			w.ctx.hotstring_editor = nil
			local rows = w.build(COUNTS).submenu
			for _, key in ipairs({ "menu.hotstrings.open_editor", "menu.hotstrings.import" }) do
				local control = Rows.get(rows, key)
				helpers.assert_eq(control.disabled, true, key)
				helpers.assert_true(Rows.action(control) ~= nil, key)
			end
		end)
	end)

	helpers.it("draws nothing, and logs nothing more, when a personal frame is refused", function()
		for _, frame in ipairs({ "hotstring_personal_default_frame", "hotstring_personal_controls_frame" }) do
			for _, paused in ipairs({ false, true }) do
				World.run(function(w)
					standard(w)
					w.ctx.paused = paused
					local Logger = require("core.logger.engine.logger")
					local Manifest = require("menu.engine.manifest_menu")
					local log_error, template = Logger.error, Manifest.template_rows
					local lines = {}
					Logger.error = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
					Manifest.template_rows = function(key, ...)
						if key == frame then return nil end
						return template(key, ...)
					end
					local built = table.pack(pcall(w.build, COUNTS))
					Manifest.template_rows, Logger.error = template, log_error
					helpers.assert_eq(built, { true, nil, n = 2 }, frame)
					helpers.assert_eq(lines, {}, frame)
				end)
			end
		end
	end)

	helpers.it("opens a personal file whatever word its path is", function()
		World.run(function(w)
			standard(w)
			-- Only a missing or empty path is refused, never a particular name.
			w.ctx.hotfile_paths = { personal = "mutated" }
			Rows.click(row(w, "menu.hotstrings.open_file"))
			require("tests.support.hotstrings.menu_world.desk").drain(w.desk)
			helpers.assert_eq(w.desk.opened, { "mutated" })
		end)
	end)
end)
