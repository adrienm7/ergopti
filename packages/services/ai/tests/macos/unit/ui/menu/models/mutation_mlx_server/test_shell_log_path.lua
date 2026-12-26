--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_shell_log_path.lua

--- ==============================================================================
--- MODULE: MLX Launcher Log Path
--- DESCRIPTION:
--- The logs folder is chosen by the user. A path holding a space or a quote must
--- still receive the server output, and no other file may appear.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shell = require("tests.support.ai.models_mutation.server.mlx_server_shell")
local Launcher = require("tests.support.ai.models_mutation.server.mlx_server_launcher")

helpers.describe("MLX launcher log path", function()
	helpers.it("appends the server output to a log folder holding a space and a quote", function()
		Launcher.launch({
			python = "echo served",
			log_name = "my 'logs'/today.log",
			prepare = function(root)
				Shell.shell("/bin/mkdir -p " .. Shell.quote(root .. "/my 'logs'"))
			end,
		}, function(root, run)
			helpers.assert_eq(run.status, 0)
			helpers.assert_eq(Shell.read(root .. "/my 'logs'/today.log"), "12:34:56 [MLX-SERVER] served\n")
		end)
	end)
end)
