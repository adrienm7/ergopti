--- tests/unit/ai/ui/menu/models/mutation_mlx_download/stories/test_late.lua

--- ==============================================================================
--- MODULE: MLX Download Under Late Deliveries
--- DESCRIPTION:
--- A chunk, a completion or a release that arrives after its turn: each story is what the user ended up with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.downloads.mlx_download_late_runs")
local Sequences = require("tests.support.ai.models_mutation.downloads.mlx_download_sequences")

local CASES = {
	{
		name = "pull pid lexit0 ok fire1 progress | @t0 at after MLX download freshness check",
		case = { plan={lifecycle=true}, ops="pull pid lexit0 ok fire1 progress", faults={{"after MLX download freshness check",nil,"@t0"}} },
		expected = {
			Runs.RUN_02_T0_AT_AFTER,
			Runs.RUN_02_T0_AT_AFTER,
			"pull = true true",
			Runs.RUN_03_T0_AT_AFTER,
			"false ",
			"pid = true true",
			Runs.RUN_03_T0_AT_AFTER,
			"true true",
			"@t0 at after MLX download freshness check",
			"true true",
			"lexit0 = true ",
			"ok = true ",
			"@t0 at after MLX download freshness check",
			"true ",
			"@t0 at after MLX download freshness check",
			"true ",
			"@t0 at after MLX download freshness check",
			"true ",
			"fire1 = true true",
			Runs.RUN_01_PROGRESS_TRUE,
			"timer arm 0.5",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"icon reset",
			"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
			"window complete true | Model B",
			"cache invalidated",
			"server start Model B",
			"download=free tail=free armed=",
			"pull true",
			"true ",
			"log warn: A model download is already running — ignoring the request for 'Model B'.",
			"window focus",
			"cancelled busy",
			"download=free tail=free armed=",
		},
	},
	{
		name = "pull pid lexit0 t0 progress",
		case = { plan={lifecycle=true}, ops="pull pid lexit0 t0 progress", faults={} },
		expected = {
			"pull = true true",
			"pid = true true",
			"lexit0 = true true",
			"t0 = true true",
			Runs.RUN_01_PROGRESS_TRUE,
			"timer arm 3",
			"timer arm 30",
			"timer arm 0.5",
			"download=free tail=free armed=0.5 3 30",
			"pull true",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer arm 3",
			"timer arm 30",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			Runs.RUN_04_OPEN_TMP_HS,
			Runs.RUN_04_OPEN_TMP_HS,
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer arm 3",
			"log warn: A model download is already running — ignoring the request for 'Model B'.",
			"window focus",
			"cancelled busy",
			"download=free tail=free armed=3 30",
		},
	},
}

helpers.describe("MLX download under late deliveries", function()
	Sequences.describe(CASES)
end)
