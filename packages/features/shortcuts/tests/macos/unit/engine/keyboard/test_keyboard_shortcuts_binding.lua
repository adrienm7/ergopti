--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_binding.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcut Binding And Delivery
--- DESCRIPTION:
--- What a start acquires, what a press of each chord runs, and what a refusal,
--- a pause or a stop leaves: no chord delivers after its owner withdrew, and
--- every refusal is named.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

local CTRL_A, CTRL_B = "Ctrl+A", "Ctrl+B"
local TWO = { secondary_a = "copy", secondary_b = "paste" }

local function two()
	return { store = { secondary_a = "copy", secondary_b = "paste" } }
end





-- ===========================
-- ===========================
-- ======= 1/ Delivery =======
-- ===========================
-- ===========================

helpers.describe("keyboard shortcuts: a press", function()
	helpers.it("runs the slot's action under its binding id, and says it was handled", function()
		desk.run(two(), function(subject, ctx)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(desk.bound(ctx, CTRL_A).callback(), true)
			helpers.assert_eq(ctx.executed, { { "copy", "keyboard__secondary_a" } })
			helpers.assert_true(desk.logged(ctx, "debug: Keyboard shortcut fired: secondary_a → copy."))
			helpers.assert_eq(ctx.callback_labels, { "Configurable shortcut 'secondary_a'" })
			helpers.assert_true(subject.is_slot_bound("secondary_a"))
			helpers.assert_eq(subject.is_slot_bound("secondary_odd_one"), false)
			helpers.assert_true(desk.logged(ctx,
				"done: Bound " .. subject.get_slot_label("secondary_a") .. " → copy."))
		end)
	end)

	helpers.it("answers not handled when the action refuses or raises", function()
		desk.run(two(), function(subject, ctx)
			subject.start()
			ctx.execute_answer = nil
			helpers.assert_eq(desk.bound(ctx, CTRL_A).callback(), false)
			helpers.assert_true(desk.logged(ctx,
				"error: Configurable shortcut 'secondary_a' was not handled by action 'copy'."))
			ctx.logs, ctx.execute_raises = {}, true
			helpers.assert_eq(desk.bound(ctx, CTRL_A).callback(), false)
			helpers.assert_eq(desk.problems(ctx), {}, "the logger's callback wrapper reports a raise")
		end)
	end)

	helpers.it("ignores a press of a slot set to None, and of a stopped layer", function()
		desk.run(two(), function(subject, ctx)
			subject.start()
			local press = desk.bound(ctx, CTRL_A).callback
			helpers.assert_eq(subject.set_action("secondary_a", "none"), true)
			helpers.assert_eq(press(), false)
			helpers.assert_true(desk.logged(ctx,
				"debug: Ignored inactive configurable shortcut slot 'secondary_a'."))
			helpers.assert_eq(subject.stop(), true)
			helpers.assert_eq(desk.bound(ctx, CTRL_B).callback(), false)
			helpers.assert_eq(#ctx.executed, 0)
		end)
	end)

	helpers.it("binds a Caps Lock slot through its own factory and notes the delivery", function()
		desk.run({ store = { secondary_capslock = "copy" },
			keys = { { id = "capslock", label = "Caps" } } }, function(subject, ctx)
			subject.start()
			local record = ctx.binds[1]
			helpers.assert_eq(record.kind, "capslock")
			local Evidence = require("keyboard.engine.keys.capslock_chord_evidence")
			local real, noted = Evidence.note_delivery, 0
			Evidence.note_delivery = function() noted = noted + 1 end
			record.callback()
			Evidence.note_delivery = real
			helpers.assert_eq(noted, 1)
		end)
	end)

	helpers.it("binds other slots through the ordinary factory, without a Caps Lock note", function()
		desk.run(two(), function(subject, ctx)
			local Evidence = require("keyboard.engine.keys.capslock_chord_evidence")
			local real, noted = Evidence.note_delivery, 0
			Evidence.note_delivery = function() noted = noted + 1 end
			subject.start()
			helpers.assert_eq(desk.bound(ctx, CTRL_A).kind, "bind")
			desk.bound(ctx, CTRL_A).callback()
			Evidence.note_delivery = real
			helpers.assert_eq(noted, 0)
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Refusals =======
-- ===========================
-- ===========================

helpers.describe("keyboard shortcuts: a refused slot", function()
	for label, case in pairs({
		["its registrar's reason"] = { refuses = CTRL_A, refusal = "held elsewhere", why = "held elsewhere" },
		["no reason at all"] = { refuses = CTRL_A, why = "the registrar returned no handle" },
		["a raise"] = { raises = CTRL_A, why = "its registration raised" },
	}) do
		helpers.it("keeps the others and records " .. label, function()
			desk.run(two(), function(subject, ctx)
				ctx.bind_refuses, ctx.bind_raises, ctx.refusal = case.refuses, case.raises, case.refusal
				helpers.assert_eq(subject.start(), true)
				helpers.assert_eq(subject.pending_slots(), { secondary_a = case.why })
				helpers.assert_true(subject.is_slot_bound("secondary_b"))
				helpers.assert_true(desk.logged(ctx, "warn: Shortcut " .. CTRL_A
					.. " (slot 'secondary_a') could not be registered (" .. case.why
					.. "); the other shortcuts stay active and it is retried."))
				if case.raises then
					helpers.assert_true(desk.logged(ctx,
						"error: Binding slot 'secondary_a' (chord: Ctrl+A) raised: "))
				end
				helpers.assert_true(desk.logged(ctx,
					"success: Keyboard shortcuts started (1 active binding(s), 1 waiting for a retry)."))
				helpers.assert_eq(ctx.timers[1].delay, 1, "a retry series starts")
			end)
		end)
	end

	helpers.it("arms no retry when every slot registered", function()
		desk.run(two(), function(subject, ctx)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(#ctx.timers, 0)
			helpers.assert_true(desk.logged(ctx,
				"success: Keyboard shortcuts started (2 active binding(s), 0 waiting for a retry)."))
		end)
	end)

	helpers.it("answers a copy of the pending slots", function()
		desk.run(two(), function(subject, ctx)
			ctx.bind_refuses = CTRL_A
			subject.start()
			subject.pending_slots().secondary_a = nil
			helpers.assert_true(subject.pending_slots().secondary_a ~= nil)
		end)
	end)

	helpers.it("refuses a whole configuration edit when one of its chords is refused", function()
		desk.run(two(), function(subject, ctx)
			ctx.bind_refuses = CTRL_A
			helpers.assert_eq(subject.start({ shortcuts = { keyboard = TWO } }), false)
			helpers.assert_eq(subject.is_started(), false)
			helpers.assert_true(desk.logged(ctx,
				"error: Keyboard shortcuts candidate refused after slot 'secondary_a'."))
			helpers.assert_eq(next(ctx.live), nil, "no half-bound configuration stays")
		end)
	end)
end)

helpers.describe("keyboard shortcut bindings: the emoji combination of macOS", function()
	local CHORD = require("tests.support.shortcuts.user_slots").EMOJI_CHORD

	helpers.it("opens the picker of Ergopti from a fresh install", function()
		desk.run({ shipped = true }, function(subject, ctx)
			helpers.assert_eq(subject.start(), true)
			local bound = desk.bound(ctx, CHORD)
			helpers.assert_true(bound ~= nil, "macOS never sees the chord")
			bound.callback()
			helpers.assert_eq(ctx.executed, { { "emoji_picker", "keyboard__primary_secondary_space" } })
		end)
	end)

	helpers.it("goes back to macOS once its row is deleted", function()
		desk.run({ shipped = true, store = { primary_secondary_space = "none" } }, function(subject, ctx)
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(desk.bound(ctx, CHORD), nil)
		end)
	end)
end)

return true
