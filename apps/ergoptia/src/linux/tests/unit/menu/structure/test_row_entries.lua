--- tests/unit/menu/structure/test_row_entries.lua

--- ==============================================================================
--- MODULE: Menu Rows Named by Their Entry (Linux)
--- DESCRIPTION:
--- Builds the real tray with one hotstring category and the wrap symbols, and
--- names the rows it draws once per entry.
---
--- ROOT CAUSE ENCODED:
--- A row drawn once per category or symbol had one reference for all of them,
--- so no shortcut, gesture or workflow could run it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ref = require("menu.engine.item_ref")
local Categories = require("tests.support.hotstrings.engine.menu.category_submenu_fixture")
local Shortcuts = require("tests.support.hotstrings.engine.menu.shortcuts_menu_dispatch_fixture")

--- The references the pickers offer for a built menu.
--- @param tree table
--- @return table offered value -> { type, disabled }
local function offered_by(tree)
	local Manifest = require("menu.engine.manifest_menu")
	local offered = {}
	for _, row in ipairs(Ref.flatten(Ref.picker_tree(tree, Manifest.row_ref, Manifest.resolve_menu_ref))) do
		offered[row.value] = row
	end
	return offered
end

helpers.describe("menu rows named by their entry (menu-row-entries)", function()
	helpers.it("a hotstring section and the file of its category are named by their ids", function()
		local config, log = Categories.fake_config({})
		local opened = {}
		local tree = { Categories.rolls_row(config, { on_open_file = function(path) opened[#opened + 1] = path; return true end }) }
		local offered = offered_by(tree)
		local section = "hotstring_category_menu/hotstring_category_sections@rolls/hc"
		helpers.assert_eq(offered[section] and offered[section].type, "check")
		helpers.assert_eq(offered["hotstring_file_commands/hotstring_file_open@rolls"].type, "command")

		local Manifest = require("menu.engine.manifest_menu")
		local function run(text) return Ref.run(tree, Manifest.row_ref, assert(Manifest.resolve_menu_ref(text), text)) end
		helpers.assert_eq(run(section .. ":on").status, "already", "the section is on")
		helpers.assert_eq(run(section .. ":off").status, "ran")
		helpers.assert_eq(log.sections, { "rolls.hc" })
		helpers.assert_eq(run("hotstring_file_commands/hotstring_file_open@rolls").status, "ran")
		helpers.assert_eq(#opened, 1)
		helpers.assert_eq(run("hotstring_category_menu/hotstring_category_sections@rolls/gone:on").reason_key,
			"menu_command.refused.entry_gone")
	end)

	helpers.it("a wrap symbol and the commands of its group are named by their keys", function()
		local offered = offered_by(Shortcuts.shortcuts_menu())
		local group = "@menu.shortcuts.wrap_symbols_title"
		helpers.assert_eq(offered["shortcuts_menu/wrap_symbols_menu" .. group .. "/%28"].type, "check")
		helpers.assert_eq(offered["wrap_symbols_group_controls/wrap_symbols_disable_group" .. group].type, "command")
	end)

	helpers.it("a key keeps one spelling, with only the characters a reference holds", function()
		local RowEntries = require("menu.engine.rows.row_entries")
		local row = {}
		RowEntries.mark(row, "a~b é-_.Z/")
		helpers.assert_eq(RowEntries.of(row), "a%7Eb%20%C3%A9-_.Z%2F")
	end)
end)
