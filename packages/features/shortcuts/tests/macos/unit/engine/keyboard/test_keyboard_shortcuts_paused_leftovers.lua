--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_paused_leftovers.lua

--- ==============================================================================
--- MODULE: Keyboard Shortcuts Around Refusals And Lifecycle Leftovers
--- DESCRIPTION:
--- A refused slot binds nothing once it has no action, or while a pause whose
--- stop raised still holds the layer; a stop forgets the refusals; a save in
--- progress is left alone by the AI switch and candidate refusals release all.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

--- Starts a layer whose named chords are all refused, then lets them bind.
local function refused_once(store, scenario)
	desk.run({ store = store }, function(subject, ctx)
		ctx.bind_refuses = true
		helpers.assert_eq(subject.start(), true)
		ctx.bind_refuses = false
		scenario(subject, ctx)
	end)
end

helpers.describe("keyboard shortcuts: refusals left behind", function()
	helpers.it("forgets them at a stop", function()
		refused_once({ secondary_a = "copy" }, function(subject)
			helpers.assert_eq(subject.stop(), true)
			helpers.assert_eq(subject.pending_slots(), {})
		end)
	end)

	helpers.it("binds nothing for a slot whose action was withdrawn", function()
		refused_once({ secondary_a = "copy" }, function(subject, ctx)
			subject.get_assignments().secondary_a = nil
			local binds = #ctx.binds
			helpers.assert_eq(subject.bind_pending(), true)
			helpers.assert_eq(#ctx.binds, binds)
		end)
	end)

	helpers.it("binds nothing while a pause whose stop raised holds the layer", function()
		desk.run({ store = { secondary_a = "copy", physical_ctrl_KeyJ = "paste" } }, function(subject, ctx)
			local hook = package.loaded["shortcuts.adapters.physical_shortcut_hook"]
			local build, raising = hook.new, false
			hook.new = function(model)
				local owner = build(model)
				local stop = owner.stop
				owner.stop = function()
					if raising then error("native physical stop raised") end
					return stop()
				end
				return owner
			end
			ctx.bind_refuses = true
			helpers.assert_eq(subject.start(), true)
			ctx.bind_refuses = false
			ctx.on.bind = function()
				ctx.on.bind = nil
				raising = true
				helpers.assert_eq(pcall(subject.pause), false)
				raising = false
			end
			subject.bind_pending()
			helpers.assert_true(subject.pending_slots().secondary_a ~= nil)
			local binds = #ctx.binds
			helpers.assert_eq(subject.bind_pending(), false)
			helpers.assert_eq(#ctx.binds, binds)
		end)
	end)
end)

helpers.describe("keyboard shortcuts: work in progress", function()
	helpers.it("rearms no AI hotkey while an edit is being saved", function()
		desk.run({ store = { secondary_a = "llm_generate_prediction" } }, function(subject, ctx)
			helpers.assert_eq(subject.start(), true)
			local armed
			ctx.on.publish = function()
				ctx.consulted = {}
				helpers.assert_eq(subject.refresh_ai_arming(), true)
				armed = ctx.consulted
			end
			helpers.assert_eq(subject.set_action("secondary_b", "paste"), true)
			helpers.assert_eq(armed, {})
		end)
	end)

	helpers.it("releases the physical owner itself when only the lifecycle moved", function()
		desk.run({ store = { physical_ctrl_KeyJ = "copy" } }, function(subject, ctx)
			ctx.on.physical_start = function() subject.release_pause_admission() end
			helpers.assert_eq(subject.start(), false)
			helpers.assert_eq(ctx.physical_stops, 3)
		end)
	end)
end)
