--- tests/unit/ai/ui/menu/models/mutation_mlx_download/launcher/test_launch_text.lua

--- ==============================================================================
--- MODULE: MLX Download Launch Text and Late Staleness
--- DESCRIPTION:
--- Pins the closing lines of the launcher script, and that a caller which went
--- away while the progress window opened gets no download.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run

helpers.describe("MLX download launch text", function()
	helpers.it("ends the launcher detached from the terminal with a clean exit", function()
		run({}, function(world)
			world.pull()
			local script = world.files[world_support.SH]
			helpers.assert_contains(script, "exec 1>/dev/null 2>/dev/null\nexit 0\n")
		end)
	end)

	helpers.it("starts nothing for a caller that left while the window opened", function()
		run({}, function(world)
			-- The caller is current until the window has been asked to open
			world.on["is_current"] = function()
				return table.concat(world.journal, "\n"):find("window show ", 1, true) == nil
			end
			world.pull()
			local journal = table.concat(world.take(), "\n")
			helpers.assert_nil(journal:find("icon 📥 0%", 1, true), journal)
			world_support.assert_ended(journal, "stale")
		end)
	end)
end)
