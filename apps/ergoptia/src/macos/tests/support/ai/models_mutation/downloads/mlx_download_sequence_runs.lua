--- tests/support/ai/models_mutation/downloads/mlx_download_sequence_runs.lua

--- ==============================================================================
--- MODULE: MLX Download Sequence Runs
--- DESCRIPTION:
--- The stretches of effects several event sequences go through identically, so an
--- expected story states each of them once.
--- ==============================================================================

local M = {}

M.RUN_01_PID_TRUE_TRUE = {
	"pid = true true",
	"lexit0 = true true",
	"ok = true ",
	"fire1 = true true",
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
	"timer arm 3",
	"timer arm 30",
	"timer cancel 3",
	"timer cancel 30",
	"task terminate tail",
	"icon reset",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
	"timer arm 0.05",
}

M.RUN_02_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4322.py w",
	"open /tmp/hs_mlx_dl_4322.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4322.sh",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4322.sh",
	"task start launcher | MLX detached download launcher",
	"log error: MLX download launcher failed (exit=15, step=unknown, cause=exit, pid=missing, sentinel in final output=no): no output.",
	"icon reset",
	"window complete false | Model B",
	"notify <mlx.launcher_failed> | <mlx.launcher_failed_body 15> | error",
	"icon reset",
	"cancelled launcher_failed",
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
	"requirement settle",
	"requirement adopt MLX requirement download",
	"open /tmp/hs_mlx_dl_4323.py w",
	"open /tmp/hs_mlx_dl_4323.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4323.sh",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4323.sh",
	"task start launcher | MLX detached download launcher",
	"download=launcher tail=free armed=",
}

M.RUN_03_PULL_TRUE_TRUE = {
	"pull = true true",
	"pid = true true",
	"lexit0 = true true",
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
	"timer arm 3",
	"timer arm 30",
	"download=free tail=tail armed=3 30",
}

M.RUN_04_REQUIREMENT_ADOPT_MLX = {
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
	"timer arm 3",
	"timer arm 30",
}

M.RUN_05_REQUIREMENT_SETTLE = {
	"requirement settle",
	"requirement adopt MLX requirement download",
	"open /tmp/hs_mlx_dl_4322.py w",
	"open /tmp/hs_mlx_dl_4322.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4322.sh",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4322.sh",
	"task start launcher | MLX detached download launcher",
	"download=launcher tail=free armed=",
}

M.RUN_06_RESUME_TRUE = {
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
}

M.RUN_07_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4322.py w",
	"open /tmp/hs_mlx_dl_4322.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4322.sh",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4322.sh",
	"task start launcher | MLX detached download launcher",
	"download=launcher tail=free armed=",
}

M.RUN_08_REQUIREMENT_ADOPT_MLX = {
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
}

M.RUN_09_OPEN_TMP_HS = {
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
}

M.RUN_10_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4322.py w",
	"open /tmp/hs_mlx_dl_4322.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4322.sh",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4322.sh",
	"task start launcher | MLX detached download launcher",
}

M.RUN_11_LOG_START_REATTACHING = {
	"log start: Reattaching download UI for 'Model B' (PID 4242)…",
	"icon 📥 …",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"exec kill -0 4242 2>/dev/null",
	"timer arm 3",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
	"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX reattached download log tail",
	"log success: Reattached download tail for 'Model B'.",
}

M.RUN_12_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
	"icon reset",
	"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
	"window complete true | Model B",
	"cache invalidated",
	"server start Model B",
}

M.RUN_13_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
}

return M
