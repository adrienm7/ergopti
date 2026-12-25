--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_deadline.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Context And Deadline
--- DESCRIPTION:
--- Proves that the prediction tooltip ends with its Space, its window or its idle
--- deadline, once, and never through a callback of an older tooltip.
---
--- WHY:
--- A tooltip that disappears without its cancel callback leaves the next Tab
--- typing a text the user no longer sees.
--- ==============================================================================

local helpers = require("tests.helpers")
local Faults = require("tests.support.core.ui.tooltip_native_faults")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local reported = Scenarios.reported
local assert_released = Scenarios.assert_released
local with_shown = Scenarios.with_shown
local with_owner = Scenarios.with_callbacks
local show = Scenarios.show

helpers.describe("prediction tooltip lifecycle: its context", function()
	helpers.it("ends with the Space or the window it was drawn in", function()
		for index, reason in ipairs({ "active Space changed", "focused window closed" }) do
			with_shown(function(owner, world)
				world.contexts[index].fn()
				helpers.assert_eq(world.take(), { "cancel", "hide" })
				helpers.assert_eq(reported(world, reason), true)
				helpers.assert_eq(owner.is_visible(), false)
				world.contexts[index].fn()
				helpers.assert_eq(world.take(), {}, "an ended tooltip ends once")
				show(owner)
				world.take()
				world.contexts[index].fn()
				helpers.assert_eq(world.take(), {}, "an old watcher does not end the next tooltip")
			end)
			with_shown(function(owner, world)
				owner.set_runtime_guard(function() return false end)
				world.contexts[index].fn()
				helpers.assert_eq(world.take(), { "hide" })
			end)
		end
	end)

	helpers.it("keeps a dismissal that raises inside its native callback, and reports it", function()
		with_shown(function(_, world)
			local logger = package.loaded["core.logger.engine.logger"]
			logger.debug = function() error("no log file", 0) end
			world.contexts[1].fn()
			local errors = world.logged("error")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1][1], "no log file")
		end)
	end)
end)

helpers.describe("prediction tooltip lifecycle: its idle deadline", function()
	helpers.it("cancels and hides once", function()
		with_shown(function(owner, world)
			world.timers[1]:fire()
			helpers.assert_eq(world.take(), { "cancel", "hide" })
			helpers.assert_eq(reported(world, "idle timeout"), true)
			assert_released(world)
			world.timers[1].fn()
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(owner.is_visible(), false)
		end)
	end)

	helpers.it("only hides after the epoch", function()
		with_shown(function(owner, world)
			owner.set_runtime_guard(function() return false end)
			world.timers[1]:fire()
			helpers.assert_eq(world.take(), { "hide" })
		end)
	end)

	helpers.it("ignores a replaced deadline and one of an ended tooltip", function()
		with_shown(function(owner, world)
			show(owner)
			world.take()
			world.timers[1].fn()
			helpers.assert_eq(world.take(), {})
			world.timers[2].stop = function() end
			owner.hide()
			world.take()
			world.timers[2]:fire()
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(owner.hide(), true)
		end)
	end)

	helpers.it("ignores a callback delivered before its timer was answered", function()
		with_owner(function(owner, world)
			world.on_timer = function(timer) timer.fn(); return timer end
			for _ = 1, 2 do
				helpers.assert_eq(show(owner), true)
				helpers.assert_eq(world.take(), { "render" })
			end
		end)
	end)

	helpers.it("does not dismiss the frame being drawn when the old deadline passes meanwhile", function()
		with_shown(function(owner, world)
			local render = world.renderer.render
			world.renderer.render = function(...) world.timers[1]:fire(); return render(...) end
			helpers.assert_eq(show(owner), true)
			helpers.assert_eq(world.take(), { "render" })
		end)
	end)

	helpers.it("is stopped once, and shows nothing new while it cannot be", function()
		with_shown(function(owner, world)
			owner.hide()
			owner.hide()
			helpers.assert_eq(world.timers[1].stops, 1)
		end)
		with_shown(function(owner, world)
			world.timers[1].stop = function() end
			helpers.assert_eq(show(owner), false)
			helpers.assert_eq(world.logged("error")[1][1], "tooltip idle timer")
		end)
	end)
end)

helpers.describe("prediction tooltip lifecycle: its idle deadline (2)", function()
	helpers.it("is not armed for an endless tooltip, whose length set_timeout sets", function()
		with_owner(function(owner, world)
			for _, case in ipairs({ { 5, 5 }, { "4", 4 }, { 0.5, 0.5 }, { 0, 0 }, { -3, 0 }, { "never", 0 }, { nil, 0 } }) do
				owner.set_timeout(case[1])
				helpers.assert_eq(world.config.settings.llm_timeout_sec, case[2])
			end
			helpers.assert_eq(show(owner), true)
			helpers.assert_eq(#world.timers, 0)
			owner.set_timeout(0.5)
			helpers.assert_eq(owner.reset_timer(), true)
			helpers.assert_eq({ #world.timers, world.timers[1].delay }, { 1, 0.5 })
		end)
	end)

	for _, case in ipairs(Faults.TIMER_ARM) do
		helpers.it("shows nothing when the timer service " .. case.name, function()
			with_owner(function(owner, world)
				world.on_timer = case.fault
				helpers.assert_eq(show(owner), false)
				helpers.assert_eq(world.take(), { "render", "cancel", "hide" })
				helpers.assert_eq(reported(world, "idle timer activation failure"), true)
				local errors = world.logged("error")
				helpers.assert_eq(Faults.reason(errors[1][1]), case.detail)
				helpers.assert_eq(errors[2] and errors[2][1], case.owed and "invalid tooltip idle timer" or nil)
				helpers.assert_eq(#world.taps, 0)
				world.on_timer = nil
				helpers.assert_eq(owner.hide(), not case.owed)
			end)
			with_shown(function(owner, world)
				world.on_timer = case.fault
				helpers.assert_eq(show(owner), false)
				helpers.assert_eq(reported(world, "idle timer reset failure"), true)
				helpers.assert_eq(world.take(), { "render", "cancel", "hide" })
			end)
		end)
	end

	helpers.it("reads a timer whose running state is a plain field", function()
		with_owner(function(owner, world)
			world.on_timer = function(timer)
				timer.running = true
				timer.stop = function(self) self.running = false end
				return timer
			end
			helpers.assert_eq(show(owner), true)
			helpers.assert_eq(owner.hide(), true)
		end)
	end)
end)

helpers.describe("prediction tooltip lifecycle: its idle deadline (3)", function()
	helpers.it("reset_timer renews it for a live tooltip only", function()
		with_owner(function(owner, world)
			helpers.assert_eq(owner.reset_timer(), false)
			helpers.assert_eq({ #world.timers, #world.take() }, { 0, 0 })
		end)
		with_shown(function(owner, world)
			helpers.assert_eq(owner.reset_timer(), true)
			helpers.assert_eq({ #world.timers, #world.armed(), #world.take() }, { 2, 1, 0 })
			owner.set_runtime_guard(function() return false end)
			helpers.assert_eq(owner.reset_timer(), false)
			helpers.assert_eq(#world.timers, 2)
		end)
		with_shown(function(owner, world)
			world.taps[1].enabled = false
			helpers.assert_eq(owner.reset_timer(), false)
			helpers.assert_eq(world.take(), { "cancel", "hide" })
			helpers.assert_eq(reported(world, "idle timer reset without active watchers"), true)
		end)
		with_shown(function(owner, world)
			world.on_timer = function() return nil end
			helpers.assert_eq(owner.reset_timer(), false)
			helpers.assert_eq(world.take(), { "cancel", "hide" })
			helpers.assert_eq(reported(world, "idle timer reset failure"), true)
		end)
	end)

	helpers.it("starts again when the navigation layer opens over the tooltip", function()
		with_owner(function(owner, world)
			helpers.assert_eq(world.listener.name, "tooltip.llm")
			world.listener.publish("entered")
			helpers.assert_eq(world.drain(), {})
			show(owner)
			world.listener.publish("exited")
			helpers.assert_eq(world.drain(), {})
			world.listener.publish("entered")
			helpers.assert_eq({ #world.timers, #world.deferred }, { 1, 1 })
			helpers.assert_eq(world.drain(), { "LLM tooltip navigation-layer activity" })
			helpers.assert_eq({ #world.timers, #world.armed() }, { 2, 1 })
			world.listener.publish("entered")
			owner.set_runtime_guard(function() return false end)
			world.drain()
			helpers.assert_eq(#world.timers, 2)
		end)
	end)
end)

return true
