--- tests/unit/hotstrings/ui/test_submenu_personal_mixed.lua

--- ==============================================================================
--- MODULE: A Personal File Beside An Unreadable Folder (Linux)
--- DESCRIPTION:
--- The Personal section says it holds nothing only when it does: one file and
--- one folder nobody can read are two things to show.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")

helpers.describe("the Personal section with a file and an unreadable folder", function()
	helpers.it("shows both, and never says it is empty", function()
		World.run(function(world)
			world.config.personal_file_sources = function()
				return { { descriptor = PersonalFiles.describe({ "empty.toml" }) } }
			end
			world.config.personal_unavailable_directories = function() return { { label = "Locked folder" } } end
		end, function(world)
			local text = World.text(world.rows())
			local section = text:sub(text:find("§menu.hotstrings.personal_header", 1, true),
				text:find("§menu.extensions.header", 1, true))
			helpers.assert_contains(section, "empty (0)")
			helpers.assert_contains(section, "Locked folder")
			helpers.assert_nil(section:find("menu.hotstrings.no_group_loaded", 1, true), section)
		end)
	end)
end)
