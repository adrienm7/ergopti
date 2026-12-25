--- tests/unit/ai/engine/prediction/pipeline/test_progressive_reveal_late_timers.lua

--- ==============================================================================
--- MODULE: Progressive Reveal Late Timers
--- DESCRIPTION:
--- A native timer can still deliver after its turn is over. Such a delivery
--- must neither reveal a result a second time nor cancel a handle the reveal
--- no longer owns, whether the turn succeeded or was refused when armed.
--- ==============================================================================

local helpers = require("tests.helpers")

local REVEAL = "ai.engine.prediction.progressive_reveal"
local SCHEDULER = "core.events.timer_scheduler"

--- Reveals three results over timers the test fires itself.
--- @param committed boolean Whether arming a timer succeeds.
--- @param callback function Receives { sizes, cancelled, fire }.
local function with_reveal(committed, callback)
	helpers.with_stub_scope({ REVEAL, SCHEDULER }, function()
		local world = { sizes = {}, cancelled = {}, fire = {} }
		package.loaded[SCHEDULER] = {
			after = function(_, fn)
				world.fire[#world.fire + 1] = fn
				return { timer = {}, id = #world.fire }, committed
			end,
			cancel = function(handle)
				world.cancelled[#world.cancelled + 1] = handle.id
				return true
			end,
		}
		package.loaded[REVEAL] = nil
		require(REVEAL).deliver({ "one", "two", "three" }, function(values)
			world.sizes[#world.sizes + 1] = #values
		end, 7)
		callback(world)
	end)
end

helpers.describe("a reveal timer delivering late", function()
	helpers.it("reveals nothing twice and leaves the next turn armed", function()
		with_reveal(true, function(world)
			world.fire[1]()
			world.fire[1]()
			helpers.assert_eq(world.sizes, { 1, 2 })
			helpers.assert_eq(world.cancelled, { 1 })
			helpers.assert_eq(#world.fire, 2)
		end)
	end)

	helpers.it("is not cancelled again after the last result", function()
		with_reveal(true, function(world)
			world.fire[1]()
			world.fire[2]()
			world.fire[2]()
			helpers.assert_eq(world.sizes, { 1, 2, 3 })
			helpers.assert_eq(world.cancelled, { 1, 2 })
		end)
	end)

	helpers.it("is not cancelled again once arming it was refused", function()
		with_reveal(false, function(world)
			helpers.assert_eq(world.sizes, { 1, 3 })
			world.fire[1]()
			helpers.assert_eq(world.sizes, { 1, 3 })
			helpers.assert_eq(world.cancelled, { 1 })
		end)
	end)
end)
