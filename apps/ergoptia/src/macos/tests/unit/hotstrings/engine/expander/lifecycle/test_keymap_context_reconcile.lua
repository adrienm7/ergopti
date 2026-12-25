--- tests/unit/hotstrings/engine/expander/lifecycle/test_keymap_context_reconcile.lua

--- ==============================================================================
--- MODULE: Keymap Context Reconciliation
--- DESCRIPTION:
--- What happens off the keyboard tap after the typed context was lost: how the
--- log names a focus change, that a preview missed meanwhile is replayed once,
--- that one reconciliation timer is armed at a time and that a lost key forgets
--- the private mark.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.keymap_reconcile_world")

helpers.describe("keymap context reconciliation", function()
	helpers.it("reports a focus change quietly, not as missed keys", function()
		Fixture.with(function(w)
			w.change_window()
			w.press("a")
			helpers.assert_eq(w.logged("debug", "invalidated after a focus transition"), 1)
			helpers.assert_eq(w.logged("warn", "keystrokes were missed"), 0)
			w.lose_keys()
			w.press("b")
			helpers.assert_eq(w.logged("warn", "keystrokes were missed"), 1)
		end)
	end)

	helpers.it("replays a preview missed while closed, once", function()
		Fixture.with(function(w)
			w.previews = 0
			w.available = false
			w.lose_keys()
			w.on_reconcile = function() w.available = true end
			w.press("a")
			helpers.assert_eq(w.previews, 2, "the keystroke, then the replay")
			w.lose_keys()
			w.press("b")
			helpers.assert_eq(w.previews, 3, "nothing was missed the second time")
		end)
	end)

	helpers.it("owes no preview to a later driver action once it was replayed", function()
		Fixture.with(function(w)
			local finish_action = w.start_action()
			w.press("x")
			w.available = false
			w.lose_keys()
			w.on_reconcile = function() w.available = true end
			w.press("a")
			local shown = w.previews
			finish_action()
			helpers.assert_eq(w.previews, shown)
		end)
	end)

	helpers.it("keeps the newer timer when an older one settles late", function()
		Fixture.with(function(w)
			local armed = w.hold_timers()
			local function focus() w.change_window(); w.press("a") end
			focus()
			helpers.assert_eq(#armed, 1)
			armed[1].handle.timer = nil
			focus()
			helpers.assert_eq(#armed, 2)
			armed[1].observer()
			focus()
			helpers.assert_eq(#armed, 2, "the second timer is still the pending one")
		end)
	end)

	helpers.it("forgets the private mark after a lost key", function()
		Fixture.with(function(w)
			w.state.llm_private_mark = "secret"
			w.in_game = true
			w.lose_keys()
			w.press("a")
			helpers.assert_eq(w.state.llm_private_mark, "")
		end)
	end)
end)
