--- tests/unit/core/ui/webview/test_tray_command_pages.lua

--- ==============================================================================
--- MODULE: Tray Command Pages
--- DESCRIPTION:
--- A tray row names the folder of the page it opens, below _shared/ui. A row
--- naming a folder that does not ship opens an empty window, so every row is
--- followed to its page, and the rows whose page has another name are pinned.
--- ==============================================================================

local h = require("tests.helpers")
local Pages = h.load_module("core.ui.ui.tray_command_pages")
local UI = h.driver_root():gsub("/$", "") .. "/../_shared/ui/"

h.describe("tray command pages", function()
	h.it("names a page that ships for every row", function()
		local rows = 0
		for command, page in pairs(Pages) do
			rows = rows + 1
			local file = page ~= "" and io.open(UI .. page .. "/index.html", "rb")
			h.assert_true(file, tostring(command) .. " opens the missing page « " .. page .. " »")
			file:close()
		end
		h.assert_true(rows > 1, "the table must not be empty")
	end)

	h.it("sends the rows sharing an editor to the same page", function()
		h.assert_eq(Pages.edit_nav_layer, Pages.ergopti_studio)
		h.assert_eq(Pages.personal_hotstring_import, Pages.personal_hotstring_open_editor)
	end)
end)
