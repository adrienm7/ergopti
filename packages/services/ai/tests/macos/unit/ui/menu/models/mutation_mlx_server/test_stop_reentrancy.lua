--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_stop_reentrancy.lua

--- ==============================================================================
--- MODULE: MLX Server Stop Reentrancy
--- DESCRIPTION:
--- Collaborators that act inside a stop: a canceled caller whose server ends at
--- once, and a requirement registry that raises while it is told of the end.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

helpers.describe("MLX stop requested while its server ends", function()
	F.it("answers refused and tells the caller why, once", function(world)
		local server = F.launch_ready(world, "Model-A")
		world.obj.stop_server_if_needed(nil, { on_cancel = function()
			world.note("first canceled")
			server.complete(15)
		end })
		local accepted = world.obj.stop_server_if_needed(function() world.note("second settled") end, {
			on_cancel = function(reason) world.note("second canceled " .. reason) end,
		})
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "terminate server", "first canceled", "listener proof", "reset",
			"second canceled cleanup_refused" })
		helpers.assert_nil(world.obj._server_transition_intent, "no stop stays pending on an ended server")
	end)
end)

helpers.describe("MLX requirement pause with a registry that raises", function()
	F.it("logs the failed release and still releases the other request", function(world)
		local current = true
		--- Starts or joins Model-A for one requirement caller.
		local function request_for(name)
			local lifecycle = F.requirement(world, name)
			local ready, cancelled = world.caller(name)
			world.obj.start_server("Model-A", ready, cancelled,
				{ _requirement_lifecycle = lifecycle, is_current = function() return current end })
			return lifecycle.requests[1], lifecycle
		end
		local broken, broken_registry = request_for("broken")
		broken_registry.settle = function() error("registry down") end
		local other = request_for("other")
		world.probes[1].complete(1, "")
		current = false
		world.forget()
		world.terminate_server = function(task) task.complete(15) return true end
		helpers.assert_eq(broken.pause_join(), true)
		helpers.assert_eq(broken.settled, true)
		helpers.assert_eq(other.settled, true)
		F.expect_log(world, "error Callback 'MLX server transition settlement' raised")
		F.expect_log(world, "error MLX server 'requirements_pause' settlement continuation was refused.")
	end)
end)
