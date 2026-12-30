--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_released_owners.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Released Owners
--- DESCRIPTION:
--- Proves that an idle deadline leaves the prediction tooltip once it is over, that
--- a watcher set a nested frame replaced is never taken for the live one, and that
--- a new chain starts from no timing of the previous one.
---
--- WHY:
--- A tooltip published over a half-started set stays when its window closes, and a
--- timing kept from the previous request reads as the speed of the new one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local with_owner = Scenarios.with_callbacks
local with_shown = Scenarios.with_shown
local show = Scenarios.show

helpers.describe("prediction tooltip: a deadline that is over", function()
	helpers.it("is not stopped again once an endless frame released it", function()
		with_shown(function(owner, world)
			owner.set_timeout(0)
			show(owner)
			helpers.assert_eq(owner.hide(), true)
			helpers.assert_eq(world.timers[1].stops, 1)
		end)
	end)

	helpers.it("is not stopped by the hide it fired", function()
		with_shown(function(owner, world)
			world.timers[1]:fire()
			helpers.assert_eq({ owner.is_visible(), world.timers[1].stops }, { false, 0 })
		end)
	end)

	helpers.it("is stopped once when it was refused", function()
		with_owner(function(owner, world)
			world.on_timer = function(timer) timer.live = false; return timer end
			helpers.assert_eq(show(owner), false)
			helpers.assert_eq({ #world.timers, world.timers[1].stops }, { 1, 1 })
		end)
	end)
end)

helpers.describe("prediction tooltip: a watcher set not wholly started", function()
	helpers.it("is refused when a tap that has no start says it is enabled", function()
		for index = 1, 3 do
			with_owner(function(owner, world)
				world.on_tap = function(tap, count)
					if count == index then tap.start, tap.enabled = nil, true end
					return tap
				end
				helpers.assert_eq(show(owner), false)
				helpers.assert_eq({ owner.is_visible(), #world.listening() }, { false, 0 })
			end)
		end
	end)

	helpers.it("is started afresh by a frame drawn in the middle, and the outer one ends", function()
		for _, hook in ipairs({ { "on_tap", 2 }, { "on_tap", 3 }, { "on_context", 1 }, { "on_context", 2 } }) do
			with_owner(function(owner, world)
				local inner
				local taps_before
				world[hook[1]] = function(watcher, count)
					if count == hook[2] and not inner then
						taps_before = #world.taps
						inner = {}
						inner = { show(owner), #world.taps - taps_before, #world.listening() }
					end
					return watcher
				end
				helpers.assert_eq(show(owner), false)
				helpers.assert_eq(inner, { true, 3, 3 })
				helpers.assert_eq({ #world.listening(), owner.is_visible(), world.renderer.shown }, { 0, false, {} })
				for _, watcher in ipairs(world.contexts) do helpers.assert_eq(watcher.running, false) end
			end)
		end
	end)
end)

helpers.describe("prediction tooltip: a new chain", function()
	helpers.it("shows no first word of the previous one when the user moves before its answer", function()
		with_shown(function(owner, world)
			owner.set_chain_start(990)
			show(owner)
			helpers.assert_contains(Scenarios.text_of(world.drawn.info_st), "10.00 s")
			owner.set_chain_start(1000)
			helpers.assert_eq(owner.navigate(1), true)
			helpers.assert_eq(Scenarios.text_of(world.drawn.info_st), "Model")
		end)
	end)

	helpers.it("ends at its own end when nothing of it was drawn", function()
		with_shown(function(owner, world)
			owner.set_chain_start(990)
			show(owner)
			world.epoch = 1005
			owner.set_chain_start(1000)
			owner.mark_chain_complete()
			helpers.assert_contains(Scenarios.text_of(world.partial[2]), "5.00 s — 5.00 s")
		end)
	end)
end)

helpers.describe("prediction tooltip: its reports", function()
	helpers.it("tells a callback that raises from one that refuses", function()
		with_shown(function(owner, world)
			owner.set_cancel_callback(function() error("engine", 0) end)
			world.timers[1]:fire()
			local raised = world.logged("error")[1]
			helpers.assert_contains(raised.message, "failed")
			helpers.assert_contains(raised[2], "engine")
		end)
	end)

	helpers.it("names no caller for a hide that started its own coroutine", function()
		with_shown(function(owner, world)
			helpers.assert_eq(coroutine.wrap(owner.hide)(), true)
			local callers = {}
			for _, record in ipairs(world.logs) do
				if record.level == "debug" and record.n == 2 then callers[#callers + 1] = record[2] end
			end
			helpers.assert_eq(callers, { "?" })
		end)
	end)
end)

return true
