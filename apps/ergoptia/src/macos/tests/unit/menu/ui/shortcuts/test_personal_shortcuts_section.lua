--- tests/unit/menu/ui/shortcuts/test_personal_shortcuts_section.lua

--- ==============================================================================
--- MODULE: Shortcuts « Raccourcis personnels » Submenu (macOS)
--- DESCRIPTION:
--- Renders the real Shortcuts submenu and checks the personal parts the
--- maintainer asked for on 2026-12-20, as a submenu since 2026-12-21:
--- « Raccourcis personnels › » right after « Raccourcis de gestion du script › »
--- (« Combinaisons de touches › » before it when Karabiner draws it), holding one
--- switch per part personal_shortcuts.lua registered (or the declared greyed
--- hint when it registered none), then « ↳ Éditer le fichier… » as its child
--- row. A click turns the part's switch over.
---
--- ROOT CAUSE ENCODED:
--- The inline « — Raccourcis personnels — » section mixed the parts with
--- « Éditer le fichier… » and made the Shortcuts menu very long.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The rendered Shortcuts rows around the personal submenu row.
--- @return table group the key-combination, script and personal rows, then the file editor
local function personal_group()
	local shortcuts = helpers.load_with_stubs("shortcuts.ui.menu.shortcuts")
	local ManifestMenu = require("menu.engine.manifest_menu")
	local item = shortcuts.build({
		state            = { shortcuts = true, script_control_shortcuts = { reload = "reload_script", quit = "none" } },
		-- Two chords, one set and one set to none, then a third with no action.
		script_control   = {
			script_chord_slots  = function() return { { id = "reload" }, { id = "quit" }, { id = "pause" } } end,
			script_chord_holder = function() return nil end,
		},
		save_prefs       = function() return true end,
		updateMenu       = function() end,
		applyTriggerChar = function(text) return text end,
		keep_awake_rows  = function() return nil end,
		shortcuts        = {
			list_shortcuts        = function() return {} end,
			is_enabled            = function() return true end,
			set_wrap_pairs_getter = function() end,
		},
	})
	local rows = ManifestMenu.render_rows({ item }, "top_level")[1].menu
	for _, row in ipairs(rows) do
		helpers.assert_true(not (type(row.title) == "string" and row.title:find("menu.shortcuts.personal", 1, true)
			and row.title:find("—", 1, true)), "the « — Raccourcis personnels — » section title is gone")
	end
	local title = require("core.i18n.engine.i18n").get("menu.shortcuts.personal") .. " ("
	for index, row in ipairs(rows) do
		if type(row.title) == "string" and row.title:sub(1, #title) == title then
			helpers.assert_true(index > 1, "the personal row follows the script shortcuts")
			return { rows[index - 1], row, rows[index + 1] }
		end
	end
	error("the Shortcuts menu carries no personal submenu row", 0)
end

--- Runs a body over a registry with in-memory switches.
--- @param body function body(Personal, saved)
local function with_registry(body)
	local Personal = require("shortcuts.engine.personal_features")
	Personal.shutdown()
	local saved = {}
	Personal.init({
		owner = "test.macos.section",
		saved = function() return saved end,
		persist = function(name, enabled) saved[name] = enabled; return true end,
		category_on = function() return true end,
		default_for = function() return false end,
	})
	local ok, err = pcall(body, Personal, saved)
	Personal.shutdown()
	if not ok then error(err, 0) end
end

helpers.describe("Shortcuts: the personal submenu on macOS (personal-shortcuts-submenu)", function()
	helpers.it("follows the script shortcuts, its file editor a child row under it", function()
		with_registry(function()
			local group = personal_group()
			-- Each submenu counts what it has set (maintainer, 2026-12-21): one
			-- chord set, none to none, and no part switched on.
			helpers.assert_eq(group[1].title, "Script management shortcuts (1)",
				"« Raccourcis de gestion du script (n) » precedes it, with no separator")
			helpers.assert_eq(group[2].title, "Personal shortcuts (0)", "« Raccourcis personnels (0) » with no part")
			helpers.assert_type(group[2].menu, "table", "« Raccourcis personnels » opens a submenu")
			helpers.assert_eq(group[3].title, "menu.shortcuts.edit_personal_file",
				"the file editor follows the submenu row")
			helpers.assert_type(group[3].fn, "function", "the file editor is a live row")
		end)
	end)

	helpers.it("shows the greyed hint alone when no part is registered", function()
		with_registry(function()
			local sub = personal_group()[2].menu
			helpers.assert_eq(#sub, 1, "the hint alone")
			helpers.assert_eq(sub[1].title, "menu.shortcuts.personal_empty")
			helpers.assert_true(sub[1].disabled == true, "the hint is greyed")
		end)
	end)

	helpers.it("lists one switch per registered part, and a click saves it", function()
		with_registry(function(Personal, saved)
			Personal.register("open_console", "Open the console")
			Personal.register("music")
			local sub = personal_group()[2].menu
			helpers.assert_eq(#sub, 2, "two parts, and nothing else")
			helpers.assert_eq(sub[1].title, "Open the console")
			helpers.assert_eq(sub[2].title, "music")
			helpers.assert_true(sub[1].checked ~= true, "a new part starts off")
			sub[1].fn()
			helpers.assert_eq(saved.open_console, true, "the click saved the part's switch")
			local rebuilt = personal_group()
			helpers.assert_true(rebuilt[2].menu[1].checked == true, "the rebuilt row is ticked")
			helpers.assert_eq(rebuilt[2].title, "Personal shortcuts (1)", "the title counts the part switched on")
		end)
	end)
end)
