--- tests/unit/core/ui/tooltip_behaviour/llm/test_llm_navigation.lua

--- ==============================================================================
--- MODULE: Prediction Tooltip Navigation
--- DESCRIPTION:
--- Proves which row each move goes to, in which order it is drawn and told to the
--- engine, and what closes, voids or cancels it.
---
--- WHY:
--- The row on screen and the row the engine would accept must be the same one: a
--- move told before it is drawn, or drawn and not told, separates them.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.ui.tooltip_interaction_world")
local Scenarios = require("tests.support.core.ui.tooltip_prediction_scenarios")

local reported = Scenarios.reported
local with_shown = Scenarios.with_shown
local with_owner = Scenarios.with_callbacks
local show = Scenarios.show

helpers.describe("prediction tooltip lifecycle: navigation", function()
	helpers.it("moves by the delta, wraps, draws, then tells the engine", function()
		with_shown(function(owner, world)
			for _, case in ipairs({ { 1, 2 }, { 1, 3 }, { 1, 1 }, { -1, 3 }, { -2, 1 }, { 5, 3 } }) do
				helpers.assert_eq(owner.navigate(case[1]), true)
				helpers.assert_eq(world.take(), { "render", { "navigate", case[2] } })
				helpers.assert_eq({ owner.get_current_index(), world.state_at_draw.current_index }, { case[2], case[2] })
				helpers.assert_eq(world.state_at_draw.navigation_started, true)
			end
		end)
	end)

	helpers.it("has nothing to do for fewer than two predictions", function()
		with_owner(function(owner, world)
			helpers.assert_eq({ owner.navigate(1), owner.get_current_index() }, { true, 1 })
			owner.show_predictions({ { nw = "a" } }, 1, true)
			world.take()
			helpers.assert_eq(owner.navigate(1), true)
			helpers.assert_eq({ #world.take(), world.drawn_state.navigation_started }, { 0, false })
			owner.show_predictions({ { nw = "a" }, { nw = "b" } }, 1, true)
			world.take()
			owner.navigate(1)
			helpers.assert_eq(world.take(), { "render", { "navigate", 2 } })
		end)
	end)

	helpers.it("is closed with the runtime guard, like every read of the tooltip", function()
		with_shown(function(owner, world)
			for _, guard in ipairs({ function() return false end, function() return 1 end, function() error("stale") end }) do
				owner.set_runtime_guard(guard)
				helpers.assert_eq({ owner.navigate(1), show(owner), owner.is_visible(), owner.set_timing(1, 1),
					owner.set_chain_start(1), owner.mark_chain_complete() }, { false, false, false, false, false, false })
				helpers.assert_nil(owner.get_current_index())
				helpers.assert_eq(world.drawn_state.current_index, 1)
				helpers.assert_eq(world.take(), {})
				helpers.assert_nil(world.partial)
			end
			owner.set_runtime_guard("guard")
			helpers.assert_eq(owner.is_visible(), true, "no function is the open default")
		end)
	end)

	helpers.it("voids an action queued before it", function()
		with_shown(function(owner, world)
			world.taps[1].fn({})
			owner.navigate(1)
			world.take()
			world.drain()
			helpers.assert_eq(world.take(), {})
			-- An arrow queued before a direct move draws nothing more.
			world.taps[3].fn(World.key(World.KEYS.DOWN_ARROW))
			owner.navigate(1)
			world.take()
			world.drain()
			helpers.assert_eq(world.take(), {})
		end)
	end)
end)

helpers.describe("prediction tooltip lifecycle: navigation (2)", function()
	helpers.it("cancels when the engine refuses the row, and needs no callback", function()
		with_shown(function(owner, world)
			owner.set_navigate_callback(function() return false end)
			helpers.assert_eq(owner.navigate(1), false)
			helpers.assert_eq(world.take(), { "render", "cancel", "hide" })
			helpers.assert_eq(reported(world, "navigation callback failure"), true)
			helpers.assert_eq(world.logged("error")[1][1], "Prediction navigation")
		end)
		with_shown(function(owner)
			owner.set_navigate_callback(nil)
			helpers.assert_eq(owner.navigate(1), true)
		end)
		with_shown(function(owner, world)
			world.taps[1].enabled = false
			world.on_tap = function() return nil end
			helpers.assert_eq(owner.navigate(1), false)
			helpers.assert_eq(world.take(), { "render", "cancel", "hide" })
		end)
	end)

	helpers.it("draws nothing for a queued arrow whose rows or epoch are gone", function()
		with_shown(function(owner, world)
			world.taps[3].fn(World.key(World.KEYS.DOWN_ARROW))
			world.drawn_state.raw_predictions = { { nw = "a" } }
			helpers.assert_eq(world.deferred[1].fn(), true, "there is nothing left to draw")
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(owner.is_visible(), true)
		end)
	end)
end)

return true
