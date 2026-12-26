--- tests/support/ai/models_mutation/downloads/mlx_download_misbehaving_more_runs.lua

--- ==============================================================================
--- MODULE: MLX Download Misbehaving Scheduler Runs, Continued
--- DESCRIPTION:
--- The stretches of effects several event sequences go through identically, so an
--- expected story states each of them once.
--- ==============================================================================

local M = {}

M.RUN_12_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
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

M.RUN_13_OPEN_TMP_HS = {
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
	"log info: MLX download PID arrived with the launcher's final output; adopted.",
	"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX download log tail",
}

M.RUN_14_REQUIREMENT_SETTLE = {
	"requirement settle",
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

M.RUN_15_LOG_START_REATTACHING = {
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
}

M.RUN_16_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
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

M.RUN_17_DOWNLOAD_FREE_TAIL = {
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
}

M.RUN_18_OPEN_TMP_HS = {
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

M.RUN_19_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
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

M.RUN_20_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
	"timer arm 0.05",
	"open /tmp/hs_mlx_dl_4322.py w",
	"open /tmp/hs_mlx_dl_4322.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4322.sh",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4322.sh",
}

M.RUN_21_PULL_TRUE = {
	"pull true",
	"true ",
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

M.RUN_22_LOG_START_REATTACHING = {
	"log start: Reattaching download UI for 'Model B' (PID 4242)…",
	"icon 📥 …",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"exec kill -0 4242 2>/dev/null",
	"timer arm 3",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
	"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX reattached download log tail",
	"log success: Reattached download tail for 'Model B'.",
	"timer arm 0.5",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
}

M.RUN_23_OPEN_TMP_HS = {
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

M.RUN_24_OPEN_TMP_HS = {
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
}

M.RUN_25_OPEN_TMP_HS = {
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

M.RUN_26_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal KILL pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
}

M.RUN_27_FIRE1_TRUE_TRUE = {
	"fire1 = true true",
	"log start: Reattaching download UI for 'Model B' (PID 4242)…",
	"icon 📥 …",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"exec kill -0 4242 2>/dev/null",
	"timer arm 3",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
	"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX reattached download log tail",
}

M.RUN_28_TASK_TERMINATE_TAIL = {
	"task terminate tail",
	"icon reset",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
	"timer arm 0.05",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
}

M.RUN_29_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
	"timer cancel 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
}

M.RUN_30_TIMER_ARM_30 = {
	"timer arm 30",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
}

M.RUN_31_LOG_ERROR_MLX = {
	"log error: MLX download 'cleanup' timer acquisition was refused.",
	"timer cancel 0.25",
	"download=free tail=free armed=",
	"pull true",
	"cancelled stale",
	"download=free tail=free armed=",
}

M.RUN_32_REMOVE_UNCHANGED_TMP = {
	"remove unchanged /tmp/hs_mlx_active_download.json",
	"icon reset",
	"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
	"window complete true | Model B",
	"terminal true",
	"log info: Reattach: download finished (exit=0).",
}

return M
