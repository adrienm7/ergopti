--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_stale_tail.lua

--- ==============================================================================
--- MODULE: MLX Download Stale Log Tail
--- DESCRIPTION:
--- A caller that goes away while the log tail is built gets no started tail and
--- leaves no task behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run

helpers.describe("MLX download log tail of a departed caller", function()
	helpers.it("frees the tail slot once the cancelled tail ends", function()
		run({}, function(world)
			-- The caller is current until the tail task has been built
			world.on["is_current"] = function()
				return table.concat(world.journal, "\n"):find("task new MLX download log tail", 1, true) == nil
			end
			world.pull()
			world.detach()
			helpers.assert_nil(table.concat(world.journal, "\n"):find("task start tail", 1, true),
				"a tail is never started for a caller that left")
			world.task("tail").finish(15, "", "")
			helpers.assert_nil(world.deps.active_tasks.download_tail)
			helpers.assert_nil(world.deps.active_tasks.download)
		end)
	end)
end)
