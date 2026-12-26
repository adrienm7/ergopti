--- tests/unit/ai/ui/menu/models/mutation_mlx_download/stories/test_edges_reattached.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download At Edge States
--- DESCRIPTION:
--- The same, for a download taken back after a reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.downloads.mlx_download_edge_runs")
local Sequences = require("tests.support.ai.models_mutation.downloads.mlx_download_sequences")

local CASES = {
	{
		name = "reattach fire1 | raise at open /tmp/hs_mlx_dl_4321.log.exit r #2; @rpause at after MLX reattached exit-file probe open #2",
		case = { plan={reattach=true}, ops="reattach fire1", faults={{"open /tmp/hs_mlx_dl_4321.log.exit r",2,"raise"},{"after MLX reattached exit-file probe open",2,"@rpause"}} },
		expected = {
			"reattach = true true",
			"@rpause at after MLX reattached exit-file probe open",
			"true ",
			"fire1 = true true",
			Runs.RUN_01_LOG_START_REATTACHING,
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"log error: Callback 'MLX reattached exit-file probe open' raised.",
			"log error: MLX reattached exit-file probe raised: injected fault.",
			"download=free tail=tail armed=",
			"resume true",
			"pull true",
			"timer arm 3",
			"timer arm 0",
			"log warn: A model download is already running — ignoring the request for 'Model B'.",
			"window focus",
			"cancelled busy",
			"download=free tail=reattached armed=0 3",
		},
	},
	{
		name = "reattach stops ok cancel",
		case = { plan={reattach=true}, ops="reattach stops ok cancel", faults={} },
		expected = {
			"reattach = true true",
			"stops = true ",
			"ok = true ",
			"cancel = true true",
			Runs.RUN_01_LOG_START_REATTACHING,
			"timer cancel 3",
			"task terminate tail",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"icon reset",
			"notify <mlx.download_cancelled> | <mlx.download_cancelled_body Model B> | warning",
			"window complete false | Model B",
			"terminal false | user_cancelled",
			"timer arm 0.25",
			"download=free tail=reattached armed=0.25",
			"resume true",
			"pull true",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"open /tmp/hs_mlx_dl_4321.py w",
			"open /tmp/hs_mlx_dl_4321.sh w",
			"exec chmod +x /tmp/hs_mlx_dl_4321.sh",
			"open /tmp/hs_mlx_active_download.json.candidate w",
			"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
			"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
			"icon 📥 0%",
			"task new MLX detached download launcher | /tmp/hs_mlx_dl_4321.sh",
			"task start launcher | MLX detached download launcher",
			"download=launcher tail=free armed=",
		},
	},
	{
		name = "reattachnopid | @rpause at after MLX reattached freshness check #1",
		case = { plan={reattach=true}, ops="reattachnopid", faults={{"after MLX reattached freshness check",1,"@rpause"}} },
		expected = {
			"@rpause at after MLX reattached freshness check",
			"true ",
			"reattachnopid = true ",
			"download=free tail=reattached armed=",
			"resume true",
			"pull true",
			"log warn: A model download is already running — ignoring the request for 'Model B'.",
			"window focus",
			"cancelled busy",
			"download=free tail=reattached armed=",
		},
	},
}

helpers.describe("MLX reattached download at edge states", function()
	Sequences.describe(CASES)
end)
