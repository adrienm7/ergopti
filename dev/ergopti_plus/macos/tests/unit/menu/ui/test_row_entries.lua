--- tests/unit/menu/ui/test_row_entries.lua

--- ==============================================================================
--- MODULE: Menu Rows Named by Their Entry (macOS)
--- DESCRIPTION:
--- Builds the real rows of a hotstring category and names its sections by
--- their ids, ticked or not.
---
--- ROOT CAUSE ENCODED:
--- An unticked row is drawn without a tick at all on macOS: read from the row,
--- a switch that is off would be offered as a command, and refused once on.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("menu rows named by their entry (menu-row-entries)", function()
	helpers.it("the sections of a category are switches whatever their state", function()
		local hotstrings = helpers.load_with_stubs("hotstrings.ui.menu.hotstrings")
		local switched = {}
		local ctx = {
			paused = false, hotfiles = { "alpha.toml" },
			get_group_name = function(path) return (path:gsub("%.toml$", "")) end,
			state = { hotstrings = {}, keymap = true },
			applyTriggerChar = function(value) return value end,
			keymap = {
				is_group_enabled = function() return true end,
				get_sections = function() return { { name = "one" }, { name = "two" } } end,
				is_section_enabled = function(_, name) return name == "one" end,
			},
			save_prefs = function() return true end, updateMenu = function() end, notify_feature = function() end,
		}
		for _, name in ipairs({ "enable_section", "disable_section", "set_section_enabled" }) do
			ctx.keymap[name] = function(_, section) switched[#switched + 1] = section; return true end
		end
		local Manifest = require("menu.engine.manifest_menu")
		local Ref = require("menu.engine.item_ref")
		local rows = hotstrings.build_groups(ctx, nil, { group_counts = {} })
		-- The renderer draws a provider's rows; the category carries its own tree.
		local tree = Manifest.render_rows(rows, "hotstring_categories_standard")
		local offered = {}
		for _, row in ipairs(Ref.flatten(Ref.picker_tree(tree, Manifest.row_ref, Manifest.resolve_menu_ref))) do
			offered[row.value] = row.type
		end
		local list = "hotstring_category_menu/hotstring_category_sections@alpha/"
		helpers.assert_eq(offered[list .. "one"], "check")
		helpers.assert_eq(offered[list .. "two"], "check")
		local function run(text) return Ref.run(tree, Manifest.row_ref, assert(Manifest.resolve_menu_ref(text), text)) end
		helpers.assert_eq(run(list .. "one:on").status, "already")
		helpers.assert_eq(run(list .. "two:off").status, "already")
		helpers.assert_eq(run(list .. "two:on").status, "ran")
	end)
end)
