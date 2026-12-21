--- tests/unit/menu/structure/test_personal_shortcuts_section.lua

--- ==============================================================================
--- MODULE: Shortcuts « Raccourcis personnels » Submenu (Linux)
--- DESCRIPTION:
--- Builds the real tray and checks the personal parts the maintainer asked for
--- on 2026-12-20, as a submenu since 2026-12-21: « Raccourcis personnels › »
--- after « Combinaisons de touches › » and « Raccourcis de gestion du script › »
--- in one group, holding one switch per part the personal file registered (or
--- the declared greyed hint when it registered none), then « ↳ Éditer le
--- fichier… » as its child row. A click turns the part's switch over.
---
--- ROOT CAUSE ENCODED:
--- The inline « — Raccourcis personnels — » section mixed the parts with
--- « Éditer le fichier… » and made the Shortcuts menu very long.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A tray context with the Shortcuts category on.
--- @return table
local function shortcuts_on()
	local function noop() end
	local on = function() return true end
	return {
		_version = "9.9.9",
		on_quit = noop,
		shortcuts = { is_enabled = on, toggle = noop, is_caps_word_active = function() return false end,
			get_wrap_pairs = function() return {} end, get_wrap_pair_list = function() return {} end },
	}
end

--- The Shortcuts rows around the personal submenu row.
--- @return table group the key-combination, script and personal rows, then the file editor
--- @return table i18n
local function personal_group()
	local i18n = require("core.i18n.engine.i18n")
	local items = helpers.load_module("menu.ui.builder.builder").build(shortcuts_on())
	local rows
	for _, item in ipairs(items) do
		if item.title == i18n.get("menu.shortcuts.title") then rows = item.menu end
	end
	helpers.assert_true(type(rows) == "table", "the tray must carry the Shortcuts submenu")
	for _, row in ipairs(rows) do
		helpers.assert_true(row.title ~= i18n.decorate_section(i18n.get("menu.shortcuts.personal")),
			"the « — Raccourcis personnels — » section title is gone")
	end
	local title = i18n.get("menu.shortcuts.personal") .. " ("
	for index, row in ipairs(rows) do
		if type(row.title) == "string" and row.title:sub(1, #title) == title then
			helpers.assert_true(index > 2, "the personal row follows two rows")
			return { rows[index - 2], rows[index - 1], row, rows[index + 1] }, i18n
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
		owner = "test.linux.section",
		saved = function() return saved end,
		persist = function(name, enabled) saved[name] = enabled; return true end,
		category_on = function() return true end,
		default_for = function() return false end,
	})
	local ok, err = pcall(body, Personal, saved)
	Personal.shutdown()
	if not ok then error(err, 0) end
end

helpers.describe("Shortcuts: the personal submenu (personal-shortcuts-submenu)", function()
	helpers.it("sits with the two shortcut submenus, its file editor a child row under it", function()
		with_registry(function()
			local group, i18n = personal_group()
			-- Each submenu of the group counts what it has set (maintainer, 2026-12-21).
			local combinations = require("keyboard.ui.menu_key_combinations").assigned_count(shortcuts_on())
			helpers.assert_eq(group[1].title, i18n.get("menu.shortcuts.key_combinations")
				.. " (" .. tostring(combinations) .. ")", "« Combinaisons de touches (n) » opens the group")
			local Chords, chords = require("shortcuts.engine.script_chords"), 0
			for _, slot in ipairs(Chords.slots()) do
				if (Chords.get_action(slot.id) or "none") ~= "none" then chords = chords + 1 end
			end
			helpers.assert_eq(group[2].title, i18n.get("menu.shortcuts.script_shortcuts") .. " (" .. tostring(chords) .. ")",
				"« Raccourcis de gestion du script (n) » precedes it, with no separator")
			helpers.assert_eq(group[3].title, i18n.get("menu.shortcuts.personal") .. " (0)",
				"« Raccourcis personnels (0) » with no part")
			helpers.assert_type(group[3].menu, "table", "« Raccourcis personnels » opens a submenu")
			local edit = i18n.get("menu.shortcuts.edit_personal_file")
			local wrap = i18n.get("menu.shortcuts.wrap_symbols_title")
			helpers.assert_eq(group[4].title, edit, "the file editor follows the submenu row")
			helpers.assert_true(edit:find("↳", 1, true) ~= nil, "the file editor is drawn as a child row")
			helpers.assert_eq(edit:sub(1, edit:find("↳", 1, true)), wrap:sub(1, wrap:find("↳", 1, true)),
				"the child prefix is the wrap symbols row's")
			helpers.assert_true(group[4].disabled ~= true and type(group[4].fn) == "function",
				"the file editor is a live row")
		end)
	end)

	helpers.it("shows the greyed hint alone when no part is registered", function()
		with_registry(function()
			local group, i18n = personal_group()
			local sub = group[3].menu
			helpers.assert_eq(#sub, 1, "the hint alone")
			helpers.assert_eq(sub[1].title, i18n.get("menu.shortcuts.personal_empty"))
			helpers.assert_true(sub[1].disabled == true, "the hint is greyed")
		end)
	end)

	helpers.it("lists one switch per registered part, and a click saves it", function()
		with_registry(function(Personal, saved)
			Personal.register("lock_screen", "Lock the screen")
			Personal.register("music")
			local sub = personal_group()[3].menu
			helpers.assert_eq(#sub, 2, "two parts, and nothing else")
			helpers.assert_eq(sub[1].title, "Lock the screen")
			helpers.assert_eq(sub[2].title, "music")
			helpers.assert_true(sub[1].checked ~= true, "a new part starts off")
			sub[1].fn()
			helpers.assert_eq(saved.lock_screen, true, "the click saved the part's switch")
			local rebuilt, i18n = personal_group()
			helpers.assert_true(rebuilt[3].menu[1].checked == true, "the rebuilt row is ticked")
			helpers.assert_eq(rebuilt[3].title, i18n.get("menu.shortcuts.personal") .. " (1)",
				"the title counts the part switched on")
		end)
	end)
end)
