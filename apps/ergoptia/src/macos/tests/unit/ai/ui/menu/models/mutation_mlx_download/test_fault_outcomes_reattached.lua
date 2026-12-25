--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_fault_outcomes_reattached.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download Fault Outcomes
--- DESCRIPTION:
--- The same, for a download taken back after a reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local Faults = require("tests.support.ai.models_mutation.mlx_download_faults")
local Runs = require("tests.support.ai.models_mutation.mlx_download_fault_runs")

local PLAN = { reattach = true }

local CASES = {
	{
		scenario = "reattached", mark = "open /tmp/hs_mlx_dl_4321.log.exit r#4", fault = "raise",
		expected = {
			Runs.RUN_05_RESUME_TRUE,
			"log error: Callback 'MLX reattached exit-file probe' raised.",
			"task terminate tail",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"timer arm 0.25",
			"icon reset",
			"window complete false | Model B",
			"notify <mlx.download_failed> | <mlx.download_failed_body %s> | error",
			"terminal false | exit_file_read_failed",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer cancel 0.25",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "reattached", mark = "icon 📥 50%#1", fault = "pause",
		expected = {
			"@pause true ",
			Runs.RUN_10_RESUME_TRUE,
			"timer arm 3",
			"timer arm 0",
			"download=free tail=reattached armed=0 3",
		},
	},
	{
		scenario = "reattached", mark = "remove unchanged /tmp/hs_mlx_active_download.json#1", fault = "raise",
		expected = {
			Runs.RUN_05_RESUME_TRUE,
			"task terminate tail",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"log error: Callback 'MLX download poll timer callback' raised.",
			"download=free tail=reattached armed=",
		},
	},
	{
		scenario = "resumed", mark = "open /tmp/hs_mlx_dl_4321.log.exit r#2", fault = "retry",
		expected = {
			"@retry true true",
			"resume true",
			Runs.RUN_09_LOG_START_REATTACHING,
			"timer cancel 3",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"timer arm 0.25",
			"timer arm 0.25",
			"log error: MLX download 'resume_commit' timer acquisition was refused.",
			"timer cancel 0.25",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			Runs.RUN_16_OPEN_TMP_HS,
			"log error: MLX download launcher failed (exit=15, step=unknown, cause=exit, pid=missing, sentinel in final output=no): no output.",
			"icon reset",
			"window complete false | Model B",
			"notify <mlx.launcher_failed> | <mlx.launcher_failed_body 15> | error",
			"icon reset",
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "reattached", mark = "exec kill -0 4242 2>/dev/null#1", fault = "false",
		expected = {
			"resume true",
			"log start: Reattaching download UI for 'Model B' (PID 4242)…",
			"icon 📥 …",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"exec kill -0 4242 2>/dev/null",
			"icon reset",
			"notify <mlx.download_interrupted> | <mlx.download_interrupted_body Model B> | error",
			"terminal false | process_missing",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "reattached", mark = "icon 📥 50%#1", fault = "finish",
		expected = {
			"@finish true ",
			Runs.RUN_10_RESUME_TRUE,
			"timer arm 0.5",
			"window update 50 | 500000000 | 1000000000 | __BYTES__:500000000",
			"__FILECOUNT__:2",
			" | 2",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer arm 3",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer cancel 0.5",
			Runs.RUN_18_REMOVE_TMP_HS,
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "resumed", mark = "open /tmp/hs_mlx_dl_4321.log.exit r#2", fault = "fire",
		expected = {
			"@fire true true",
			"resume false",
			Runs.RUN_09_LOG_START_REATTACHING,
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			Runs.RUN_18_REMOVE_TMP_HS,
			Runs.RUN_01_OPEN_TMP_HS,
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer arm 0.25",
			Runs.RUN_12_OPEN_TMP_HS,
		},
	},
	{
		scenario = "resumed", mark = "timer arm 3#2", fault = "retry",
		expected = {
			"@retry true true",
			"resume false",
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
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"timer arm 0.25",
			"log error: MLX download 'poll' timer acquisition was refused.",
			"timer cancel 3",
			Runs.RUN_01_OPEN_TMP_HS,
			Runs.RUN_12_OPEN_TMP_HS,
		},
	},
	{
		scenario = "reattached", mark = "open /tmp/hs_mlx_dl_4321.log.exit r#1", fault = "raise",
		expected = {
			"resume true",
			"log start: Reattaching download UI for 'Model B' (PID 4242)…",
			"icon 📥 …",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"log error: Callback 'MLX reattached exit-file probe open' raised.",
			"log error: MLX reattached exit-file probe raised: injected fault.",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"icon reset",
			"notify <mlx.download_cancelled> | <mlx.download_cancelled_body Model B> | warning",
			"terminal false | user_cancelled",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "reattached_failing", mark = "remove unchanged /tmp/hs_mlx_active_download.json#1", fault = "raise",
		expected = {
			Runs.RUN_15_RESUME_TRUE,
			"timer arm 0.5",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer cancel 3",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"log error: Callback 'MLX download tail_done timer callback' raised.",
			"download=free tail=reattached armed=",
		},
	},
	{
		scenario = "ended_by_user", mark = "icon reset#1", fault = "bounce",
		expected = {
			"@bounce true ",
			Runs.RUN_15_RESUME_TRUE,
			"timer cancel 3",
			"task terminate tail",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"icon reset",
			Runs.RUN_19_TASK_TERMINATE_TAIL,
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "restarted", mark = "icon reset#1", fault = "chunk",
		expected = {
			"@chunk true ",
			"resume true",
			Runs.RUN_04_LOG_START_REATTACHING,
			Runs.RUN_16_OPEN_TMP_HS,
			"open /tmp/hs_mlx_active_download.json r",
			"open /tmp/hs_mlx_active_download.json.candidate w",
			"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
			"task terminate launcher",
			"icon reset",
			"timer arm 0.25",
			"notify <mlx.download_cancelled> | <mlx.download_cancelled_body Model B> | warning",
			"window complete false | Model B",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "restarted", mark = "remove unchanged /tmp/hs_mlx_active_download.json#1", fault = "raise",
		expected = {
			"resume false",
			Runs.RUN_04_LOG_START_REATTACHING,
			"log error: Callback 'MLX download cleanup timer callback' raised.",
			"download=free tail=reattached armed=",
		},
	},
}

helpers.describe("MLX reattached download outcomes under a fault", function()
	for _, case in ipairs(CASES) do
		helpers.it(case.scenario .. ": " .. case.fault .. " at " .. case.mark, function()
			local summary = Faults.run(PLAN, case.scenario, case.mark, case.fault)
			helpers.assert_eq(table.concat(summary, "\n"), Runs.join(case.expected))
		end)
	end
end)
