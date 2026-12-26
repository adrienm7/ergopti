--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_ready_output.lua

--- ==============================================================================
--- MODULE: MLX Ready Server Output
--- DESCRIPTION:
--- A ready server keeps printing (one access-log line per request) after every
--- caller has been answered. That output must leave the server running: the
--- demand which guards a startup no longer applies once the server is ready.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

helpers.describe("MLX ready server output", function()
	F.it("keeps a ready server running when it logs a request nobody waits for", function(world)
		local server = F.launch_ready(world, "Model-A")
		world.forget()
		helpers.assert_eq(server.stream("127.0.0.1 - - \"GET /v1/models HTTP/1.1\" 200", ""), true)
		helpers.assert_eq(world.obj._server_ready, true)
		F.expect_trace(world, {})
	end)
end)
