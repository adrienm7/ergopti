--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_fault_outcomes.lua

--- ==============================================================================
--- MODULE: MLX Download Fault Outcomes
--- DESCRIPTION:
--- What the user and the caller end up with when a cancel, a PAUSE, a caller
--- that left or a failed probe lands on one precise step of a download.
--- ==============================================================================

local helpers = require("tests.helpers")
local Faults = require("tests.support.ai.models_mutation.mlx_download_faults")
--- The opening every such case shares.
local STARTED = {
	"requirement adopt MLX requirement download",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
	"icon 📥 0%",
	"task new MLX detached download launcher | /tmp/hs_mlx_dl_432",
	"task start launcher | MLX detached download launcher",
	"task new MLX download log tail | /usr/bin/tail | -F -n +1 /t",
	"task start tail | MLX download log tail",
	"timer arm 3",
}
--- The opening every such case shares.
local REATTACHED = {
	"resume true",
	"icon 📥 …",
	"timer arm 3",
	"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_43",
	"task new MLX reattached download log tail | /usr/bin/tail | ",
	"task start tail | MLX reattached download log tail",
	"icon 📥 50%",
	"timer arm 3",
}

local CASES = {
	{
		scenario = "retried", mark = "timer arm 0.25#1", fault = "cancel",
		opening = STARTED,
		answered = { "@cancel true " },
		then_ = {
			"timer arm 30",
			"task terminate tail",
			"icon reset",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"cancelled user_cancelled",
			"task terminate tail",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"log error: MLX download 'cleanup' timer acquisition was refused.",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "fails", mark = "timer arm 3#1", fault = "stale",
		opening = STARTED,
		answered = { "@stale true " },
		then_ = {
			"task terminate tail",
			"cancelled stale",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"remove /tmp/hs_mlx_active_download.json",
			"requirement settle",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "reattached", mark = "open /tmp/hs_mlx_dl_4321.log.exit r#4", fault = "raise",
		opening = REATTACHED,
		answered = {},
		then_ = {
			"log error: Callback 'MLX reattached exit-file probe' raised.",
			"task terminate tail",
			"remove /tmp/hs_mlx_dl_4321.log.exit",
			"timer arm 0.25",
			"icon reset",
			"window complete false | Model B",
			"notify <mlx.download_failed> | <mlx.download_failed_body %s> | error",
			"terminal false | exit_file_read_failed",
			"remove unchanged /tmp/hs_mlx_active_download.json",
			"download=free tail=free armed=",
		},
	},
	{
		scenario = "reattached", mark = "icon 📥 50%#1", fault = "pause",
		opening = REATTACHED,
		answered = { "@pause true " },
		then_ = {
			"timer arm 0",
			"download=free tail=reattached armed=0 3",
		},
	},
	{
		scenario = "retried", mark = "icon reset#1", fault = "cancel",
		opening = STARTED,
		answered = { "@cancel true " },
		then_ = {
			"timer arm 30",
			"task terminate tail",
			"icon reset",
			"cancelled user_cancelled",
			"task terminate tail",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"remove /tmp/hs_mlx_active_download.json",
			"requirement settle",
			"log error: MLX download session open was refused: /tmp/hs_mlx_active_download.json: No such file or directory.",
			"timer arm 0.25",
			"log error: MLX download 'cleanup' timer acquisition was refused.",
			"download=free tail=free armed=",
		},
	},
}

--- Joins the fault's own answer, the shared opening and the rest.
local function expected(case)
	local lines = {}
	for _, part in ipairs({ case.answered, case.opening, case.then_ }) do
		for _, line in ipairs(part) do lines[#lines + 1] = line end
	end
	return table.concat(lines, "\n")
end

--- Picks the world a scenario needs.
local function plan(scenario)
	if scenario == "reattached" then return { reattach = true } end
	return { lifecycle = true }
end

helpers.describe("MLX download outcomes under a fault", function()
	for _, case in ipairs(CASES) do
		helpers.it(case.scenario .. ": " .. case.fault .. " at " .. case.mark, function()
			local summary = Faults.run(plan(case.scenario), case.scenario, case.mark, case.fault)
			helpers.assert_eq(table.concat(summary, "\n"), expected(case))
		end)
	end
end)
