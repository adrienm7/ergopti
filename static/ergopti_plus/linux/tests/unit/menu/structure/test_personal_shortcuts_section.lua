--- tests/unit/menu/structure/test_personal_shortcuts_section.lua

--- ==============================================================================
--- MODULE: Shortcuts « Raccourcis personnels » Section (Linux)
--- DESCRIPTION:
--- Builds the real tray and checks the section the maintainer asked for on
--- 2026-12-20: « — Raccourcis personnels — », one switch per part the personal
--- file registered (or the declared greyed hint when it registered none), then
--- « Éditer le fichier… ». A click turns the part's switch over.
---
--- ROOT CAUSE ENCODED:
--- Only Windows listed the personal parts, in a submenu; the Linux tray had no
--- personal section and no row to edit its personal file.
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

--- The Shortcuts rows from the personal title to the file editor.
--- @return table rows, table i18n
local function personal_section()
	local i18n = require("core.i18n.engine.i18n")
	local items = helpers.load_module("menu.ui.builder.builder").build(shortcuts_on())
	local rows
	for _, item in ipairs(items) do
		if item.title == i18n.get("menu.shortcuts.title") then rows = item.menu end
	end
	helpers.assert_true(type(rows) == "table", "the tray must carry the Shortcuts submenu")
	local title = i18n.decorate_section(i18n.get("menu.shortcuts.personal"))
	local section
	for index, row in ipairs(rows) do
		if row.title == title then
			section = {}
			for offset = index, #rows do
				section[#section + 1] = rows[offset]
				if rows[offset].title == i18n.get("menu.shortcuts.edit_personal_file") then break end
			end
		end
	end
	helpers.assert_true(section ~= nil, "the Shortcuts menu carries the personal section")
	return section, i18n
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

helpers.describe("Shortcuts: the personal section (personal-shortcuts-section)", function()
	helpers.it("shows the greyed hint, then the file editor, when no part is registered", function()
		with_registry(function()
			local section, i18n = personal_section()
			helpers.assert_eq(#section, 3, "title, hint, file editor")
			helpers.assert_true(section[1].disabled == true, "the title is inert")
			helpers.assert_eq(section[2].title, i18n.get("menu.shortcuts.personal_empty"))
			helpers.assert_true(section[2].disabled == true, "the hint is greyed")
			helpers.assert_eq(section[3].title, i18n.get("menu.shortcuts.edit_personal_file"))
			helpers.assert_true(section[3].disabled ~= true and type(section[3].fn) == "function",
				"the file editor is a live row")
		end)
	end)

	helpers.it("lists one switch per registered part, and a click saves it", function()
		with_registry(function(Personal, saved)
			Personal.register("lock_screen", "Lock the screen")
			Personal.register("music")
			local section = personal_section()
			helpers.assert_eq(#section, 4, "title, two parts, file editor")
			helpers.assert_eq(section[2].title, "Lock the screen")
			helpers.assert_eq(section[3].title, "music")
			helpers.assert_true(section[2].checked ~= true, "a new part starts off")
			section[2].fn()
			helpers.assert_eq(saved.lock_screen, true, "the click saved the part's switch")
			helpers.assert_true(personal_section()[2].checked == true, "the rebuilt row is ticked")
		end)
	end)
end)
