--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_boundary_answers.lua

--- ==============================================================================
--- MODULE: MLX Server Boundary Answers
--- DESCRIPTION:
--- Answers that arrive at the wrong time or without their handle: output printed
--- while the exit of a ready server is reported, and a retry timer that claims to
--- be armed but hands nothing over.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")
local TIMER_MODULE = "core.events.timer_scheduler"

helpers.describe("MLX server output during its exit report", function()
	F.it("is refused and starts no crash recovery", function(world)
		local server = F.launch_ready(world, "Model-A")
		local answer
		world.on_log = function(_, text)
			if text ~= "MLX server process exited with code 0." then return end
			answer = server.stream("ImportError: late line", "")
		end
		server.complete(0)
		helpers.assert_eq(answer, false)
		F.expect_log(world, "debug MLX server: ImportError: late line", 0)
		helpers.assert_eq(#world.load_failures, 0, "an ended server is not reported as a failed load")
		F.expect_no_error(world)
	end)
end)

helpers.describe("MLX readiness retry without a timer handle", function()
	F.it("stops the server and releases the caller", function(world)
		local server = F.launch(world, "Model-A")
		package.loaded[TIMER_MODULE].after = function() return nil, true end
		world.forget()
		world.probes[1].complete(1, "")
		F.expect_trace(world, { "Model-A canceled server_start_failed", "terminate server" })
		helpers.assert_eq(server.terminate_calls, 1)
		F.expect_log(world, "error MLX readiness retry timer was not committed.")
	end)
end)
