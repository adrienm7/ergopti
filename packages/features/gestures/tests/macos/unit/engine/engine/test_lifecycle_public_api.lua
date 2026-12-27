--- tests/unit/gestures/engine/engine/test_lifecycle_public_api.lua

--- ==============================================================================
--- MODULE: Gesture Module Public API
--- DESCRIPTION:
--- The answers gestures.engine gives the menu and the settings: what it passes
--- on to the action and system-conflict owners, and how it stores, refuses and
--- reports an action, a mode and a sensitivity.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local function call(ctx, name)
	for index = #ctx.conflict_calls, 1, -1 do
		if ctx.conflict_calls[index].name == name then return ctx.conflict_calls[index].args end
	end
	return nil
end





-- ==============================
-- ==============================
-- ======= 1/ Delegations =======
-- ==============================
-- ==============================

helpers.describe("gesture module hands the owners' own functions out", function()
	helpers.it("exposes every action-registry function under its public name", function()
		H.run({}, function(gestures, ctx)
			for name, source in pairs(H.ACTION_DELEGATES) do
				helpers.assert_true(gestures[name] == ctx.actions[source], name)
			end
			helpers.assert_true(gestures.AX_NAMES == ctx.actions.AX_NAMES)
			helpers.assert_true(gestures.SG_NAMES == ctx.actions.SG_NAMES)
			helpers.assert_true(gestures.on_action_changed == ctx.conflicts.on_action_changed)
		end)
	end)

	helpers.it("passes each system question to the conflict owner and returns its answer", function()
		H.run({}, function(gestures, ctx)
			local callback = function() end
			helpers.assert_eq(gestures.restore_all_overrides(), "restored")
			helpers.assert_eq(gestures.refresh_system_gestures(callback), "refreshed")
			helpers.assert_true(call(ctx, "refresh")[1] == callback)
			helpers.assert_eq(gestures.open_system_gestures(), "opened")
			helpers.assert_eq(gestures.system_pinch_enabled(), "pinched")
			helpers.assert_eq(gestures.system_slot_state("tap_3"), "state")
			helpers.assert_eq(call(ctx, "slot_state")[1], "tap_3")
			helpers.assert_eq(gestures.set_system_gestures_listener(callback), "listened")
			helpers.assert_true(call(ctx, "listener")[1] == callback)
		end)
	end)

	helpers.it("lets the overrides follow the live feature switch", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.apply_all_overrides(), "applied")
			local args = call(ctx, "apply")
			helpers.assert_true(args[1] == ctx.core.ga)
			helpers.assert_eq(args[2](), false)
			helpers.assert_eq(gestures.enable_all(), true)
			helpers.assert_eq(args[2](), true)
		end)
	end)

	helpers.it("reports conflicts of the bindings only while gestures are on", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.system_gesture_conflicts(), "active")
			helpers.assert_eq(call(ctx, "active")[1], {})
			helpers.assert_eq(gestures.enable_all(), true)
			gestures.system_gesture_conflicts()
			helpers.assert_true(call(ctx, "active")[1] == ctx.core.ga)
		end)
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Actions =======
-- ==========================
-- ==========================

helpers.describe("gesture action storage", function()
	for _, bad in ipairs({ { nil, "copy" }, { "tap_2", nil }, { 2, "copy" }, { "tap_2", 2 } }) do
		helpers.it("refuses a slot or action that is not text (" .. tostring(bad[1]) .. ", "
			.. tostring(bad[2]) .. ")", function()
			H.run({}, function(gestures, ctx)
				helpers.assert_eq(gestures.set_action(bad[1], bad[2]), false)
				helpers.assert_eq(H.logged(ctx, "error", "slot and action must be strings"), 1)
				helpers.assert_eq(H.traced(ctx, "actions.is_assignable"), 0)
			end)
		end)
	end

	helpers.it("refuses an action the catalogue does not offer and keeps the binding", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.set_action("tap_2", "unknown"), false)
			helpers.assert_eq(gestures.get_action("tap_2"), "default:gestures.tap_2")
			helpers.assert_eq(H.logged(ctx, "warn", "refusing unknown action 'unknown' for slot 'tap_2'"), 1)
		end)
	end)

	helpers.it("releases the old click binding around a change, then stores the new one", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.set_action("tap_2", "copy"), true)
			helpers.assert_eq(ctx.trace, {
				"actions.is_assignable:copy",
				"actions.begin:tap_2:default:gestures.tap_2",
				"actions.finish:tap_2:true",
			})
			helpers.assert_eq(gestures.get_action("tap_2"), "copy")
			helpers.assert_eq(H.logged(ctx, "debug", "Gesture action 'tap_2' → 'copy'."), 1)
			helpers.assert_eq(H.logged(ctx, "error", "cleanup remains pending"), 0)
		end)
	end)

	helpers.it("keeps the old action when the release cannot begin", function()
		H.run({ click_begin = "refuse" }, function(gestures)
			helpers.assert_eq(gestures.set_action("tap_2", "copy"), false)
			helpers.assert_eq(gestures.get_action("tap_2"), "default:gestures.tap_2")
		end)
	end)

	helpers.it("stores the action and says the click cleanup is still pending", function()
		H.run({ click_finish = "refuse" }, function(gestures, ctx)
			helpers.assert_eq(gestures.set_action("tap_2", "copy"), true)
			helpers.assert_eq(gestures.get_action("tap_2"), "copy")
			helpers.assert_eq(H.logged(ctx, "error", "Gesture click cleanup remains pending for 'tap_2'"), 1)
		end)
	end)

	helpers.it("releases nothing for an unchanged action or a deferred cleanup", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.set_action("tap_2", "default:gestures.tap_2"), true)
			helpers.assert_eq(gestures.set_action("tap_3", "copy", true), true)
			helpers.assert_eq(H.traced(ctx, "actions.begin"), 0)
			helpers.assert_eq(H.traced(ctx, "actions.finish"), 0)
			helpers.assert_eq(gestures.get_action("tap_3"), "copy")
		end)
	end)

	helpers.it("returns copies of the bindings, modes and steps", function()
		H.run({}, function(gestures)
			local actions = gestures.get_all_actions()
			local modes = gestures.get_all_modes()
			local steps = gestures.get_all_sensitivities()
			helpers.assert_eq(actions.tap_2, "default:gestures.tap_2")
			helpers.assert_eq(modes.swipe_3_up, "mode:gestures.modes.swipe_3_up")
			helpers.assert_eq(steps.swipe_3_up, 5)
			actions.tap_2, modes.swipe_3_up, steps.swipe_3_up = "x", "x", 9
			helpers.assert_eq(gestures.get_action("tap_2"), "default:gestures.tap_2")
			helpers.assert_eq(gestures.get_mode("swipe_3_up"), "mode:gestures.modes.swipe_3_up")
			helpers.assert_eq(gestures.get_sensitivity("swipe_3_up"), 5)
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ Modes and Sensitivities =======
-- ==========================================
-- ==========================================

helpers.describe("gesture firing mode", function()
	for _, bad in ipairs({ { slot = nil }, { slot = "" }, { slot = 3 } }) do
		helpers.it("refuses the slot " .. tostring(bad.slot), function()
			H.run({}, function(gestures, ctx)
				helpers.assert_eq(gestures.set_mode(bad.slot, "x1"), false)
				helpers.assert_eq(H.logged(ctx, "error", "set_mode(): slot must be a non-empty string"), 1)
			end)
		end)
	end

	helpers.it("accepts the two firing modes and refuses any other", function()
		H.run({}, function(gestures, ctx)
			for _, mode in ipairs({ "incremental", "x1" }) do
				helpers.assert_eq(gestures.set_mode("swipe_3_up", mode), true)
				helpers.assert_eq(gestures.get_mode("swipe_3_up"), mode)
				helpers.assert_eq(H.logged(ctx, "debug", "Gesture mode 'swipe_3_up' → '" .. mode .. "'."), 1)
			end
			helpers.assert_eq(gestures.set_mode("swipe_3_up", "twice"), false)
			helpers.assert_eq(gestures.get_mode("swipe_3_up"), "x1")
			helpers.assert_eq(H.logged(ctx, "error", "set_mode('swipe_3_up'): unsupported mode twice"), 1)
		end)
	end)
end)

helpers.describe("gesture swipe step", function()
	for _, bad in ipairs({ { slot = nil }, { slot = "" }, { slot = 3 } }) do
		helpers.it("refuses the slot " .. tostring(bad.slot), function()
			H.run({}, function(gestures, ctx)
				helpers.assert_eq(gestures.set_sensitivity(bad.slot, 5), false)
				helpers.assert_eq(H.logged(ctx, "error", "set_sensitivity(): slot must be a non-empty string"), 1)
			end)
		end)
	end

	helpers.it("refuses a slot that has no step", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.set_sensitivity("tap_2", 5), false)
			helpers.assert_eq(gestures.get_sensitivity("tap_2"), nil)
			helpers.assert_eq(H.logged(ctx, "error", "set_sensitivity('tap_2'): the slot has no step"), 1)
		end)
	end)

	helpers.it("stores a supported value, also when it arrives as text", function()
		H.run({}, function(gestures, ctx)
			helpers.assert_eq(gestures.set_sensitivity("swipe_2_up", "12"), true)
			helpers.assert_eq(gestures.get_sensitivity("swipe_2_up"), 12)
			helpers.assert_eq(gestures.get_all_sensitivities().swipe_2_up, 12)
			helpers.assert_eq(H.logged(ctx, "debug", "Sensitivity['swipe_2_up'] = 12"), 1)
			helpers.assert_eq(H.logged(ctx, "warn", "unsupported value"), 0)
		end)
	end)

	helpers.it("falls back to the manifest step for a value outside the range", function()
		H.run({}, function(gestures, ctx)
			gestures.set_sensitivity("swipe_2_up", 12)
			helpers.assert_eq(gestures.set_sensitivity("swipe_2_up", 1000), true)
			helpers.assert_eq(gestures.get_sensitivity("swipe_2_up"), 5)
			helpers.assert_eq(H.logged(ctx, "warn",
				"set_sensitivity('swipe_2_up'): unsupported value 1000 — using default 5"), 1)
		end)
	end)

	helpers.it("answers the manifest step for a slot with nothing stored", function()
		H.run({}, function(gestures)
			gestures.DEFAULT_STATE.sensitivities.swipe_6_up = 8
			helpers.assert_eq(gestures.get_sensitivity("swipe_6_up"), 8)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Named Switches =======
-- =================================
-- =================================

helpers.describe("gesture name-based switches", function()
	helpers.it("enable and disable only the whole feature", function()
		H.run({}, function(gestures)
			helpers.assert_eq(gestures.enable("tap"), false)
			helpers.assert_eq(gestures.is_enabled(), false)
			helpers.assert_eq(gestures.enable("all"), true)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(gestures.disable("tap"), false)
			helpers.assert_eq(gestures.is_enabled(), true)
			helpers.assert_eq(gestures.disable("all"), true)
			helpers.assert_eq(gestures.is_enabled(), false)
		end)
	end)
end)
