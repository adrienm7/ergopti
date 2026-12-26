--- tests/unit/ai/ui/menu/models/mutation_mlx_download/stories/test_releases_reattached.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download At Release
--- DESCRIPTION:
--- The same, for a download taken back after a reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sequences = require("tests.support.ai.models_mutation.downloads.mlx_download_sequences")

local CASES = {
	{
		name = "reattach forget ok fire1",
		case = { plan={reattach=true}, ops="reattach forget ok fire1", faults={} },
		expected = {
			"reattach = true true",
			"forget = true ",
			"ok = true ",
			"fire1 = true true",
			"log start: Reattaching download UI for 'Model B' (PID 4242)…",
			"icon 📥 …",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"exec kill -0 4242 2>/dev/null",
			"timer arm 3",
			"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
			"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"task start tail | MLX reattached download log tail",
			"log success: Reattached download tail for 'Model B'.",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"task terminate tail",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"icon reset",
			"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
			"window complete true | Model B",
			"terminal true",
			"log info: Reattach: download finished (exit=0).",
			"download=free tail=free armed=",
			"resume true",
			"pull true",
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
		name = "reattachnopid rpause fire1 progress | @t0 at before MLX reattached tail stream callback #1",
		case = { plan={reattach=true}, ops="reattachnopid rpause fire1 progress", faults={{"before MLX reattached tail stream callback",1,"@t0"}} },
		expected = {
			"reattachnopid = true true",
			"rpause = true true",
			"fire1 = true true",
			"@t0 at before MLX reattached tail stream callback",
			"true true",
			"progress = true true",
			"log start: Reattaching download UI for 'Model B' (PID nil)…",
			"icon 📥 …",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer arm 3",
			"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
			"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"task start tail | MLX reattached download log tail",
			"log success: Reattached download tail for 'Model B'.",
			"download=free tail=reattached armed=",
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
}

helpers.describe("MLX reattached download at release", function()
	Sequences.describe(CASES)
end)
