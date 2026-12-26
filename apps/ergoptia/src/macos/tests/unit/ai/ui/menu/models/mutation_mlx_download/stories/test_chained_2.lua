--- tests/unit/ai/ui/menu/models/mutation_mlx_download/stories/test_chained_2.lua

--- ==============================================================================
--- MODULE: MLX Download Under Chained Faults, part 2
--- DESCRIPTION:
--- A download that reaches a late state through a chain of faults: each story is what the user ended up with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.downloads.mlx_download_chained_runs")
local Sequences = require("tests.support.ai.models_mutation.downloads.mlx_download_sequences")

local CASES = {
	{
		name = "reattach | uncommitted at timer arm 3 #2; uncommitted at is_current #6",
		case = { plan={lifecycle=true}, ops="reattach", faults={{"timer arm 3",2,"uncommitted"},{"is_current",6,"uncommitted"}} },
		expected = {
			"reattach = true true",
			Runs.RUN_09_LOG_START_REATTACHING,
			"download=free tail=tail armed=3",
			"pull true",
			"timer arm 0.5",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer arm 3",
			"log error: MLX download 'poll' timer acquisition was refused.",
			"timer cancel 0.5",
			"timer cancel 3",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"icon reset",
			"window complete false | Model B",
			"notify <mlx.download_failed> | <mlx.download_failed_body %s> | error",
			"terminal false | poll_timer_refused",
			"timer arm 0.25",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			Runs.RUN_06_REQUIREMENT_ADOPT_MLX,
		},
	},
}

helpers.describe("MLX download under chained faults, part 2", function()
	Sequences.describe(CASES)
end)
