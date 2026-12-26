--- tests/unit/ai/ui/menu/models/mutation_mlx_download/stories/test_late_reattached.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download Under Late Deliveries
--- DESCRIPTION:
--- The same, for a download taken back after a reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sequences = require("tests.support.ai.models_mutation.downloads.mlx_download_sequences")

local CASES = {
	{
		name = "stops reattach progress | @cancel at before MLX reattach progress icon",
		case = { plan={reattach=true}, ops="stops reattach progress", faults={{"before MLX reattach progress icon",nil,"@cancel"}} },
		expected = {
			"stops = true ",
			"reattach = true true",
			"@cancel at before MLX reattach progress icon",
			"true true",
			"progress = true true",
			"log start: Reattaching download UI for 'Model B' (PID 4242)…",
			"icon 📥 …",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"exec kill -0 4242 2>/dev/null",
			"timer arm 3",
			"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
			"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"task start tail | MLX reattached download log tail",
			"log success: Reattached download tail for 'Model B'.",
			"timer cancel 3",
			"task terminate tail",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"icon reset",
			"notify <mlx.download_cancelled> | <mlx.download_cancelled_body Model B> | warning",
			"window complete false | Model B",
			"terminal false | user_cancelled",
			"icon 📥 50%",
			"window update 50 | 500000000 | 1000000000 | __BYTES__:500000000",
			"__FILECOUNT__:2",
			" | 2",
			"download=free tail=reattached armed=0.25",
			"resume true",
			"pull true",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"remove unchanged /tmp/hs_mlx_active_download.json",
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
}

helpers.describe("MLX reattached download under late deliveries", function()
	Sequences.describe(CASES)
end)
