--- tests/support/ai/models_mutation/downloads/mlx_download_chained_runs.lua

--- ==============================================================================
--- MODULE: MLX Download Chained Fault Runs
--- DESCRIPTION:
--- The stretches of effects several event sequences go through identically, so an
--- expected story states each of them once.
--- ==============================================================================

local M = {}

M.RUN_01_REQUIREMENT_ADOPT_MLX = {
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
	"window update 50 | 500000000 | 1000000000 | __BYTES__:500000000",
	"__FILECOUNT__:2",
	" | 2",
	"icon 📥 50%",
}

M.RUN_02_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"log warn: A model download is already running — ignoring the request for 'Model B'.",
	"window focus",
	"cancelled busy",
	"download=free tail=reattached armed=",
}

M.RUN_03_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4322.log.exit r",
	"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4322.py'",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4322.log.exit r",
	"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4322.py'",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4322.log.exit r",
	"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4322.py'",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4322.log.exit r",
	"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4322.py'",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4322.log.exit r",
	"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4322.py'",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4322.log.exit r",
	"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4322.py'",
	"timer arm 0.25",
}

M.RUN_04_DOWNLOAD_FREE_TAIL = {
	"download=free tail=free armed=",
	"pull true",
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

M.RUN_05_REQUIREMENT_ADOPT_MLX = {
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
}

M.RUN_06_REQUIREMENT_ADOPT_MLX = {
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
	"download=launcher tail=free armed=",
}

M.RUN_07_REQUIREMENT_ADOPT_MLX = {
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

M.RUN_08_REQUIREMENT_SETTLE = {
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
}

M.RUN_09_LOG_START_REATTACHING = {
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

M.RUN_10_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
}

M.RUN_11_REATTACH_TRUE_TRUE = {
	"reattach = true true",
	"log start: Reattaching download UI for 'Model B' (PID 4242)…",
	"icon 📥 …",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"exec kill -0 4242 2>/dev/null",
	"timer arm 3",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
	"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX reattached download log tail",
}

M.RUN_12_OPEN_TMP_HS = {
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

M.RUN_13_TASK_TERMINATE_TAIL = {
	"task terminate tail",
	"icon reset",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
	"timer arm 0.05",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
}

M.RUN_14_REQUIREMENT_SETTLE = {
	"requirement settle",
	"open /tmp/hs_mlx_active_download.json r",
	"log error: MLX download session open was refused: /tmp/hs_mlx_active_download.json: No such file or directory.",
	"timer arm 0.25",
	"log error: MLX download 'cleanup' timer acquisition was refused.",
	"timer cancel 0.25",
}

M.RUN_15_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
}

return M
