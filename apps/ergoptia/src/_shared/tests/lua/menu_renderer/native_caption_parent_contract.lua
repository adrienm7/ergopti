--- _shared/tests/lua/menu_renderer/native_caption_parent_contract.lua

--- ==============================================================================
--- MODULE: Native Caption Parent Contract
--- DESCRIPTION:
--- A group whose caption comes from the driver declares no translation key.
--- group_row() asked the catalogue for that missing key, and the real i18n
--- module raises on it, so the declared parent could never be drawn. Runs over
--- the driver's own renderer, manifest and i18n, not doubles.
--- ==============================================================================

local M = {}

--- @param h table The driver's test helpers.
function M.register(h)
	h.describe("renderer: a parent captioned by the driver, over the real i18n", function()
		h.it("(native-caption-parent) draws the caption the driver answers", function()
			local menu = require("menu.engine.manifest_menu")
			local child = { { title = "Child" } }
			local row = menu.group_row("hotstring_language_parent_lua", "hotstring_language_children", child, {
				hotstring_language_name = function() return "Français" end,
				hotstring_language_count = function() return "3" end,
			})
			h.assert_eq(row, { label = "Français (3)", submenu = child })
			h.assert_true(rawequal(row.submenu, child))
		end)
	end)
end

return M
