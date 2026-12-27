--- tests/unit/gestures/engine/actions/typing/test_lookup_reentry.lua

--- ==============================================================================
--- MODULE: Dictionary Lookup Met by a Pause
--- DESCRIPTION:
--- A pause inside a native step of a lookup or of its cleanup, and what a
--- finished lookup leaves to the next one.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = require("tests.support.gestures.typing_fixture").it

local GESTURES = "gestures"

helpers.describe("a lookup click discarded inside another pause", function()
	it("does not count as settled when its discard is refused", { aux_pause_on_query = 3 }, function(w)
		local discard = w.input.discard_mouse_event
		w.input.discard_mouse_event = function() return false end
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		local inside
		w.input.discard_mouse_event = function()
			w.input.discard_mouse_event = discard
			inside = w.actions.force_cleanup(GESTURES)
			return false
		end
		helpers.assert_eq(w.actions.force_cleanup(GESTURES), false)
		helpers.assert_eq(inside, true)
		helpers.assert_true(w.actions.force_cleanup(GESTURES))
	end)
end)

helpers.describe("a finished lookup", function()
	--- Counts how often a lookup asks whether its feature is paused.
	local function questions(w)
		local ask, count = w.aux.is_paused, 0
		w.aux.is_paused = function(...) count = count + 1; return ask(...) end
		local done = w.actions.trigger_lookup()
		w.aux.is_paused = ask
		return count, done
	end

	it("leaves nothing for the next one to settle", function(w)
		local first, done = questions(w)
		helpers.assert_eq(done, true)
		helpers.assert_eq({ questions(w) }, { first, true })
		w.controls.mouse_read_mode = "nil"
		helpers.assert_eq(w.actions.trigger_lookup(), false)
		w.controls.mouse_read_mode = nil
		helpers.assert_eq({ questions(w) }, { first, true })
	end)
end)

helpers.describe("the pause of an unknown feature", function()
	it("closes neither known one", function(w)
		w.actions.force_cleanup("mutated")
		helpers.assert_eq(w.actions.trigger_lookup(GESTURES), true)
		helpers.assert_eq(w.actions.trigger_lookup("shortcut_bindings"), true)
	end)
end)
