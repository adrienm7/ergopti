--- tests/unit/settings/preferences/test_sections_are_config_sections.lua

--- ==============================================================================
--- MODULE: Preferences Sections Are Configuration Sections
--- DESCRIPTION:
--- Every name in the preferences SECTIONS list is a top-level TOML section a
--- key map writes to. The list seeds the saved file, so a name no key owns
--- writes an empty section into the user's config.toml.
---
--- ROOT CAUSE ENCODED:
--- The S27, S28 and S29 folder moves appended "onboarding", "keyboard" and
--- "layouts" to this list as if it named source folders, so every save wrote
--- three empty sections no setting reads.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("preferences: SECTIONS names only configuration sections", function()
	helpers.it("every listed section is the section of some key map entry", function()
		local path = helpers.driver_root() .. "/settings/engine/preferences/preferences.lua"
		local file = assert(io.open(path, "rb"))
		local source = assert(file:read("*a")); assert(file:close())
		local list = assert(source:match("\nlocal SECTIONS = (%b{})"), "the SECTIONS list must exist")
		local names = {}
		for name in list:gmatch('"([^"]+)"') do names[#names + 1] = name end
		helpers.assert_true(#names > 0, "the SECTIONS list names no section: the scan is broken")
		for _, name in ipairs(names) do
			helpers.assert_true(source:find('sec%s*=%s*"' .. name:gsub("%p", "%%%0") .. '"') ~= nil,
				"SECTIONS names " .. name .. ", which no key map entry writes")
		end
	end)
end)
