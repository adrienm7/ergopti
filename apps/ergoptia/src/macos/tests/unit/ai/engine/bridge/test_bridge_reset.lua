--- tests/unit/ai/engine/bridge/test_bridge_reset.lua

--- ==============================================================================
--- MODULE: Bridge Prediction Reset Tests
--- DESCRIPTION:
--- The reset every way of clearing the predictions shares: the engine's exact
--- commitment, the record of a dismissed hotstring, and the surface hide that
--- replaces the engine reset while the runtime is closed. What each caller adds
--- is in test_bridge_reset_callers.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_world = require("tests.support.ai.bridge_interaction_fixture").with_world

local DISMISSED = "metrics.log_hotstring_dismissed"

helpers.describe("AI bridge: resetting the predictions", function()
	helpers.it("resets the engine with no options and reports its commitment", function()
		with_world(function(world)
			helpers.assert_eq(world.bridge.reset_predictions(), true)
			local resets = world.calls_of("engine.reset")
			helpers.assert_eq(#resets, 1)
			helpers.assert_nil(resets[1][1], "a user reset keeps the engine's own telemetry")
			helpers.assert_eq(world.armed_timers(), 0, "nothing was shown, so nothing is recorded")
		end)
	end)

	helpers.it("the tooltip's cancel is this same reset and returns its answer", function()
		with_world(function(world)
			helpers.assert_eq(world.cancel_from_tooltip(), true)
			helpers.assert_eq(world.count("engine.reset"), 1)
			world.on["engine.reset"] = function() return false end
			helpers.assert_eq(world.cancel_from_tooltip(), false)
		end)
	end)

	for name, answer in pairs({ ["false"] = false, ["a truthy value"] = "done" }) do
		helpers.it("an engine reset answering " .. name .. " is not a commitment", function()
			with_world(function(world)
				world.on["engine.reset"] = function() return answer end
				helpers.assert_eq(world.bridge.reset_predictions(), false)
				helpers.assert_eq(world.logged("error"),
					{ "Prediction-engine reset did not commit (result: " .. tostring(answer) .. ")." })
			end)
		end)
	end

	helpers.it("an engine reset that raises is contained and explained", function()
		with_world(function(world)
			world.on["engine.reset"] = function() error("canvas broke") end
			helpers.assert_eq(world.bridge.reset_predictions(), false)
			world.assert_logged("error", "canvas broke")
		end)
	end)

	helpers.it("drops a preview requested a tick ago", function()
		with_world(function(world)
			local action = world.show_hotstring()
			helpers.assert_eq(world.bridge.owns_visible_magic_action(action, "btw"), true)
			world.bridge.reset_predictions()
			helpers.assert_eq(world.bridge.owns_visible_magic_action(action, "btw"), false)
		end)
	end)
end)

helpers.describe("AI bridge: recording a dismissed hotstring", function()
	helpers.it("records the row once, after the key callback has returned", function()
		with_world(function(world)
			world.show_hotstring()
			helpers.assert_eq(world.bridge.reset_predictions(), true)
			helpers.assert_eq(world.count(DISMISSED), 0, "no file write inside the eventtap")
			world.bridge.reset_predictions()
			world.turn()
			world.assert_dismissal_recorded()
			helpers.assert_eq(world.logged("error"), {}, "a scheduled record is no failure")
		end)
	end)

	helpers.it("a reset that keeps the record leaves it to the next one", function()
		with_world(function(world)
			world.show_hotstring()
			world.bridge.reset_predictions(true)
			world.turn()
			helpers.assert_eq(world.count(DISMISSED), 0)
			world.bridge.reset_predictions()
			world.turn()
			world.assert_dismissal_recorded()
		end)
	end)

	helpers.it("a private hotstring is never recorded", function()
		with_world(function(world)
			world.show_hotstring({ is_private = true })
			helpers.assert_eq(world.bridge.reset_predictions(), true)
			helpers.assert_eq(world.armed_timers(), 0)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("a refused telemetry timer is reported and does not stop the reset", function()
		with_world(function(world)
			world.show_hotstring()
			world.refuse_timers()
			helpers.assert_eq(world.bridge.reset_predictions(), true)
			world.assert_logged("error", "Hotstring dismissal telemetry could not be scheduled (result: table")
			helpers.assert_eq(world.count("engine.reset"), 1)
		end)
	end)

	helpers.it("a scheduler that raises is reported and does not stop the reset", function()
		with_world(function(world)
			world.show_hotstring()
			world.scheduler.after = function() error("scheduler broke") end
			helpers.assert_eq(world.bridge.reset_predictions(), true)
			world.assert_logged("error", "scheduler broke")
			helpers.assert_eq(world.count("engine.reset"), 1)
			world.clear()
			world.bridge.reset_predictions()
			helpers.assert_eq(world.logged("error"), {}, "the record is given up once, not retried for ever")
		end)
	end)

	helpers.it("a telemetry writer that raises disturbs nobody", function()
		with_world(function(world)
			world.show_hotstring()
			world.on[DISMISSED] = function() error("disk full") end
			world.bridge.reset_predictions()
			world.clear()
			world.turn()
			helpers.assert_eq(world.count(DISMISSED), 1)
			helpers.assert_eq(world.lines, {}, "a lost statistic is not an error of the scheduler")
		end)
	end)
end)

helpers.describe("AI bridge: a reset while the runtime is closed", function()
	helpers.it("hides the surface once, a tick later, and leaves the engine alone", function()
		with_world(function(world)
			world.quarantine()
			helpers.assert_eq(world.bridge.reset_predictions(), false)
			helpers.assert_eq(world.bridge.reset_predictions(), false)
			helpers.assert_eq(world.armed_timers(), 1, "a burst of keys folds into one hide")
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 0, "no canvas work inside the eventtap")
			world.turn()
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 1)
			helpers.assert_eq(world.count("tooltip.hide_forced"), 0)
			helpers.assert_eq(world.count("engine.reset"), 0)
			world.bridge.reset_predictions()
			world.turn()
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 2, "a later reset hides again")
		end)
	end)

	helpers.it("does not hide once the runtime reopened", function()
		with_world(function(world)
			local safe = world.epoch
			world.quarantine()
			world.bridge.reset_predictions()
			world.epoch = safe
			world.turn()
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 0, "a new surface may already be on screen")
		end)
	end)

	helpers.it("uses the plain hide when there is no silent one", function()
		with_world(function(world)
			world.quarantine()
			world.bridge.reset_predictions()
			world.turn()
			helpers.assert_eq(world.count("tooltip.hide_forced"), 1)
		end, { without = { tooltip = { "hide_forced_silent" } } })
	end)

	helpers.it("neither a missing hide nor one that raises disturbs the scheduler", function()
		for _, setup in ipairs({
			{ options = { without = { tooltip = { "hide_forced_silent", "hide_forced" } } } },
			{ hide = function() error("canvas broke") end },
		}) do
			with_world(function(world)
				if setup.hide then world.on["tooltip.hide_forced_silent"] = setup.hide end
				world.quarantine()
				world.bridge.reset_predictions()
				world.turn()
				helpers.assert_eq(world.lines, {})
			end, setup.options)
		end
	end)
end)

helpers.describe("AI bridge: the hide of a closed runtime after a failure", function()
	helpers.it("a refused timer does not block the next hide", function()
		with_world(function(world)
			world.quarantine()
			local restore = world.refuse_timers()
			helpers.assert_eq(world.bridge.reset_predictions(), false)
			restore()
			world.bridge.reset_predictions()
			world.turn()
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 1)
		end)
	end)

	helpers.it("a scheduler that raises is contained and does not block the next hide", function()
		with_world(function(world)
			world.quarantine()
			local after = world.scheduler.after
			world.scheduler.after = function() error("scheduler broke") end
			helpers.assert_eq(world.bridge.reset_predictions(), false)
			world.scheduler.after = after
			world.bridge.reset_predictions()
			world.turn()
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 1)
		end)
	end)

	helpers.it("a cancelled hide does not block the next one", function()
		with_world(function(world)
			world.quarantine()
			world.bridge.reset_predictions()
			world.bridge.reset_for_teardown()
			world.bridge.reset_predictions()
			world.turn()
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 1)
		end)
	end)

	helpers.it("a hide whose timer will not stop still frees the next one", function()
		with_world(function(world)
			world.quarantine()
			world.bridge.reset_predictions()
			world.refuse_timer_stops()
			world.turn()
			world.bridge.reset_predictions()
			world.turn()
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 2)
		end)
	end)

	helpers.it("still records the dismissed hotstring", function()
		with_world(function(world)
			world.show_hotstring()
			world.quarantine()
			world.bridge.reset_predictions()
			world.turn()
			world.assert_dismissal_recorded()
		end)
	end)
end)
