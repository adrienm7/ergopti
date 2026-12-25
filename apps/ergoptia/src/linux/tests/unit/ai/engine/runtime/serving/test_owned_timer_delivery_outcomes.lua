--- tests/unit/ai/engine/runtime/serving/test_owned_timer_delivery_outcomes.lua

--- ==============================================================================
--- MODULE: Native Bootstrap Timer Delivery
--- DESCRIPTION:
--- A started timer delivers nothing before its native deadline, and a delivery
--- whose callback succeeds records no observer failure.
--- ==============================================================================

local helpers = require("tests.helpers")

local function timer()
	local Timer = helpers.load_module("ai.engine.local_servers.owned_timer")
	local world = { calls = 0 }
	local native = {
		new_timer = function() return {} end,
		timer_stop = function() return 0 end,
		is_closing = function() return false end,
		close = function(_, closed) world.closed = closed end,
		hrtime = function() return 0 end,
	}
	local arm = { start = function(_, _, _, _, fire) world.fire = fire; return 0 end }
	world.op = Timer.new(native, arm).after(10, function() world.calls = world.calls + 1 end)
	return world
end

helpers.describe("Native bootstrap timer delivery", function()
	helpers.it("waits for the native deadline", function()
		local world = timer()
		helpers.assert_eq(world.op.started, true)
		helpers.assert_eq(world.calls, 0)
		world.fire()
		helpers.assert_eq(world.calls, 1)
	end)

	helpers.it("records no failure for a delivery and a settlement that succeed", function()
		local world = timer()
		local settled = 0
		world.op:on_settled(function() settled = settled + 1 end)
		world.fire()
		world.closed()
		helpers.assert_eq(settled, 1)
		helpers.assert_nil(world.op.observer_error)
	end)
end)
