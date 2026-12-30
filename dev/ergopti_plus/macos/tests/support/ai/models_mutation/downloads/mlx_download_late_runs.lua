--- tests/support/ai/models_mutation/downloads/mlx_download_late_runs.lua

--- ==============================================================================
--- MODULE: MLX Download Late Delivery Runs
--- DESCRIPTION:
--- The stretches of effects several event sequences go through identically, so an
--- expected story states each of them once.
--- ==============================================================================

local M = {}

M.RUN_01_PROGRESS_TRUE = {
	"progress = true ",
	"requirement adopt MLX requirement download",
	"open /tmp/hs_mlx_dl_4321.py w",
	"open /tmp/hs_mlx_dl_4321.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4321.sh",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4321.sh",
	"task start launcher | MLX detached download launcher",
	"open /tmp/hs_mlx_active_download.json r",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX download log tail",
}

M.RUN_02_T0_AT_AFTER = {
	"@t0 at after MLX download freshness check",
	"false ",
	"@t0 at after MLX download freshness check",
	"false ",
	"@t0 at after MLX download freshness check",
	"false ",
	"@t0 at after MLX download freshness check",
	"false ",
	"@t0 at after MLX download freshness check",
	"false ",
}

M.RUN_03_T0_AT_AFTER = {
	"@t0 at after MLX download freshness check",
	"false ",
	"@t0 at after MLX download freshness check",
	"false ",
	"@t0 at after MLX download freshness check",
	"false ",
	"@t0 at after MLX download freshness check",
}

M.RUN_04_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
}

return M
