--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_requirements_banner.lua

--- ==============================================================================
--- MODULE: MLX Requirement Banner Before Probe
--- DESCRIPTION:
--- The readiness banner can arrive while the HTTP probe still runs. The request
--- of a requirement caller must be released once that probe ends, or the next
--- request is refused and the healthy server terminated.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

helpers.describe("MLX requirement release after the readiness banner", function()
	F.it("releases the request when the revoked probe ends", function(world)
		local lifecycle = F.requirement(world, "req")
		local ready, cancelled = world.caller("req")
		world.obj.start_server("Model-A", ready, cancelled, { _requirement_lifecycle = lifecycle })
		world.servers[1].stream("Uvicorn running on http://127.0.0.1", "")
		world.forget()
		world.probes[1].complete(15, "")
		F.expect_trace(world, { "req settle" })
		F.expect_no_error(world)
	end)
end)
