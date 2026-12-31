--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_restart_claims.lua

--- ==============================================================================
--- MODULE: Engine Offers, The Keys A Restart Claims
--- DESCRIPTION:
--- The keys of the tooltip are claimed for the engine that was really built: a
--- restart that failed claims none for the previous one, and a tooltip that was
--- a proxy when the engine was built is not trusted later.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")

helpers.describe("engine offers: the keys a restart claims", function()
	helpers.it("claims the keys of a plain restart, and none once a restart failed", function()
		World.with_engine(nil, function(world)
			helpers.assert_eq(world.engine.init(world.options), nil)
			helpers.assert_eq(type(world.engine.capture_collision_inventory()), "table")
			package.loaded["ai.engine.settings.profiles"].init = function() return false end
			helpers.assert_eq(world.engine.init(world.options), false)
			helpers.assert_nil(world.engine.capture_collision_inventory())
		end)
	end)

	helpers.it("claims none for a tooltip that was a proxy when the engine was built", function()
		World.with_engine(nil, function(world)
			setmetatable(world.overlay, {})
			world.engine.init(world.options)
			setmetatable(world.overlay, nil)
			helpers.assert_nil(world.engine.capture_collision_inventory())
			world.engine.init(world.options)
			helpers.assert_eq(type(world.engine.capture_collision_inventory()), "table", "the same tooltip, now plain")
		end)
	end)
end)
