--- tests/unit/core/timing/test_owned_timer_late_notices.lua

--- ==============================================================================
--- MODULE: Owned Timer Late Notices
--- DESCRIPTION:
--- A native layer can notify a settlement before its timer has stopped, or again
--- after a cancellation already answered. The first must not lose the delivery,
--- the second must not run anything.
--- ==============================================================================

local helpers = require("tests.helpers")
local Slots = require("core.timing.engine.owned_timer_slots")

--- One owner's slots over a scheduler whose notices the test sends by hand.
--- @return table timers
--- @return table native { handle, deliver, observers }
local function new_owner()
	local native = { observers = {} }
	local scheduler = {
		after = function(_, deliver)
			native.handle, native.deliver = { timer = "native" }, deliver
			return native.handle, true
		end,
		cancel = function() return true end,
		onSettled = function(_, observer)
			native.observers[#native.observers + 1] = observer
			return true
		end,
	}
	local silent = function() end
	return Slots.new({ scheduler = scheduler, logger = { error = silent, debug = silent }, log = "tests.slots" }), native
end

helpers.describe("owned timer slots, late notices (owned-timer-slots)", function()
	helpers.it("delivers once at the real stop when the first notice came too early", function()
		local timers, native = new_owner()
		local calls = 0
		helpers.assert_eq(timers.arm("hide", 1, function() calls = calls + 1 end, "Hide"), true)
		native.deliver()
		native.observers[1]()
		helpers.assert_eq(calls, 0, "the native timer still runs")
		helpers.assert_eq(#native.observers, 2, "the settlement is observed again")
		native.handle.timer = nil
		native.observers[2]()
		helpers.assert_eq(calls, 1)
		helpers.assert_nil(timers.slots.hide)
	end)

	helpers.it("runs nothing at a notice that follows an acknowledged cancellation", function()
		local timers, native = new_owner()
		local fired, continued = 0, 0
		timers.arm("hide", 1, function() fired = fired + 1 end, "Hide")
		timers.when_settled("hide", function() continued = continued + 1 end)
		helpers.assert_eq(timers.cancel("hide", "Hide"), true)
		local before = { fired, continued }
		native.handle.timer = nil
		native.observers[1]()
		helpers.assert_eq({ fired, continued }, before)
		helpers.assert_nil(timers.slots.hide)
	end)
end)
