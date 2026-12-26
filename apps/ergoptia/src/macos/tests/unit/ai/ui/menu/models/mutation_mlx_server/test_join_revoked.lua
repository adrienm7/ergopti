--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_join_revoked.lua

--- ==============================================================================
--- MODULE: MLX Join After a Refused Stop
--- DESCRIPTION:
--- A pause revokes the readiness probe of a starting server. When the server
--- then refuses to stop, nothing probes it any more: a new caller must get an
--- answer instead of waiting on that startup.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

helpers.describe("MLX start over an unprobed startup", function()
	F.it("answers a new caller instead of queueing it behind a revoked probe", function(world)
		local current = true
		local lifecycle = F.requirement(world, "req")
		local ready, cancelled = world.caller("req")
		world.obj.start_server("Model-A", ready, cancelled,
			{ _requirement_lifecycle = lifecycle, is_current = function() return current end })
		current = false
		world.terminate_server = false
		lifecycle.requests[1].pause_join()
		world.forget()
		local late_ready, late_cancelled = world.caller("late")
		world.obj.start_server("Model-A", late_ready, late_cancelled)
		local answered = false
		for _, event in ipairs(world.trace) do
			if event:match("^late cancelled ") then answered = true end
		end
		helpers.assert_eq(answered, true, table.concat(world.trace, ", "))
		helpers.assert_eq(#(world.obj._server_waiters or {}), 0)
	end)
end)
