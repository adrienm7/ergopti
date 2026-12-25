--- tests/unit/ai/ui/menu/download/test_reattached_outcome.lua

--- ==============================================================================
--- MODULE: Outcome of a Reattached MLX Download
--- DESCRIPTION:
--- A download found again after a reload tells its observer a reason only when it
--- failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_fixture = require("tests.support.ai.mlx_download_fixture").with_fixture

--- Reattaches a download that already ended with an exit code.
--- @param exit_code integer
--- @return table answer { success, reason }
local function reattach(exit_code)
	local answers = {}
	with_fixture({ pid_alive = true }, function(fixture)
		local log = "/tmp/hs_mlx_dl_reattach.log"
		fixture.controls.files["/tmp/hs_mlx_active_download.json"] = '{"model":"B","log_path":"' .. log
			.. '","exit_path":"' .. log .. '.exit","script_path":"/tmp/hs_mlx_dl_reattach.py","repo":"org/model","pid":4242}'
		fixture.controls.exit_code = exit_code
		fixture.obj.reattach_download({ model = "B", log_path = log, exit_path = log .. ".exit",
			script_path = "/tmp/hs_mlx_dl_reattach.py", pid = 4242, repo = "org/model" }, {
			on_terminal = function(...) answers[#answers + 1] = { success = (...), reason = select(2, ...) } end,
		})
	end)
	helpers.assert_eq(#answers, 1)
	return answers[1]
end

helpers.describe("reattached MLX download: what its observer is told", function()
	helpers.it("gives no reason for a finished download (lua-success-errors)", function()
		helpers.assert_eq(reattach(0), { success = true })
	end)

	helpers.it("names the failure of a download that ended badly (lua-success-errors)", function()
		helpers.assert_eq(reattach(1), { success = false, reason = "process_failed" })
	end)
end)
