--- tests/support/ai/models_mutation/mlx_download_sequence_runs.lua

--- ==============================================================================
--- MODULE: MLX Download Sequence Runs
--- DESCRIPTION:
--- The stretches of effects several event sequences go through identically, so an
--- expected story states each of them once.
--- ==============================================================================

local M = {}

M.RUN_01_DOWNLOAD_FREE_TAIL = {
	"download=free tail=tail armed=3",
	"resume true",
	"pull true",
	"timer arm 0.5",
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
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"log warn: A model download is already running — ignoring the request for 'Model B'.",
}

M.RUN_02_PULL_TRUE_TRUE = {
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

M.RUN_03_REQUIREMENT_ADOPT_MLX = {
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

M.RUN_04_OPEN_TMP_HS = {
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

M.RUN_05_LOG_START_REATTACHING = {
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

M.RUN_06_REQUIREMENT_SETTLE = {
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

M.RUN_07_RESUME_TRUE = {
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

M.RUN_08_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.py w",
	"open /tmp/hs_mlx_dl_4321.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4321.sh",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4321.sh",
	"task start launcher | MLX detached download launcher",
	"log error: MLX download launcher failed (exit=0, step=pid_not_reported, cause=exit, pid=missing, sentinel in final output=no): no output.",
	"icon reset",
	"window complete false | Model B",
}

M.RUN_09_TIMER_ARM_0 = {
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
}

M.RUN_10_PULL_TRUE = {
	"pull true",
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

M.RUN_11_REMOVE_UNCHANGED_TMP = {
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
}

M.RUN_12_PROGRESS_AT_BEFORE = {
	"@progress at before MLX download freshness check",
	"false ",
	"@progress at before MLX download freshness check",
	"false ",
	"@progress at before MLX download freshness check",
	"false ",
	"@progress at before MLX download freshness check",
	"false ",
	"@progress at before MLX download freshness check",
	"false ",
}

M.RUN_13_OPEN_TMP_HS = {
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

M.RUN_14_LOG_START_REATTACHING = {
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
}

M.RUN_15_OPEN_TMP_HS = {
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

M.RUN_16_OPEN_TMP_HS = {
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

M.RUN_17_TRUE = {
	"true ",
	"@progress at before MLX download freshness check",
	"true ",
	"@progress at before MLX download freshness check",
	"true ",
	"@progress at before MLX download freshness check",
	"true ",
	"@progress at before MLX download freshness check",
	"true ",
}

M.RUN_18_OPEN_TMP_HS = {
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

M.RUN_19_TRUE = {
	"true ",
	"@again at is_current",
	"true ",
	"@again at is_current",
	"true ",
	"@again at is_current",
	"true ",
	"@again at is_current",
	"true ",
}

M.RUN_20_LOG_START_REATTACHING = {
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

M.RUN_21_REATTACH_TRUE_TRUE = {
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

M.RUN_22_RESUME_TRUE_TRUE = {
	"resume = true true",
	"log start: Reattaching download UI for 'Model B' (PID 4242)…",
	"icon 📥 …",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"exec kill -0 4242 2>/dev/null",
	"timer arm 3",
	"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX reattached download log tail",
}

M.RUN_23_PROGRESS_AT_BEFORE = {
	"@progress at before MLX download freshness check",
	"false ",
	"@progress at before MLX download freshness check",
	"false ",
	"@progress at before MLX download freshness check",
	"false ",
	"@progress at before MLX download freshness check",
}

M.RUN_24_LOG_ERROR_MLX = {
	"log error: MLX download launcher failed (exit=15, step=unknown, cause=exit, pid=missing, sentinel in final output=no): no output.",
	"icon reset",
	"window complete false | Model B",
	"notify <mlx.launcher_failed> | <mlx.launcher_failed_body 15> | error",
	"icon reset",
	"cancelled launcher_failed",
	"open /tmp/hs_mlx_active_download.json r",
}

M.RUN_25_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"remove /tmp/hs_mlx_dl_4321.log.exit",
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
	"icon reset",
	"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
}

M.RUN_26_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"timer arm 30",
}

return M
