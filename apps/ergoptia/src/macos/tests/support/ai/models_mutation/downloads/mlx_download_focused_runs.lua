--- tests/support/ai/models_mutation/downloads/mlx_download_focused_runs.lua

--- ==============================================================================
--- MODULE: MLX Download Guarded Step Runs
--- DESCRIPTION:
--- The stretches of effects several event sequences go through identically, so an
--- expected story states each of them once.
--- ==============================================================================

local M = {}

--- The effects of one launcher start, from its script to its native task.
--- @param id number Number of the download whose files are written.
--- @return table lines
local function launched(id)
	local stem = "/tmp/hs_mlx_dl_" .. id
	return {
		"open " .. stem .. ".py w",
		"open " .. stem .. ".sh w",
		"exec chmod +x " .. stem .. ".sh",
		"open /tmp/hs_mlx_active_download.json.candidate w",
		"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
		"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_resolve=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -",
		"icon 📥 0%",
		"task new MLX detached download launcher | " .. stem .. ".sh",
		"task start launcher | MLX detached download launcher",
	}
end

--- Joins lines and blocks of lines into one run.
--- @param ... string|table
--- @return table run
local function run(...)
	local lines = {}
	for _, item in ipairs({ ... }) do
		if type(item) == "table" then
			for _, line in ipairs(item) do lines[#lines + 1] = line end
		else
			lines[#lines + 1] = item
		end
	end
	return lines
end

M.RUN_01_OPEN_TMP_HS = run(
	launched(4322),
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
	launched(4323),
	"download=launcher tail=free armed="
)

M.RUN_02_REQUIREMENT_ADOPT_MLX = run(
	"requirement adopt MLX requirement download",
	launched(4321),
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
	"icon 📥 50%"
)

M.RUN_03_OPEN_TMP_HS = run(
	{ table.unpack(launched(4321), 2) },
	"open /tmp/hs_mlx_active_download.json r",
	"open /tmp/hs_mlx_active_download.json.candidate w",
	"rename /tmp/hs_mlx_active_download.json.candidate -> /tmp/hs_mlx_active_download.json",
	"log info: MLX download PID arrived with the launcher's final output; adopted.",
	"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
	"task start tail | MLX download log tail"
)

M.RUN_04_REQUIREMENT_ADOPT_MLX = run(
	"requirement adopt MLX requirement download",
	launched(4322),
	"download=launcher tail=free armed="
)

M.RUN_05_OPEN_TMP_HS = run(
	launched(4321)
)

M.RUN_06_TASK_TERMINATE_TAIL = run(
	"task terminate tail",
	"icon reset",
	"open /tmp/hs_mlx_dl_4321.log.exit r",
	"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
	"timer arm 0.25",
	"timer arm 0.05",
	"open /tmp/hs_mlx_dl_4321.log.exit r"
)

return M
