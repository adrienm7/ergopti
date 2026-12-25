--- tests/unit/ai/engine/mlx/discovery/test_discovery_public_surface.lua

--- ==============================================================================
--- MODULE: MLX discovery — state before wiring and log channel
--- DESCRIPTION:
--- Pins what the module publishes before its address is injected, and that every
--- line of a whole cycle lands on the channel the MLX log file is fed from.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

helpers.describe("MLX discovery public surface", function()
	helpers.it("publishes no route and no identifier before init", function()
		World.discovery(function()
			package.loaded["ai.engine.api.mlx_discovery"] = nil
			local fresh = require("ai.engine.api.mlx_discovery")
			helpers.assert_nil(fresh.get_completions_endpoint())
			helpers.assert_nil(fresh.get_chat_endpoint())
			helpers.assert_nil(fresh.get_server_model_id())
			helpers.assert_nil(fresh.get_model_hf_path())
			helpers.assert_eq(fresh.is_discovered(), false)
			helpers.assert_eq(fresh.is_active(), false)
		end)
	end)

	helpers.it("logs a whole cycle on the MLX channel", function()
		World.discovery(function(world, discovery)
			World.complete_discovery(world, discovery)
			helpers.assert_true(#world.lines >= 5, "a cycle must be traceable")
			for _, line in ipairs(world.lines) do
				helpers.assert_eq(line.channel, "llm.api_mlx", line.text)
			end
		end)
	end)

	helpers.it("refuses an active-model file whose identity is missing", function()
		World.discovery(function(world, discovery)
			world.publish_model("model")
			world.model_file.identity = nil
			helpers.assert_nil(discovery.read_active_model_arg())
			helpers.assert_eq(world.model_file.reads, 0)
		end)
	end)

	helpers.it("answers false, not nothing, for the states a caller compares", function()
		World.discovery(function(world, discovery)
			World.complete_discovery(world, discovery)
			discovery.mark_undiscovered()
			helpers.assert_eq({ discovery.is_discovered() }, { false })
			helpers.assert_eq({ discovery.is_active() }, { false })
			helpers.assert_eq({ discovery.onSettled(nil) }, { false })
		end)
	end)
end)
