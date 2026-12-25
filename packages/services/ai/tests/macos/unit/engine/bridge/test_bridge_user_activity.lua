--- tests/unit/ai/engine/bridge/test_bridge_user_activity.lua

--- ==============================================================================
--- MODULE: Bridge User Activity
--- DESCRIPTION:
--- A prediction runs only while the user does nothing: any key or pointer
--- activity revokes the pending work at once and cleans it up after the event
--- callback. The internal sentinel keys are not activity.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_ownership_fixture")

-- The keys Karabiner and the driver send themselves (platform/input/keycodes).
local SENTINELS = {
	{ "Karabiner Return", 105 }, { "Karabiner Backspace", 107 }, { "Karabiner Escape", 113 },
	{ "Karabiner Delete", 79 }, { "the chain signal", 106 }, { "the window cycle", 64 },
	{ "the layer entry", 90 }, { "the layer exit", 80 }, { "layer signal 1", 131 },
	{ "layer signal 2", 134 }, { "layer signal 3", 135 }, { "the context-menu tap-hold", 110 },
}
local KEY_A = 0

--- Runs one scenario with prediction work pending under token 12.
--- @param callback function Receives the world and the settled tokens.
local function with_pending_work(callback)
	Fixture.with_world(function(world)
		local settled = {}
		world.on["engine.has_pending_work"] = function() return true end
		world.engine.revoke_for_activity = function() return 12 end
		world.engine.settle_activity_cancel = function(token)
			settled[#settled + 1] = token
			return true
		end
		callback(world, settled)
	end)
end

helpers.describe("AI bridge: user activity", function()
	helpers.it("revokes now and cleans up after the event callback", function()
		with_pending_work(function(world, settled)
			helpers.assert_eq(world.bridge.note_user_activity("scroll"), true)
			helpers.assert_eq(settled, {}, "no native work inside the event callback")
			helpers.assert_eq(#world.deferred, 1)
			helpers.assert_eq(world.deferred[1].label, "prediction activity cancel")
			world.run_deferred()
			helpers.assert_eq(settled, { 12 }, "the cleanup settles the exact revocation")
			world.assert_logged("debug", "User activity (scroll) — pending prediction cancelled.")
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("does nothing when no prediction is pending", function()
		with_pending_work(function(world)
			world.on["engine.has_pending_work"] = function() return false end
			world.engine.revoke_for_activity = function() error("nothing to revoke") end
			helpers.assert_eq(world.bridge.note_user_activity("scroll"), false)
			helpers.assert_eq(world.bridge.note_key_activity(KEY_A), false)
			helpers.assert_eq(world.bridge.has_pending_prediction(), false)
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)

	helpers.it("schedules nothing when the work ended before the revocation", function()
		with_pending_work(function(world)
			world.engine.revoke_for_activity = function() return nil end
			helpers.assert_eq(world.bridge.note_user_activity("scroll"), false)
			helpers.assert_eq(#world.deferred, 0)
		end)
	end)

	for _, failure in ipairs({
		{ name = "refuses", settle = function() return false end, text = "(result: false)" },
		{ name = "raises", settle = function() error("curl is gone") end, text = "curl is gone" },
	}) do
		helpers.it("reports a cleanup that " .. failure.name, function()
			with_pending_work(function(world)
				world.engine.settle_activity_cancel = failure.settle
				helpers.assert_eq(world.bridge.note_user_activity("click"), true)
				world.run_deferred()
				world.assert_logged("error", "Activity cancellation did not commit")
				helpers.assert_true(world.logged("error")[1]:find(failure.text, 1, true) ~= nil)
			end)
		end)
	end

	helpers.it("still counts as cancelled when the cleanup cannot be scheduled", function()
		with_pending_work(function(world)
			world.on["synthetic.defer_after_callback"] = function() return false end
			helpers.assert_eq(world.bridge.note_user_activity("gesture"), true)
			world.assert_logged("error", "Activity cancellation cleanup could not be scheduled (gesture).")
		end)
	end)

	helpers.it("counts an ordinary key as a keystroke", function()
		with_pending_work(function(world)
			helpers.assert_eq(world.bridge.has_pending_prediction(), true)
			helpers.assert_eq(world.bridge.note_key_activity(KEY_A), true)
			world.run_deferred()
			world.assert_logged("debug", "User activity (keystroke)")
		end)
	end)

	for _, sentinel in ipairs(SENTINELS) do
		helpers.it("ignores " .. sentinel[1], function()
			with_pending_work(function(world, settled)
				helpers.assert_eq(world.bridge.note_key_activity(sentinel[2]), false)
				world.run_deferred()
				helpers.assert_eq(settled, {})
			end)
		end)
	end
end)

helpers.describe("AI bridge: hotstring preview on screen", function()
	helpers.it("is the tooltip's own answer", function()
		Fixture.with_world(function(world)
			helpers.assert_eq(world.bridge.is_hotstring_preview_visible(), false)
			world.hotstring_visible = true
			helpers.assert_eq(world.bridge.is_hotstring_preview_visible(), true)
			world.on["tooltip.is_hotstring_visible"] = function() return "yes" end
			helpers.assert_eq(world.bridge.is_hotstring_preview_visible(), false)
		end)
	end)

	helpers.it("is false over a tooltip that cannot tell", function()
		Fixture.with_world(function(world)
			helpers.assert_eq(world.bridge.is_hotstring_preview_visible(), false)
		end, { without = { tooltip = { "is_hotstring_visible" } } })
	end)
end)

helpers.describe("AI bridge: runtime gate", function()
	helpers.it("closes with the explicit latch and opens with it", function()
		Fixture.with_world(function(world)
			helpers.assert_eq(world.bridge.is_runtime_available(), true)
			world.bridge.set_runtime_quarantined(true)
			helpers.assert_eq(world.bridge.is_runtime_available(), false)
			world.bridge.set_runtime_quarantined("yes")
			helpers.assert_eq(world.bridge.is_runtime_available(), true, "only true quarantines")
		end)
	end)

	helpers.it("closes as soon as another action starts, before anyone observes it", function()
		Fixture.with_world(function(world)
			world.quarantine()
			helpers.assert_eq(world.bridge.is_runtime_available(), false)
		end)
	end)

	helpers.it("latches a new action and leaves the safe one alone", function()
		Fixture.with_world(function(world)
			local safe = world.epoch
			helpers.assert_eq(world.bridge.observe_action_epoch(safe), true)
			helpers.assert_eq(world.bridge.is_runtime_available(), true)
			world.quarantine()
			helpers.assert_eq(world.bridge.observe_action_epoch(safe), false, "a superseded action says nothing")
			helpers.assert_eq(world.bridge.observe_action_epoch(world.epoch), true)
			-- The latch outlives the token comparison: only a reset reopens it.
			world.epoch = safe
			helpers.assert_eq(world.bridge.is_runtime_available(), false)
		end)
	end)

	helpers.it("does not latch on a superseded action", function()
		Fixture.with_world(function(world)
			helpers.assert_eq(world.bridge.observe_action_epoch({ "older action" }), false)
			helpers.assert_eq(world.bridge.is_runtime_available(), true)
		end)
	end)

	helpers.it("arms no prediction for a state that holds no AI text", function()
		Fixture.with_world(function(world)
			world.state.llm_buffer = nil
			helpers.assert_eq(world.bridge.start_timer(), true)
			helpers.assert_eq(world.count("engine.start_timer_word_end"), 0)
		end)
	end)

	helpers.it("drops a render still waiting when it closes", function()
		Fixture.with_world(function(world)
			world.state.preview_providers = { function() return "text" end }
			world.bridge.update_preview("btw")
			world.bridge.set_runtime_quarantined(true)
			world.turn()
			helpers.assert_eq(world.count("tooltip.show_stacked"), 0)
		end)
	end)

	helpers.it("keeps a waiting render when it opens or is already open", function()
		Fixture.with_world(function(world)
			world.bridge.set_runtime_quarantined(true)
			world.state.preview_providers = { function() return "text" end }
			world.bridge.update_preview("btw")
			world.bridge.set_runtime_quarantined(true)
			world.bridge.set_runtime_quarantined(false)
			world.bridge.set_runtime_quarantined(false)
			world.turn()
			helpers.assert_eq(world.count("tooltip.show_stacked"), 1)
		end)
	end)
end)
