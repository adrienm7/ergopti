--- tests/unit/ai/engine/bridge/test_bridge_reset_callers.lua

--- ==============================================================================
--- MODULE: Bridge Reset Callers Tests
--- DESCRIPTION:
--- A pause, a teardown, an action epoch, an observation gap and a change of the
--- hotstring rules all end in the same reset. They differ in what each caller
--- relies on: whether the dismissal is recorded, whether a closed runtime stays
--- closed, and whether the answer says the native work really ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_world = require("tests.support.ai.bridge_interaction_fixture").with_world

local DISMISSED = "metrics.log_hotstring_dismissed"

helpers.describe("AI bridge: reconciling after a gap in the observed keys", function()
	helpers.it("resets the engine through the closed latch, then reopens it", function()
		with_world(function(world)
			world.show_hotstring()
			world.bridge.set_runtime_quarantined(true)
			local open_during_reset = nil
			world.on["engine.reset"] = function()
				open_during_reset = world.bridge.is_runtime_available()
				return true
			end
			helpers.assert_eq(world.bridge.reconcile_observation_gap(), true)
			helpers.assert_eq(open_during_reset, false, "the runtime reopens only once the reset committed")
			helpers.assert_eq(world.bridge.is_runtime_available(), true)
			helpers.assert_nil(world.calls_of("engine.reset")[1][1])
			world.turn()
			world.assert_dismissal_recorded()
		end)
	end)

	helpers.it("stays closed when the reset did not commit", function()
		with_world(function(world)
			world.bridge.set_runtime_quarantined(true)
			world.on["engine.reset"] = function() return false end
			helpers.assert_eq(world.bridge.reconcile_observation_gap(), false)
			helpers.assert_eq(world.bridge.is_runtime_available(), false)
		end)
	end)

	helpers.it("the cleanup of an ignored window never reopens the runtime", function()
		with_world(function(world)
			world.show_hotstring()
			world.bridge.set_runtime_quarantined(true)
			helpers.assert_eq(world.bridge.reset_quarantined_context(), true)
			helpers.assert_eq(world.count("engine.reset"), 1)
			helpers.assert_nil(world.calls_of("engine.reset")[1][1])
			helpers.assert_eq(world.bridge.is_runtime_available(), false)
			world.turn()
			world.assert_dismissal_recorded()
			world.on["engine.reset"] = function() return false end
			helpers.assert_eq(world.bridge.reset_quarantined_context(), false)
		end)
	end)
end)

helpers.describe("AI bridge: the resets of a pause and of a teardown", function()
	helpers.it("a pause ends live mode silently and the agent's typing before the reset", function()
		with_world(function(world)
			world.quarantine()
			helpers.assert_eq(world.bridge.reset_predictions_for_pause(), true)
			helpers.assert_eq(world.order("engine.stop_live_prompt", "agent.cancel_typing", "engine.reset"),
				{ "engine.stop_live_prompt", "agent.cancel_typing", "engine.reset" })
			local stop = world.calls_of("engine.stop_live_prompt")[1]
			helpers.assert_eq({ stop[1], stop[2] }, { "pause", true })
			helpers.assert_eq(world.calls_of("agent.cancel_typing")[1][1], "pause")
			helpers.assert_eq(world.calls_of("engine.reset")[1][1], { suppress_telemetry = true })
			helpers.assert_eq(world.bridge.is_runtime_available(), false, "a pause reopens nothing")
		end)
	end)

	helpers.it("a pause is no dismissal: the row is recorded when the user dismisses it", function()
		with_world(function(world)
			world.show_hotstring()
			helpers.assert_eq(world.bridge.reset_predictions_for_pause(), true)
			helpers.assert_eq(world.armed_timers(), 0, "a timer left here would fire while paused")
			world.bridge.reset_predictions()
			world.turn()
			world.assert_dismissal_recorded()
		end)
	end)

	helpers.it("a teardown resets through a closed runtime and records nothing", function()
		with_world(function(world)
			world.show_hotstring()
			world.quarantine()
			helpers.assert_eq(world.bridge.reset_for_teardown(), true)
			helpers.assert_eq(world.calls_of("engine.reset")[1][1], { suppress_telemetry = true })
			helpers.assert_eq(world.armed_timers(), 0)
			helpers.assert_eq(world.bridge.is_runtime_available(), false)
			world.bridge.reset_predictions()
			world.turn()
			helpers.assert_eq(world.count(DISMISSED), 0, "the record ends with the module")
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	for _, name in ipairs({ "reset_predictions_for_pause", "reset_for_teardown" }) do
		helpers.it(name .. " cancels the work already deferred", function()
			with_world(function(world)
				world.show_hotstring()
				world.bridge.reset_predictions()
				helpers.assert_eq(world.armed_timers(), 1)
				helpers.assert_eq(world.bridge[name](), true)
				helpers.assert_eq(world.armed_timers(), 0)
				world.turn()
				helpers.assert_eq(world.count(DISMISSED), 0)
			end)
		end)

		helpers.it(name .. " is not committed while a deferred timer refuses to stop", function()
			with_world(function(world)
				world.show_hotstring()
				world.bridge.reset_predictions()
				world.clear()
				world.refuse_timer_stops()
				helpers.assert_eq(world.bridge[name](), false)
				helpers.assert_eq(world.count("engine.reset"), 1, "the engine is reset all the same")
			end)
		end)

		helpers.it(name .. " is not committed when the engine refuses", function()
			with_world(function(world)
				world.on["engine.reset"] = function() return false end
				helpers.assert_eq(world.bridge[name](), false)
			end)
		end)
	end
end)

helpers.describe("AI bridge: naming the deferred work that will not stop", function()
	helpers.it("a teardown names the dismissal record and the surface hide it still owns", function()
		with_world(function(world)
			world.show_hotstring()
			world.quarantine()
			world.bridge.reset_predictions()
			world.refuse_timer_stops()
			helpers.assert_eq(world.bridge.reset_for_teardown(), false)
			local errors = world.logged("error")
			table.sort(errors)
			helpers.assert_eq(errors, {
				"Deferred prediction timer 'hotstring dismissal telemetry' remains owned: false",
				"Deferred prediction timer 'quarantine surface hide' remains owned: false",
			})
		end)
	end)
end)

helpers.describe("AI bridge: revoking the hotstring preview before a change of rules", function()
	helpers.it("without a row on screen it only fences the render still waiting", function()
		with_world(function(world)
			world.state.preview_providers = { function() return "by the way" end }
			world.state.buffer = "btw"
			world.bridge.update_preview("btw")
			world.clear()
			helpers.assert_eq(world.bridge.invalidate_hotstring_preview(), true)
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 0)
			helpers.assert_eq(world.count("engine.reset"), 0)
			world.turn()
			helpers.assert_eq(world.count("tooltip.show_stacked"), 0, "the old rules must not be drawn")
		end)
	end)

	helpers.it("hides the pixels first, then clears the state and records the dismissal", function()
		with_world(function(world)
			local action = world.show_hotstring()
			helpers.assert_eq(world.bridge.invalidate_hotstring_preview(), true)
			helpers.assert_eq(world.order("tooltip.hide_forced_silent", "tooltip.hide_forced", "engine.reset"),
				{ "tooltip.hide_forced_silent", "engine.reset" })
			helpers.assert_eq(world.bridge.owns_visible_magic_action(action, "btw"), false)
			world.turn()
			world.assert_dismissal_recorded()
			world.clear()
			helpers.assert_eq(world.bridge.invalidate_hotstring_preview(), true)
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 0, "nothing is left to revoke")
		end)
	end)

	helpers.it("a provider's row, which promises no action, is revoked the same way", function()
		with_world(function(world)
			world.state.preview_providers = { function() return "by the way" end }
			world.state.buffer = "btw"
			world.bridge.update_preview("btw")
			world.turn()
			helpers.assert_eq(world.count("tooltip.show_stacked"), 1)
			helpers.assert_eq(world.bridge.invalidate_hotstring_preview(), true)
			helpers.assert_eq(world.count("tooltip.hide_forced_silent"), 1)
		end)
	end)

	local failures = {
		{ name = "a hide that answers false", hide = function() return false end, reason = "(result: false)." },
		{ name = "a hide that answers nothing", hide = function() return nil end, reason = "(result: nil)." },
		{ name = "a hide that raises", hide = function() error("canvas broke") end, reason = "canvas broke" },
	}
	for _, case in ipairs(failures) do
		helpers.it(case.name .. " keeps the promise of the row still visible", function()
			with_world(function(world)
				local action = world.show_hotstring()
				world.on["tooltip.hide_forced_silent"] = case.hide
				helpers.assert_eq(world.bridge.invalidate_hotstring_preview(), false)
				world.assert_logged("error", "Hotstring preview invalidation could not revoke native pixels (result: ")
				world.assert_logged("error", case.reason)
				helpers.assert_eq(world.count("engine.reset"), 0)
				helpers.assert_eq(world.bridge.owns_visible_magic_action(action, "btw"), true,
					"the visible row must still do what it says")
			end)
		end)
	end
end)

helpers.describe("AI bridge: revoking a preview the usual hide cannot reach", function()
	helpers.it("falls back to the plain hide", function()
		with_world(function(world)
			world.show_hotstring()
			helpers.assert_eq(world.bridge.invalidate_hotstring_preview(), true)
			helpers.assert_eq(world.count("tooltip.hide_forced"), 1)
		end, { without = { tooltip = { "hide_forced_silent" } } })
	end)

	helpers.it("refuses when the tooltip cannot be hidden at all", function()
		with_world(function(world)
			world.show_hotstring()
			helpers.assert_eq(world.bridge.invalidate_hotstring_preview(), false)
			helpers.assert_eq(world.logged("error"),
				{ "Hotstring preview invalidation has no authoritative hide operation." })
			helpers.assert_eq(world.count("engine.reset"), 0)
		end, { without = { tooltip = { "hide_forced_silent", "hide_forced" } } })
	end)

	helpers.it("is not committed while the runtime is closed", function()
		with_world(function(world)
			world.show_hotstring()
			world.quarantine()
			helpers.assert_eq(world.bridge.invalidate_hotstring_preview(), false)
			helpers.assert_eq(world.count("engine.reset"), 0)
		end)
	end)
end)

helpers.describe("AI bridge: the reset owed to one synthetic action", function()
	helpers.it("resets and reopens the runtime for the current action", function()
		with_world(function(world)
			world.show_hotstring()
			world.quarantine()
			world.bridge.set_runtime_quarantined(true)
			helpers.assert_eq(world.bridge.reset_for_action_epoch(world.epoch), true)
			helpers.assert_eq(world.bridge.is_runtime_available(), true)
			helpers.assert_nil(world.calls_of("engine.reset")[1][1])
			world.turn()
			world.assert_dismissal_recorded()
		end)
	end)

	helpers.it("an action already superseded resets nothing", function()
		with_world(function(world)
			local old = world.epoch
			world.quarantine()
			helpers.assert_eq(world.bridge.reset_for_action_epoch(old), false)
			helpers.assert_eq(world.count("engine.reset"), 0)
			helpers.assert_eq(world.bridge.is_runtime_available(), false)
		end)
	end)

	helpers.it("a refused reset keeps the runtime closed", function()
		with_world(function(world)
			world.quarantine()
			world.on["engine.reset"] = function() return false end
			helpers.assert_eq(world.bridge.reset_for_action_epoch(world.epoch), false)
			helpers.assert_eq(world.bridge.is_runtime_available(), false)
		end)
	end)

	helpers.it("an action arriving during the reset keeps the runtime closed", function()
		with_world(function(world)
			world.quarantine()
			local epoch = world.epoch
			world.on["engine.reset"] = function() world.quarantine(); return true end
			helpers.assert_eq(world.bridge.reset_for_action_epoch(epoch), false)
			helpers.assert_eq(world.bridge.is_runtime_available(), false)
		end)
	end)
end)
