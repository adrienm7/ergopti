--- tests/unit/ai/engine/bridge/test_bridge_draw_window.lua

--- ==============================================================================
--- MODULE: Bridge Draw Window
--- DESCRIPTION:
--- The window between two preview draws, measured exactly, and freed even by a
--- scheduler that reports no settlement: the preview must never stop drawing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_ownership_fixture")

--- Runs one scenario whose provider previews the buffer it is asked about.
local function with_provider(callback)
	Fixture.with_world(function(world)
		world.state.preview_providers = { function(buffer) return "text of " .. buffer end }
		callback(world)
	end)
end

helpers.describe("AI bridge: the window between two draws", function()
	helpers.it("waits exactly what is left of it", function()
		with_provider(function(world)
			world.type("a")
			world.turn()
			world.clock_ms = world.clock_ms + 10
			world.type("ab")
			local delay = world.armed()[1].delay
			helpers.assert_true(math.abs(delay - 0.02) < 1e-6, tostring(delay))
		end)
	end)

	helpers.it("draws again after a timer whose settlement nobody reports", function()
		with_provider(function(world)
			world.scheduler.onSettled = function() return false end
			world.type("a")
			world.turn()
			world.type("ab")
			world.turn()
			helpers.assert_eq(world.count("tooltip.show_stacked"), 2)
		end)
	end)
end)
