--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_retry_at_settlement.lua

--- ==============================================================================
--- MODULE: MLX Server Settlement Edges
--- DESCRIPTION:
--- What a stop settlement and a process exit still owe: the refused probe signal
--- is sent again, a refused verdict withdraws nothing twice, a CUDA line is the
--- diagnosis, and a probe answering during its refused start proves nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

helpers.describe("MLX server settlement edges", function()
	F.it("signals a probe again when its first signal was refused", function(world)
		local wanted = true
		local lifecycle = F.requirement(world, "req")
		F.launch(world, "Model-A", { is_current = function() return wanted end,
			_requirement_lifecycle = lifecycle })
		local request = lifecycle.requests[1]
		wanted = false
		world.terminate_probe = false
		helpers.assert_eq(request.pause_join(), false)
		helpers.assert_eq(world.probes[1].terminate_calls, 1)
		world.servers[1].complete(15)
		helpers.assert_eq(world.probes[1].terminate_calls, 2)
	end)

	F.it("withdraws nothing from a stop whose settlement answered false", function(world)
		world.port = "5678"
		local accepted = world.obj.stop_server_if_needed(function()
			world.note("stopped")
			return false
		end, { on_cancel = function(reason) world.note("withdrawn " .. tostring(reason)) end })
		helpers.assert_eq(accepted, false)
		F.expect_trace(world, { "listener proof", "reset", "stopped" })
	end)

	F.it("diagnoses a crash by its CUDA line", function(world)
		local server = F.launch(world, "Model-A")
		server.stream("loading\nCUDA out of memory\ndone", "")
		server.complete(1)
		F.expect_log(world, "error MLX server for model ‘Model-A’ crashed (code 1): CUDA out of memory")
	end)

	F.it("proves nothing from a probe whose start was refused", function(world)
		world.start_probe = false
		world.running_answer = function(task)
			if task.kind == "probe" then task.complete(0, "served") end
			return false
		end
		world.on_decode = function() return { data = { { id = "Org/Model-A" } } } end
		F.launch(world, "Model-A")
		for _, event in ipairs(world.trace) do
			helpers.assert_true(event:find("Model-A ready", 1, true) == nil, "no caller is told ready")
		end
	end)

	F.it("accepts a stop taken over by a request that also ended the server", function(world)
		local server = F.launch(world, "Model-A")
		local settled = {}
		world.obj.stop_server_if_needed(function() settled[#settled + 1] = "first" end, {
			on_cancel = function()
				world.obj.stop_server_if_needed(function() settled[#settled + 1] = "nested" end)
				server.complete(15)
			end,
		})
		local accepted = world.obj.stop_server_if_needed(function() settled[#settled + 1] = "third" end)
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(settled, { "nested" })
	end)
end)
