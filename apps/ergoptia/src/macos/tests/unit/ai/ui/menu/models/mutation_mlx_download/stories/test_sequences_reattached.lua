--- tests/unit/ai/ui/menu/models/mutation_mlx_download/stories/test_sequences_reattached.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download Event Sequences
--- DESCRIPTION:
--- The same, for a download taken back after a reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.downloads.mlx_download_sequence_runs")
local Sequences = require("tests.support.ai.models_mutation.downloads.mlx_download_sequences")

local CASES = {
	{
		name = "reattach rpause | @fire2 at after MLX download freshness check #1",
		case = { plan={reattach=true,window=false}, ops="reattach rpause", faults={{"after MLX download freshness check",1,"@fire2"}} },
		expected = {
			"reattach = true true",
			"rpause = true true",
			"log start: Reattaching download UI for 'Model B' (PID 4242)…",
			"icon 📥 …",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"exec kill -0 4242 2>/dev/null",
			"timer arm 3",
			"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"task start tail | MLX reattached download log tail",
			"log success: Reattached download tail for 'Model B'.",
			"download=free tail=tail armed=3",
			"resume true",
			"pull true",
			"true true",
			"timer arm 3",
			"timer arm 0",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"log warn: A model download is already running — ignoring the request for 'Model B'.",
			"cancelled busy",
			"download=free tail=reattached armed=3",
		},
	},
	{
		name = "reattach cancel | @cancel at after MLX download cleanup timer acquisition",
		case = { plan={reattach=true}, ops="reattach cancel", faults={{"after MLX download cleanup timer acquisition",nil,"@cancel"}} },
		expected = {
			"reattach = true true",
			"@cancel at after MLX download cleanup timer acquisition",
			"true ",
			"cancel = true true",
			Runs.RUN_11_LOG_START_REATTACHING,
			"timer cancel 3",
			"task terminate tail",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"icon reset",
			"notify <mlx.download_cancelled> | <mlx.download_cancelled_body Model B> | warning",
			"window complete false | Model B",
			"terminal false | user_cancelled",
			"download=free tail=tail armed=0.25",
			"resume true",
			"pull true",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer cancel 0.25",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			Runs.RUN_09_OPEN_TMP_HS,
		},
	},
	{
		name = "reattach ko",
		case = { plan={reattach=true}, ops="reattach ko", faults={} },
		expected = {
			"reattach = true true",
			"ko = true ",
			Runs.RUN_11_LOG_START_REATTACHING,
			"download=free tail=tail armed=3",
			"resume true",
			"pull true",
			"timer arm 0.5",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer cancel 0.5",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"icon reset",
			"window complete false | Model B",
			"notify <mlx.download_failed> | <mlx.download_failed_body %s> | error",
			"terminal false | process_failed",
			"log info: Reattach: download finished (exit=1).",
			Runs.RUN_09_OPEN_TMP_HS,
		},
	},
	{
		name = "reattach ok t15 fire2 | false at timer cancel 3",
		case = { plan={reattach=true}, ops="reattach ok t15 fire2", faults={{"timer cancel 3",nil,"false"}} },
		expected = {
			"reattach = true true",
			"ok = true ",
			"t15 = true true",
			"fire2 = true true",
			Runs.RUN_11_LOG_START_REATTACHING,
			"timer arm 0.5",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer cancel 3",
			"timer observe 3",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"timer cancel 3",
			"icon reset",
			"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
			"window complete true | Model B",
			"terminal true",
			"log info: Reattach: download finished (exit=0).",
			"download=free tail=reattached armed=3",
			Runs.RUN_06_RESUME_TRUE,
		},
	},
	{
		name = "reattach | false at exec kill -0 4242 2>/dev/null",
		case = { plan={reattach=true}, ops="reattach", faults={{"exec kill -0 4242 2>/dev/null",nil,"false"}} },
		expected = {
			"reattach = true ",
			"log start: Reattaching download UI for 'Model B' (PID 4242)…",
			"icon 📥 …",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"exec kill -0 4242 2>/dev/null",
			"icon reset",
			"notify <mlx.download_interrupted> | <mlx.download_interrupted_body Model B> | error",
			"terminal false | process_missing",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"download=free tail=free armed=",
			Runs.RUN_06_RESUME_TRUE,
		},
	},
}

helpers.describe("MLX reattached download event sequences", function()
	Sequences.describe(CASES)
end)
