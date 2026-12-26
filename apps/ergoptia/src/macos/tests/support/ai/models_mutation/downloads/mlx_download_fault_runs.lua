--- tests/support/ai/models_mutation/downloads/mlx_download_fault_runs.lua

--- ==============================================================================
--- MODULE: MLX Download Fault Runs
--- DESCRIPTION:
--- The stretches of effects several fault outcomes go through identically, so an
--- expected table states each of them once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Faults = require("tests.support.ai.models_mutation.downloads.mlx_download_faults")

local M = {}

M.RUN_01_OPEN_TMP_HS = {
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
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 0.25",
}

M.RUN_02_REQUIREMENT_ADOPT_MLX = {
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
	"timer arm 0.25",
	"timer arm 0.05",
	"timer arm 0.05",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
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
	"open /tmp/hs_mlx_active_download.json r",
}

M.RUN_03_CANCEL_TRUE = {
	"@cancel true ",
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
}

M.RUN_04_LOG_START_REATTACHING = {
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
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"remove unchanged /tmp/hs_mlx_active_download.json",
}

M.RUN_05_RESUME_TRUE = {
	"resume true",
	"log start: Reattaching download UI for 'Model B' (PID 4242)…",
	"icon 📥 …",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"exec kill -0 4242 2>/dev/null",
	"timer arm 3",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
	"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX reattached download log tail",
	"log success: Reattached download tail for 'Model B'.",
	"icon 📥 50%",
	"window update 50 | 500000000 | 1000000000 | __BYTES__:500000000",
	"__FILECOUNT__:2",
	" | 2",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"timer arm 3",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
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
	"task terminate launcher",
	"icon reset",
	"window complete false | Model B",
	"notify <mlx.launcher_failed> | <mlx.launcher_failed_body -1> | error",
	"task terminate launcher",
	"icon reset",
}

M.RUN_07_STALE_TRUE = {
	"@stale true ",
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
	"task terminate launcher",
	"icon reset",
	"timer arm 0.05",
	"open /tmp/hs_mlx_active_download.json r",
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
	"timer arm 3",
	"timer arm 0",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
}

M.RUN_10_RESUME_TRUE = {
	"resume true",
	"log start: Reattaching download UI for 'Model B' (PID 4242)…",
	"icon 📥 …",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"exec kill -0 4242 2>/dev/null",
	"timer arm 3",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
	"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX reattached download log tail",
	"log success: Reattached download tail for 'Model B'.",
	"icon 📥 50%",
}

M.RUN_11_REMOVE_TMP_HS = {
	"remove /tmp/hs_mlx_dl_4322.log.exit",
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
	"icon reset",
	"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
	"window complete true | Model B",
	"cache invalidated",
	"server start Model B",
	"success ok",
	"requirement settle",
	"download=free tail=free armed=",
}

M.RUN_12_OPEN_TMP_HS = {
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
	"download=free tail=reattached armed=0.25",
}

M.RUN_13_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4322.log",
	"task start tail | MLX download log tail",
	"timer arm 3",
	"timer arm 30",
	"open /tmp/hs_mlx_dl_4322.log.exit r",
	"timer cancel 30",
	"task terminate tail",
	"open /tmp/hs_mlx_dl_4322.log.exit r",
}

M.RUN_14_REQUIREMENT_ADOPT_MLX = {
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

M.RUN_15_RESUME_TRUE = {
	"resume true",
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

M.RUN_17_OPEN_TMP_HS = {
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"open /tmp/hs_mlx_active_download.json r",
	"remove /tmp/hs_mlx_active_download.json",
	"requirement settle",
	"download=free tail=free armed=",
}

M.RUN_18_REMOVE_TMP_HS = {
	"remove /tmp/hs_mlx_dl_4321.log.exit",
	"remove unchanged /tmp/hs_mlx_active_download.json",
	"icon reset",
	"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
	"window complete true | Model B",
	"terminal true",
	"log info: Reattach: download finished (exit=0).",
}

M.RUN_19_TASK_TERMINATE_TAIL = {
	"task terminate tail",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
}

--- Joins the items of one expected outcome: a line, or a run of lines.
--- @param items table
--- @return string text
function M.join(items)
	local lines = {}
	for _, item in ipairs(items) do
		if type(item) == "table" then
			for _, line in ipairs(item) do lines[#lines + 1] = line end
		else
			lines[#lines + 1] = item
		end
	end
	return table.concat(lines, "\n")
end

--- Declares one group of fault cases: each runs and compares every effect.
--- @param title string Group title.
--- @param plan table World plan every case of the group uses.
--- @param cases table List of { scenario, mark, fault, expected }.
function M.describe(title, plan, cases)
	helpers.describe(title, function()
		for _, case in ipairs(cases) do
			helpers.it(case.scenario .. ": " .. case.fault .. " at " .. case.mark, function()
				local summary = Faults.run(plan, case.scenario, case.mark, case.fault)
				helpers.assert_eq(table.concat(summary, "\n"), M.join(case.expected))
			end)
		end
	end)
end

return M
