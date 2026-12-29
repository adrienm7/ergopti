--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_retries.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Retries And AI Arming
--- DESCRIPTION:
--- A refused slot is retried within its bound, a chord macOS holds triggers one
--- full rebind per retry, and the AI switch releases and re-arms the chords of
--- AI actions without a reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local CTRL_A = "Ctrl+A"
local PREDICT = "llm_generate_prediction"

--- Starts with Ctrl+A refused, then runs the scenario.
local function refused(refusal, scenario)
	desk.run({ store = { secondary_a = "copy", secondary_b = "paste" } }, function(subject, ctx)
		ctx.bind_refuses, ctx.refusal = CTRL_A, refusal or "held elsewhere"
		helpers.assert_eq(subject.start(), true)
		ctx.logs = {}
		scenario(subject, ctx)
	end)
end





-- ===========================
-- ===========================
-- ======= 1/ Retrying =======
-- ===========================
-- ===========================

helpers.describe("keyboard shortcuts: a refused slot is retried", function()
	helpers.it("answers false while it stays refused, true once it binds", function()
		refused(nil, function(subject, ctx)
			helpers.assert_eq(subject.bind_pending(false, 1), false)
			helpers.assert_eq(ctx.rebinds, 0)
			ctx.bind_refuses = nil
			helpers.assert_eq(subject.bind_pending(false, 2), true)
			helpers.assert_true(subject.is_slot_bound("secondary_a"))
			helpers.assert_eq(subject.pending_slots(), {})
		end)
	end)

	helpers.it("drops a waiting slot that no longer has anything to bind", function()
		refused(nil, function(subject, ctx)
			helpers.assert_eq(subject.set_action("secondary_a", "none"), true)
			local binds = #ctx.binds
			helpers.assert_eq(subject.bind_pending(false), true)
			helpers.assert_eq(#ctx.binds, binds)
			helpers.assert_eq(subject.pending_slots(), {})
		end)
	end)

	helpers.it("binds the waiting slot to the action chosen meanwhile", function()
		refused(nil, function(subject, ctx)
			ctx.bind_refuses = nil
			helpers.assert_eq(subject.set_action("secondary_a", "cut"), true)
			helpers.assert_eq(subject.bind_pending(false), true)
			desk.bound(ctx, CTRL_A).callback()
			helpers.assert_eq(ctx.executed, { { "cut", "keyboard__secondary_a" } })
		end)
	end)

	helpers.it("admits the US-ANSI position only during the final retry", function()
		refused(nil, function(subject, ctx)
			subject.bind_pending(true)
			helpers.assert_eq(desk.bound(ctx, CTRL_A).options.require_layout_key, false)
			subject.bind_pending(false)
			helpers.assert_eq(desk.bound(ctx, CTRL_A).options.require_layout_key, true)
			subject.bind_pending(nil)
			helpers.assert_eq(desk.bound(ctx, CTRL_A).options.require_layout_key, true)
		end)
	end)
end)

helpers.describe("keyboard shortcuts: a refused slot is retried, continued", function()
	helpers.it("leaves the waiting slots alone while stopped, paused or starting", function()
		refused(nil, function(subject, ctx)
			local during
			local binds
			ctx.on.bind = function()
				ctx.on.bind = nil
				binds = #ctx.binds
				during = subject.bind_pending(false)
			end
			subject.stop()
			helpers.assert_eq(subject.bind_pending(false), true, "nothing waits after a stop")
			subject.start()
			helpers.assert_eq(during, true)
			subject.pause()
			local count = #ctx.binds
			subject.bind_pending(false)
			helpers.assert_eq(#ctx.binds, count)
		end)
	end)

	helpers.it("stops retrying as soon as a retry is overtaken by a pause", function()
		desk.run({ store = { secondary_a = "copy", secondary_b = "paste" } }, function(subject, ctx)
			ctx.bind_refuses = true
			subject.start()
			local binds = #ctx.binds
			ctx.on.bind = function()
				ctx.on.bind = nil
				subject.pause()
			end
			subject.bind_pending(false)
			helpers.assert_eq(#ctx.binds, binds + 1)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Full rebind =======
-- ==============================
-- ==============================

helpers.describe("keyboard shortcuts: a chord macOS holds", function()
	helpers.it("asks for one rebind of everything, naming the retry", function()
		desk.run({ store = { secondary_a = "copy", secondary_b = "paste" } }, function(subject, ctx)
			ctx.bind_refuses, ctx.refusal = true, "os refused"
			subject.start()
			ctx.logs = {}
			helpers.assert_eq(subject.bind_pending(false, 2), false)
			helpers.assert_eq(ctx.rebinds, 1, "one rebind for both refused slots")
			helpers.assert_true(desk.logged(ctx,
				"info: A refused shortcut may be held by a chord of the previous layout; rebinding every shortcut (retry 2)."))
		end)
	end)

	helpers.it("reports a rebind that raised", function()
		refused("os refused", function(subject, ctx)
			ctx.rebind_raises = true
			helpers.assert_eq(subject.bind_pending(false, 1), false)
			helpers.assert_true(desk.logged(ctx, "error: Full shortcut rebind raised: "))
		end)
	end)

	helpers.it("continues the running series only for a whole retry number", function()
		for _, case in ipairs({ { index = 2, delays = { 1, 10 } }, { index = "2", delays = { 1, 1 } },
			{ index = 1.5, delays = { 1, 1 } } }) do
			refused("os refused", function(subject, ctx)
				package.loaded["shortcuts.engine"].rebind_for_layout = function()
					subject.stop()
					return subject.start()
				end
				subject.bind_pending(false, case.index)
				helpers.assert_eq({ ctx.timers[1].delay, ctx.timers[#ctx.timers].delay }, case.delays)
				helpers.assert_eq(#ctx.timers, 2)
				ctx.timers = {}
				subject.stop()
				subject.start()
				helpers.assert_eq(ctx.timers[1].delay, 1, "a later start opens a fresh series")
			end)
		end
	end)
end)





-- ================================
-- ================================
-- ======= 3/ The AI switch =======
-- ================================
-- ================================

local function with_ai_chord(scenario)
	desk.run({ store = { secondary_a = PREDICT, secondary_b = "paste" } }, function(subject, ctx)
		ctx.ai.on = false
		helpers.assert_eq(subject.start(), true)
		ctx.logs = {}
		scenario(subject, ctx, desk.bound(ctx, CTRL_A))
	end)
end

helpers.describe("keyboard shortcuts: the AI switch", function()
	helpers.it("arms and releases only the AI chords", function()
		with_ai_chord(function(subject, ctx, record)
			helpers.assert_eq(record.enabled, false, "bound released while the AI is off")
			local plain = desk.bound(ctx, "Ctrl+B")
			local touched = {}
			ctx.on.set_enabled = function(chord) touched[#touched + 1] = chord end
			ctx.ai.on = true
			helpers.assert_eq(subject.refresh_ai_arming(), true)
			helpers.assert_eq(record.enabled, true)
			ctx.ai.on = false
			require("shortcuts.engine.ai_actions").notify()
			helpers.assert_eq(record.enabled, false)
			helpers.assert_eq(plain.enabled, true)
			helpers.assert_eq(touched, { CTRL_A, CTRL_A })
		end)
	end)

	helpers.it("answers false when a chord will not follow", function()
		with_ai_chord(function(subject, ctx)
			ctx.ai.on, ctx.enable_refuses = true, true
			helpers.assert_eq(subject.refresh_ai_arming(), false)
			helpers.assert_true(desk.logged(ctx,
				"error: Failed to set slot 'secondary_a' enabled=true: false — exact handle retained."))
		end)
	end)

	for label, fail in pairs({ refused = "enable_refuses", raised = "enable_raises" }) do
		helpers.it("says when the chord could not be left unarmed: " .. label, function()
			desk.run({ store = { secondary_a = PREDICT } }, function(subject, ctx)
				ctx.ai.on = false
				ctx[fail] = true
				subject.start()
				helpers.assert_true(desk.logged(ctx,
					"error: Slot 'secondary_a' could not be left unarmed while the AI is off: "))
			end)
		end)
	end

	helpers.it("never arms an AI chord through an edit while the AI is off", function()
		with_ai_chord(function(subject, _, record)
			helpers.assert_eq(subject.set_action("secondary_a", "none"), true)
			helpers.assert_eq(subject.set_action("secondary_a", PREDICT), true)
			helpers.assert_eq(record.enabled, false)
		end)
	end)

	helpers.it("touches nothing while stopped, paused or saving", function()
		with_ai_chord(function(subject, ctx, record)
			local during
			ctx.on.publish = function()
				ctx.ai.on = true
				during = { subject.refresh_ai_arming(), record.enabled }
			end
			subject.set_action("secondary_b", "cut")
			helpers.assert_eq(during, { true, false }, "a save in progress keeps the chord as it is")
			ctx.unbind_refuses = true
			subject.stop()
			ctx.ai.on = true
			local calls = 0
			ctx.on.set_enabled = function() calls = calls + 1 end
			helpers.assert_eq(subject.refresh_ai_arming(), true)
			subject.pause()
			helpers.assert_eq(subject.refresh_ai_arming(), true)
			helpers.assert_eq(calls, 0)
			ctx.unbind_refuses = false
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 4/ A held chord's edit =======
-- ======================================
-- ======================================

--- A chord left unbound-capable: released from delivery, then re-enabled.
local function cleared(scenario)
	desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
		subject.start()
		helpers.assert_eq(subject.set_action("secondary_a", "none"), true)
		ctx.logs = {}
		scenario(subject, ctx, ctx.binds[1])
	end)
end

helpers.describe("keyboard shortcuts: re-arming a held chord", function()
	for label, fail in pairs({ refused = "enable_refuses", raised = "enable_raises" }) do
		helpers.it("saves nothing when it cannot be re-enabled: " .. label, function()
			cleared(function(subject, ctx)
				ctx[fail] = true
				local writes = ctx.writes
				helpers.assert_eq(subject.set_action("secondary_a", "cut"), false)
				helpers.assert_eq(ctx.writes, writes)
				helpers.assert_eq(#ctx.unbound, 0, "the exact handle stays")
				helpers.assert_true(desk.logged(ctx, "error: Failed to re-enable retained slot 'secondary_a': "))
			end)
		end)
	end

	helpers.it("releases the handle when a pause overtook the re-enable", function()
		cleared(function(subject, ctx, record)
			ctx.on.set_enabled = function()
				ctx.on.set_enabled = nil
				subject.pause()
			end
			helpers.assert_eq(subject.set_action("secondary_a", "cut"), false)
			helpers.assert_eq(ctx.unbound[#ctx.unbound] == record, true)
			helpers.assert_eq(subject.is_slot_bound("secondary_a"), false)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 5/ Delivery proof =======
-- =================================
-- =================================

local function proven(scenario)
	desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
		subject.start()
		scenario(subject, subject.capture_action_delivery_guard("keyboard__secondary_a", "copy"), ctx)
	end)
end

helpers.describe("keyboard shortcuts: the action delivery proof", function()
	helpers.it("is given only for the slot's current action under its binding id", function()
		proven(function(subject, guard)
			helpers.assert_true(guard())
			helpers.assert_eq(subject.binding_id("secondary_a"), "keyboard__secondary_a")
			helpers.assert_nil(subject.capture_action_delivery_guard("keyboard__secondary_a", "paste"))
			helpers.assert_nil(subject.capture_action_delivery_guard("gesture__secondary_a", "copy"))
			helpers.assert_nil(subject.capture_action_delivery_guard(nil, "copy"))
			helpers.assert_nil(subject.capture_action_delivery_guard("keyboard__secondary_b", "copy"))
		end)
	end)

	for label, withdraw in pairs({
		stop = function(s) s.stop() end,
		pause = function(s) s.pause() end,
		["new action"] = function(s) s.set_action("secondary_a", "paste") end,
		["another slot's save"] = function(s) s.set_action("secondary_b", "paste") end,
		["a new configuration"] = function(s)
			s.configure_star_slot({ paused = function() return false end, inhibited = function() return false end })
		end,
		["a pause admission reset"] = function(s) s.release_pause_admission() end,
		["a restart"] = function(s) s.stop(); s.start() end,
	}) do
		helpers.it("is withdrawn by " .. label, function()
			proven(function(subject, guard)
				withdraw(subject)
				helpers.assert_true(not guard())
			end)
		end)
	end

	helpers.it("is withheld while a save is running", function()
		proven(function(subject, guard, ctx)
			local during
			ctx.on.publish = function() during = guard() end
			subject.set_action("secondary_b", "paste")
			helpers.assert_eq(during, false)
		end)
	end)
end)

return true
