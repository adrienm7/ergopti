--- tests/unit/menu/ui/shortcuts/owner/test_shortcuts_menu_unnamed_family.lua

--- ==============================================================================
--- MODULE: Shortcuts Submenu — An Unnamed Wrap Family
--- DESCRIPTION:
--- A wrap family whose name key is empty is titled by the section's key, like a
--- family with none, and the submenu still builds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.shortcuts.menu_desk")

local case = Desk.case





-- ====================================
-- ====================================
-- ======= 1/ The family's name =======
-- ====================================
-- ====================================

helpers.describe("the Shortcuts submenu's wrap families", function()
	case("titles a family whose name is empty by the section's", function(world)
		package.loaded["shortcuts.engine.actions.text"].WRAP_GROUPS[2].i18n = ""
		Desk.build(world)
		local rows = Desk.root(world).providers.wrap_symbols_menu()
		local titles = {}
		local function collect(list)
			for _, row in ipairs(list) do
				if type(row.label) == "string" then titles[#titles + 1] = row.label end
				if type(row.items) == "table" then collect(row.items) end
			end
		end
		collect(rows)
		local found = false
		for _, title in ipairs(titles) do
			if title:find("T:menu.shortcuts.wrap_symbols_title (", 1, true) == 1 then found = true end
		end
		helpers.assert_true(found, table.concat(titles, " | "))
	end)
end)
