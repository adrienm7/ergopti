--- tests/unit/shortcuts/engine/keyboard/test_keyboard_shortcuts_clear_refused.lua

--- ==============================================================================
--- MODULE: Clearing A Refused Shortcut
--- DESCRIPTION:
--- A shortcut macOS refused to register can still be set to None.
---
--- ROOT CAUSE ENCODED:
--- Choosing None on a started layer first released delivery of the slot's live
--- chord. A refused slot holds no chord, the release answered false, and the
--- edit was refused: the shortcut the user wanted gone stayed assigned and was
--- retried again.
--- ==============================================================================

local helpers = require("tests.helpers")
local desk = require("tests.unit.shortcuts.engine.keyboard.keyboard_shortcuts_desk")

helpers.describe("keyboard shortcuts: clearing a slot that never registered", function()
	helpers.it("saves None and stops retrying it", function()
		desk.run({ store = { secondary_a = "copy" } }, function(subject, ctx)
			ctx.bind_refuses = true
			helpers.assert_eq(subject.start(), true)
			helpers.assert_eq(subject.is_slot_bound("secondary_a"), false)
			helpers.assert_eq(subject.set_action("secondary_a", "none"), true)
			helpers.assert_eq(ctx.store.secondary_a, "none")
			helpers.assert_eq(subject.get_action("secondary_a"), "none")
			local binds = #ctx.binds
			helpers.assert_eq(subject.bind_pending(false), true)
			helpers.assert_eq(#ctx.binds, binds, "a cleared slot is not retried")
			helpers.assert_eq(subject.pending_slots(), {})
		end)
	end)
end)

return true
