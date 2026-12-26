--- tests/unit/ai/ui/menu/models/mutation_mlx_download/stories/test_starts.lua

--- ==============================================================================
--- MODULE: MLX Download Under Refusals
--- DESCRIPTION:
--- A start or a construction refused while a retry or a chunk arrives: each story is what the user ended up with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.downloads.mlx_download_start_runs")
local Sequences = require("tests.support.ai.models_mutation.downloads.mlx_download_sequences")

local CASES = {
	{
		name = "pull pid lexit0 | nil at task new MLX download log tail | /usr/bin/tail | -F -n +1 /t #1; @retry at before MLX download tail construction transaction #1",
		case = { plan={lifecycle=true}, ops="pull pid lexit0", faults={{"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",1,"nil"},{"before MLX download tail construction transaction",1,"@retry"}} },
		expected = {
			"pull = true true",
			"pid = true true",
			"@retry at before MLX download tail construction transaction",
			"true true",
			Runs.RUN_05_LEXIT0_TRUE,
			"icon reset",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"timer arm 0.05",
			"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"download=free tail=free armed=0.05 0.25",
			Runs.RUN_01_PULL_TRUE,
		},
	},
	{
		name = "pull pid lexit0 | @progress at task start tail | MLX download log tail #1; @retry at before MLX download progress icon",
		case = { plan={lifecycle=true}, ops="pull pid lexit0", faults={{"task start tail | MLX download log tail",1,"@progress"},{"before MLX download progress icon",nil,"@retry"}} },
		expected = {
			"pull = true true",
			"pid = true true",
			"@progress at task start tail | MLX download log tail",
			"true true",
			"@retry at before MLX download progress icon",
			Runs.RUN_04_TRUE_TRUE,
			"task terminate tail",
			"icon reset",
			"open /tmp/hs_mlx_dl_4321.log.exit r",
			"signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'",
			"timer arm 0.25",
			"timer arm 0.05",
			"icon 📥 50%",
			"download=free tail=tail armed=0.05 0.25",
			Runs.RUN_01_PULL_TRUE,
		},
	},
	{
		name = "pull pid lexit0 | @progress at task start tail | MLX download log tail #1; @t0 at before MLX download progress icon",
		case = { plan={lifecycle=true}, ops="pull pid lexit0", faults={{"task start tail | MLX download log tail",1,"@progress"},{"before MLX download progress icon",nil,"@t0"}} },
		expected = {
			"pull = true true",
			"pid = true true",
			"@progress at task start tail | MLX download log tail",
			"true true",
			"@t0 at before MLX download progress icon",
			Runs.RUN_04_TRUE_TRUE,
			"timer arm 0.5",
			"icon 📥 50%",
			"timer cancel 0.5",
			"icon reset",
			"cancelled tail_stream_refused",
			Runs.RUN_03_OPEN_TMP_HS,
		},
	},
	{
		name = "pull pid lexit0 | false at task start tail | MLX download log tail #1; false at running tail",
		case = { plan={lifecycle=true}, ops="pull pid lexit0", faults={{"task start tail | MLX download log tail",1,"false"},{"running tail",nil,"false"}} },
		expected = {
			"pull = true true",
			"pid = true true",
			Runs.RUN_05_LEXIT0_TRUE,
			"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
			"task start tail | MLX download log tail",
			"task terminate tail",
			"icon reset",
			"cancelled tail_task_start_refused",
			Runs.RUN_03_OPEN_TMP_HS,
		},
	},
	{
		name = "pull | nil at task new MLX detached download launcher | /tmp/hs_mlx_dl_432 #1; @retry at before MLX detached launcher construction transaction #1",
		case = { plan={lifecycle=true}, ops="pull", faults={{"task new MLX detached download launcher | /tmp/hs_mlx_dl_4321.sh",1,"nil"},{"before MLX detached launcher construction transaction",1,"@retry"}} },
		expected = {
			"@retry at before MLX detached launcher construction transaction",
			Runs.RUN_06_TRUE_TRUE,
			"icon reset",
			"timer arm 0.05",
			"task new MLX detached download launcher | /tmp/hs_mlx_dl_4321.sh",
			"download=free tail=free armed=0.05",
			Runs.RUN_02_PULL_TRUE,
		},
	},
	{
		name = "pull | @junk at task start launcher | MLX detached download launcher #1; @retry at before MLX buffered launcher stream",
		case = { plan={lifecycle=true}, ops="pull", faults={{"task start launcher | MLX detached download launcher",1,"@junk"},{"before MLX buffered launcher stream",nil,"@retry"}} },
		expected = {
			"@junk at task start launcher | MLX detached download launcher",
			"true true",
			"@retry at before MLX buffered launcher stream",
			Runs.RUN_06_TRUE_TRUE,
			"task new MLX detached download launcher | /tmp/hs_mlx_dl_4321.sh",
			"task start launcher | MLX detached download launcher",
			"task terminate launcher",
			"icon reset",
			"timer arm 0.05",
			"download=launcher tail=free armed=0.05",
			Runs.RUN_02_PULL_TRUE,
		},
	},
}

helpers.describe("MLX download under refusals", function()
	Sequences.describe(CASES)
end)
