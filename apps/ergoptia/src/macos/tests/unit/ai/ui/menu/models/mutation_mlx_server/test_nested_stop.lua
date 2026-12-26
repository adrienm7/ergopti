--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_nested_stop.lua

--- ==============================================================================
--- MODULE: MLX Nested Server Stop
--- DESCRIPTION:
--- A superseded stop may ask for another stop from its cancellation callback.
--- The newest request owns the transition: every caller hears from it, either
--- settled or cancelled.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

helpers.describe("MLX stop requested while another one is superseded", function()
	F.it("keeps the nested request and cancels the one it replaced", function(world)
		local server = F.launch_ready(world, "Model-A")
		--- Records the settlement of one stop request.
		local function settled(name)
			return function() world.note(name .. " settled") end
		end
		--- Records the cancellation of one stop request.
		local function cancelled(name)
			return function(reason) world.note(name .. " cancelled " .. reason) end
		end
		world.obj.stop_server_if_needed(settled("first"), { on_cancel = function()
			world.note("first cancelled")
			world.obj.stop_server_if_needed(settled("nested"), { on_cancel = cancelled("nested") })
		end })
		helpers.assert_eq(world.obj.stop_server_if_needed(settled("second"),
			{ on_cancel = cancelled("second") }), true)
		server.complete(15)
		F.expect_trace(world, { "terminate server", "first cancelled", "second cancelled superseded",
			"listener proof", "reset", "nested settled" })
	end)
end)
