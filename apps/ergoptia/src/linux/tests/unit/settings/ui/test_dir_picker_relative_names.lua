--- tests/unit/settings/ui/test_dir_picker_relative_names.lua

--- ==============================================================================
--- MODULE: Folder Picker Relative Names
--- DESCRIPTION:
--- A folder name that is not absolute is refused whatever it spells; it is
--- never exchanged for the default configuration folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Picker = require("settings.ui.dir_picker")

local PATHS = { default_config_dir = function() return "/default" end }

helpers.describe("folder picker relative names", function()
	helpers.it("refuses every relative name, with or without a trailing separator", function()
		for _, name in ipairs({ "Documents", "mutated", ".config", " " }) do
			for _, value in ipairs({ name, name .. "/", name .. "//" }) do
				helpers.assert_eq(Picker.normalize(PATHS, value), nil, value)
			end
		end
	end)
end)
