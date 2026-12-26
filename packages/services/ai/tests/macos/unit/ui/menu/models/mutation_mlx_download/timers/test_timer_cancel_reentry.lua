--- tests/unit/ai/ui/menu/models/mutation_mlx_download/timers/test_timer_cancel_reentry.lua

--- ==============================================================================
--- MODULE: MLX Download Timer Cancellation Re-entry
--- DESCRIPTION:
--- A PAUSE that arrives while a retry cancels the download's timers arms the
--- cleanup timer inside that very loop. The loop must survive the new slot: it
--- raised "invalid key to 'next'" and left the retry half done.
--- ==============================================================================

local helpers = require("tests.helpers")
local Faults = require("tests.support.ai.models_mutation.downloads.mlx_download_faults")

helpers.describe("MLX download timers canceled under a PAUSE", function()
	-- Which slot the loop is on depends on the interpreter's hash order, so both
	-- cancellations of a retry take the PAUSE in turn
	for _, mark in ipairs({ "timer cancel 3#1", "timer cancel 30#1" }) do
		helpers.it("does not raise when the pause arrives at " .. mark, function()
			local summary = Faults.run({ lifecycle = true }, "retried", mark, "pause")
			for _, line in ipairs(summary) do
				helpers.assert_nil(line:find("retry UI callback' raised", 1, true), line)
			end
		end)
	end
end)
