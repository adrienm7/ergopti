--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_fault_outcomes.lua

--- ==============================================================================
--- MODULE: MLX Download Fault Outcomes
--- DESCRIPTION:
--- What the user and the caller end up with when a cancel, a PAUSE, a retry, a
--- departed caller or a failing effect lands on one precise step of a download.
--- ==============================================================================

local helpers = require("tests.helpers")
local Faults = require("tests.support.ai.models_mutation.mlx_download_faults")
local Runs = require("tests.support.ai.models_mutation.mlx_download_fault_runs")

local PLAN = { lifecycle = true }

local CASES = {
	{
		scenario = "retried", mark = "timer arm 0.25#1", fault = "cancel",
		expected = {
			Runs.RUN_03_CANCEL_TRUE,
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"cancelled user_cancelled",
			"task terminate tail",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"log error: MLX download 'cleanup' timer acquisition was refused.",
			"timer cancel 0.25",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "fails", mark = "timer arm 3#1", fault = "stale",
		expected = {
			Runs.RUN_07_STALE_TRUE,
			"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"task start tail | MLX download log tail",
			"timer arm 3",
			"timer cancel 3",
			"task terminate tail",
			"cancelled stale",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"requirement settle",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "retried", mark = "icon reset#1", fault = "cancel",
		expected = {
			Runs.RUN_03_CANCEL_TRUE,
			"cancelled user_cancelled",
			Runs.RUN_19_TASK_TERMINATE_TAIL,
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"requirement settle",
			"open /tmp/hs_mlx_active_download.json r",
			"log error: MLX download session open was refused: /tmp/hs_mlx_active_download.json: No such file or directory.",
			"timer arm 0.25",
			"log error: MLX download 'cleanup' timer acquisition was refused.",
			"timer cancel 0.25",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "not_started", mark = "icon reset#2", fault = "finish",
		expected = {
			"@finish true ",
			Runs.RUN_06_REQUIREMENT_ADOPT_MLX,
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"requirement settle",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "retried", mark = "exec chmod +x /tmp/hs_mlx_dl_4322.sh#1", fault = "retry",
		expected = {
			"@retry true ",
			Runs.RUN_02_REQUIREMENT_ADOPT_MLX,
			Runs.RUN_13_OPEN_TMP_HS,
			Runs.RUN_11_REMOVE_TMP_HS,
		},
	},
	{
		scenario = "retried", mark = "open /tmp/hs_mlx_dl_4322.log.exit r#2", fault = "finish",
		expected = {
			"@finish true ",
			Runs.RUN_02_REQUIREMENT_ADOPT_MLX,
			Runs.RUN_13_OPEN_TMP_HS,
			"timer arm 0.5",
			Runs.RUN_11_REMOVE_TMP_HS,
		},
	},
	{
		scenario = "fails", mark = "open /tmp/hs_mlx_active_download.json r#1", fault = "finish",
		expected = {
			"@finish true ",
			Runs.RUN_14_REQUIREMENT_ADOPT_MLX,
			"open /tmp/hs_mlx_active_download.json r",
			"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"task start tail | MLX download log tail",
			"timer arm 3",
			"timer arm 30",
			"timer arm 0.5",
			"open /tmp/hs_mlx_active_download.json.candidate w",
			"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"timer cancel 0.5",
			"timer cancel 30",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"icon reset",
			"window complete false | Model B | nil",
			"notify <mlx.download_failed> | <mlx.download_failed_body %s> | error",
			"cancelled process_failed",
			"requirement settle",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "late_report", mark = "task start tail | MLX download log tail#1", fault = "stale",
		expected = {
			Runs.RUN_07_STALE_TRUE,
			"log info: MLX download PID arrived with the launcher's final output; adopted.",
			"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"task start tail | MLX download log tail",
			"task terminate tail",
			"cancelled stale",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"cancelled stale",
			"timer cancel 0.25",
			"task terminate tail",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"cancelled stale",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"requirement settle",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "restarted_early", mark = "icon reset#1", fault = "chunk",
		expected = {
			"@chunk true ",
			Runs.RUN_08_REQUIREMENT_ADOPT_MLX,
			"open /tmp/hs_mlx_active_download.json.candidate w",
			"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
			"timer cancel 0.05",
			"cancelled stale",
			"task terminate launcher",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"timer cancel 0.25",
			Runs.RUN_17_OPEN_TMP_HS,
		},
	},
	{
		scenario = "restarted_early", mark = "open /tmp/hs_mlx_active_download.json r#1", fault = "false",
		expected = {
			Runs.RUN_08_REQUIREMENT_ADOPT_MLX,
			"log error: MLX download session open was refused: false.",
			"timer arm 0.25",
			"timer arm 0.05",
			"timer cancel 0.05",
			"timer cancel 0.25",
			"cancelled user_cancelled",
			Runs.RUN_17_OPEN_TMP_HS,
		},
	},
	{
		scenario = "launcher_fails", mark = "notify <mlx.launcher_failed> | <mlx.launcher_failed_body 9> | error#1", fault = "retry",
		expected = {
			"@retry true true",
			Runs.RUN_14_REQUIREMENT_ADOPT_MLX,
			"log error: MLX download launcher failed (exit=9, step=unknown, cause=exit, pid=missing, sentinel in final output=no): out | err.",
			"icon reset",
			"window complete false | Model B",
			"notify <mlx.launcher_failed> | <mlx.launcher_failed_body 9> | error",
			"icon reset",
			"timer arm 0.05",
			"timer cancel 0.05",
			"cancelled stale",
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"requirement settle",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "not_started", mark = "icon reset#1", fault = "chunk",
		expected = {
			"@chunk true ",
			Runs.RUN_06_REQUIREMENT_ADOPT_MLX,
			"cancelled launcher_start_refused",
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"requirement settle",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "not_started", mark = "notify <mlx.launcher_failed> | <mlx.launcher_failed_body -1> | error#1", fault = "retry",
		expected = {
			"@retry true true",
			Runs.RUN_06_REQUIREMENT_ADOPT_MLX,
			"timer arm 0.05",
			"timer cancel 0.05",
			"cancelled stale",
			"task terminate launcher",
			"open /tmp/hs_mlx_active_download.json r",
			"remove /tmp/hs_mlx_active_download.json",
			"requirement settle",
			"download=free tail=free armed=",
		},
	},
}

helpers.describe("MLX download outcomes under a fault", function()
	for _, case in ipairs(CASES) do
		helpers.it(case.scenario .. ": " .. case.fault .. " at " .. case.mark, function()
			local summary = Faults.run(PLAN, case.scenario, case.mark, case.fault)
			helpers.assert_eq(table.concat(summary, "\n"), Runs.join(case.expected))
		end)
	end
end)
