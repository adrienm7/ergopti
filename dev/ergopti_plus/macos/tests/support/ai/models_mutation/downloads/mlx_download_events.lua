--- tests/support/ai/models_mutation/downloads/mlx_download_events.lua

--- ==============================================================================
--- MODULE: MLX Download Named Events
--- DESCRIPTION:
--- The runs of journaled effects several tests expect, under the name of what
--- they mean. An expected journal nests them between its own events.
--- ==============================================================================

local M = {}

--- Both scripts are written and the launcher is executable.
M.SCRIPTS_WRITTEN = {
	"open /tmp/hs_mlx_dl_4321.py w",
	"open /tmp/hs_mlx_dl_4321.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4321.sh",
}
--- The session file is replaced whole.
M.SESSION_PUBLISHED = {
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
}
--- The PID joins the published session.
M.PID_RECORDED = { "open /tmp/hs_mlx_active_download.json r", M.SESSION_PUBLISHED }
--- The session is read again, then removed.
M.SESSION_REMOVED = {
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
}
--- The window opens on the first download, whose launcher starts.
M.LAUNCHER_STARTED = {
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,"
		.. "on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_4321.log'}",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4321.sh",
	"task start launcher | MLX detached download launcher",
}
--- The same steps for the second download of a run.
M.SECOND_LAUNCH = {
	"open /tmp/hs_mlx_dl_4322.py w",
	"open /tmp/hs_mlx_dl_4322.sh w",
	"exec chmod +x /tmp/hs_mlx_dl_4322.sh",
	M.SESSION_PUBLISHED,
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,"
		.. "on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_4322.log'}",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_4322.sh",
	"task start launcher | MLX detached download launcher",
}
--- The log tail starts.
M.TAIL_STARTED = {
	"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX download log tail",
}
--- The exit poll and the stall check are armed.
M.MONITOR_ARMED = { "timer arm 3", "timer arm 30" }
--- The exit poll and the stall check are stopped.
M.MONITOR_STOPPED = { "timer cancel 3", "timer cancel 30" }
--- The detached process receives TERM, unless its exit file exists.
M.PROCESS_SIGNALLED = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
}
--- The process is signaled, and its cleanup is checked again later.
M.PROCESS_CLEANUP = { M.PROCESS_SIGNALLED, "timer arm 0.25" }
--- The exit file cannot be opened.
M.PROBE_REFUSED = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"log error: MLX reattached exit-file probe was refused: Permission denied.",
}
--- The user reads that their cancellation is done.
M.CANCEL_NOTICE = {
	"icon reset",
	"notify <mlx.download_cancelled> | <mlx.download_cancelled_body Model B> | warning",
	"window complete false | Model B",
}
--- The exit code is read, then its file is removed.
M.EXIT_CODE_READ = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"remove /tmp/hs_mlx_dl_4321.log.exit",
}
--- The user reads that the model is installed.
M.INSTALLED_NOTICE = {
	"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
	"window complete true | Model B",
}
--- The installed model is handed to its server.
M.SERVER_STARTED = { "cache invalidated", "server start Model B" }
--- The user reads that a reattached download failed.
M.REATTACHED_FAILURE_NOTICE = {
	"icon reset",
	"window complete false | Model B",
	"notify <mlx.download_failed> | <mlx.download_failed_body %s> | error",
}
--- A reattached download starts its presentation.
M.REATTACHING = {
	"log start: Reattaching download UI for 'Model B' (PID 4242)…",
	"icon 📥 …",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
}
--- A finished reattached download gives back its exit file and its session.
M.REATTACHED_CLEANED = {
	"remove /tmp/hs_mlx_dl_4321.log.exit",
	"remove unchanged /tmp/hs_mlx_active_download.json",
}

return M
