--- tests/unit/menu/structure/test_shortcuts_actions_section.lua

--- ==============================================================================
--- MODULE: Shortcuts « Actions et automatisations » Section (Linux)
--- DESCRIPTION:
--- Builds the real tray and checks the section the maintainer placed at the
--- top of the Shortcuts menu on 2026-12-20: right after the switch, the
--- restore and the clear, a « — Actions et automatisations — » title, the
--- workflows editor, the « Anti-veille » submenu with its keep-awake rows and
--- the « Caps Word » submenu, then a separator. Configuration no longer holds
--- « Anti-veille ».
---
--- ROOT CAUSE ENCODED:
--- The workflows editor sat alone in the middle of Shortcuts and the
--- anti-sleep submenu lived in Configuration.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Whether a built row is a separator.
--- @param row table|nil
--- @return boolean
local function is_separator(row)
	return type(row) == "table" and (row.separator == true or row.title == "-")
end

--- A tray context with the Shortcuts category on or off.
--- @param enabled boolean|nil What the Shortcuts switch reads; on by default.
--- @return table
local function shortcuts_on(enabled)
	local function noop() end
	local on = function() return enabled ~= false end
	return {
		_version = "9.9.9",
		on_quit = noop,
		shortcuts = { is_enabled = on, toggle = noop, is_caps_word_active = function() return false end,
			get_wrap_pairs = function() return {} end, get_wrap_pair_list = function() return {} end },
	}
end

--- The submenu of the top-level row titled `title`.
--- @param items table
--- @param title string
--- @return table|nil
local function submenu_titled(items, title)
	for _, item in ipairs(items or {}) do
		if item.title == title then return item.menu end
	end
	return nil
end

helpers.describe("Shortcuts: the actions section (menu-actions-section)", function()
	helpers.it("opens the menu after its first group, with the workflows and Anti-veille", function()
		local i18n = require("core.i18n.engine.i18n")
		local items = helpers.load_module("menu.ui.builder.builder").build(shortcuts_on())
		local rows = submenu_titled(items, i18n.get("menu.shortcuts.title"))
		helpers.assert_true(type(rows) == "table", "the tray must carry the Shortcuts submenu")
		local drawn = {}
		for index = 1, 9 do
			local row = rows[index]
			drawn[index] = is_separator(row) and "-" or tostring(row and row.title)
		end
		helpers.assert_eq(table.concat(drawn, " | "), table.concat({
			i18n.get("menu.shortcuts.enable"),
			i18n.get("common.restore_recommended"),
			i18n.get("common.clear_to_system"),
			"-",
			i18n.decorate_section(i18n.get("menu.shortcuts.header_actions")),
			i18n.get("menu.shortcuts.user_workflows"),
			i18n.get("menu.keep_awake.title"),
			i18n.get("menu.caps_word.title"),
			"-",
		}, " | "), "the actions section follows the first group")
		helpers.assert_true(rows[5].disabled == true, "the section title is inert")
		helpers.assert_true(type(rows[7].menu) == "table" and #rows[7].menu > 0,
			"« Anti-veille » opens its keep-awake rows")
		helpers.assert_eq(rows[7].menu[1].title, i18n.decorate_section(i18n.get("menu.keep_awake.header_presets")),
			"the keep-awake submenu keeps its contents")
		helpers.assert_true(type(rows[8].menu) == "table" and #rows[8].menu > 0,
			"« Caps Word » opens its auto-off settings")
	end)

	-- Maintainer, 2026-12-20: the anti-sleep mode does not depend on the
	-- Shortcuts switch, so its row declares independent_of_category and stays
	-- live while every other row of the menu is greyed.
	helpers.it("keeps « Anti-veille » live while Shortcuts is off (menu-category-independent)", function()
		local i18n = require("core.i18n.engine.i18n")
		local items = helpers.load_module("menu.ui.builder.builder").build(shortcuts_on(false))
		local rows = submenu_titled(items, i18n.get("menu.shortcuts.title"))
		helpers.assert_true(type(rows) == "table", "the tray must carry the Shortcuts submenu")
		helpers.assert_eq(rows[7].title, i18n.get("menu.keep_awake.title"), "« Anti-veille » keeps its plain title")
		helpers.assert_true(rows[7].disabled ~= true, "« Anti-veille » is not greyed")
		helpers.assert_true(type(rows[7].menu) == "table" and #rows[7].menu > 0, "« Anti-veille » still opens")
		helpers.assert_true(rows[6].disabled == true, "the workflows row follows the Shortcuts switch")
	end)

	helpers.it("leaves Configuration without « Anti-veille »", function()
		local i18n = require("core.i18n.engine.i18n")
		local items = helpers.load_module("menu.ui.builder.builder").build(shortcuts_on())
		local rows = submenu_titled(items, i18n.get("menu.configuration.title"))
		helpers.assert_true(type(rows) == "table", "the tray must carry the Configuration submenu")
		for _, row in ipairs(rows) do
			helpers.assert_true(row.title ~= i18n.get("menu.keep_awake.title"), "no Anti-veille row in Configuration")
		end
	end)
end)
