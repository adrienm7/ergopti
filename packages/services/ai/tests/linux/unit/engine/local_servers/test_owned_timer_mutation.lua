--- tests/unit/ai/engine/local_servers/test_owned_timer_mutation.lua

--- ==============================================================================
--- MODULE: Owned Timer Delivery Tests
--- DESCRIPTION:
--- Proves that only the native deadline delivers the callback, and that a
--- delivery that succeeds reports no observer fault.
--- ==============================================================================

local helpers = require("tests.helpers")

local Timer = helpers.load_module("ai.engine.local_servers.owned_timer")
package.loaded["ai.engine.local_servers.owned_timer"] = nil

--- A native table and arm port that keep the deadline and close callbacks.
local function world()
	local w = { calls = 0 }
	local handle = {}
	local native = {
		new_timer = function() return handle end,
		timer_stop = function() return 0 end,
		is_closing = function() return false end,
		close = function(_, done) w.done = done end,
		hrtime = function() return 0 end,
	}
	local arm = { start = function(_, _, _, _, callback) w.fire = callback; return 0 end }
	w.op = Timer.new(native, arm).after(10, function() w.calls = w.calls + 1 end)
	return w
end

helpers.describe("Owned timer: delivery", function()
	helpers.it("owned-timer: arming delivers nothing before the native deadline", function()
		local w = world()
		helpers.assert_eq(w.calls, 0)
		helpers.assert_nil(w.done, "the handle stays armed")
		w.fire()
		helpers.assert_eq(w.calls, 1)
	end)

	helpers.it("owned-timer: a delivery and its close observer report no fault", function()
		local w = world()
		local closed = 0
		w.op:on_settled(function() closed = closed + 1 end)
		w.fire()
		w.done()
		helpers.assert_eq(closed, 1)
		helpers.assert_nil(w.op.observer_error)
		helpers.assert_nil(w.op.cleanup_error)
	end)
end)
