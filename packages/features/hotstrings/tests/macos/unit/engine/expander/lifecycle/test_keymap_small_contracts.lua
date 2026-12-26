--- tests/unit/hotstrings/engine/expander/lifecycle/test_keymap_small_contracts.lua

--- ==============================================================================
--- MODULE: Keymap Settings And Forwarding
--- DESCRIPTION:
--- What the keymap answers for the settings the menu writes, the refusals it
--- reports and the calls it hands to its registry and AI bridge.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.hotstrings.keymap_reconcile_world")

helpers.describe("keymap settings", function()
	helpers.it("waits two seconds by default for the magic key", function()
		Fixture.with(function(w)
			helpers.assert_eq(w.keymap.DELAYS_DEFAULT.STAR_TRIGGER, 2.0)
		end)
	end)

	helpers.it("asks every base-delay owner and keeps the old delay when one refuses", function()
		Fixture.with(function(w)
			local asked, answer = 0, true
			w.keymap.on_base_delay_change(function() asked = asked + 1 return answer end)
			helpers.assert_eq(w.keymap.set_base_delay(1), true)
			helpers.assert_eq(asked, 1)
			helpers.assert_eq(w.state.BASE_DELAY_SEC, 1)
			answer = false
			helpers.assert_eq(w.keymap.set_base_delay(2), false)
			helpers.assert_eq(w.state.BASE_DELAY_SEC, 1)
			helpers.assert_throws(function() w.keymap.on_base_delay_change("observer") end)
		end)
	end)

	helpers.it("accepts typed-language settings that are absent or a table", function()
		Fixture.with(function(w)
			helpers.assert_eq(w.keymap.set_language_settings(nil), true)
			helpers.assert_eq(w.keymap.set_language_settings({}), true)
			helpers.assert_eq(w.keymap.set_language_settings("en"), false)
		end)
	end)

	helpers.it("says why a setting was refused", function()
		Fixture.with(function(w)
			helpers.assert_eq(w.keymap.set_tap_hold_resets_word("yes"), false)
			helpers.assert_eq(w.logged("error", "Tap-hold reset refused: 'yes' is not a boolean."), 1)
			w.refuse_revoke = true
			helpers.assert_eq(w.keymap.set_delay("rolls", 1), false)
			helpers.assert_eq(w.logged("error", "Delay change refused because the active hotstring preview"), 1)
		end)
	end)

	helpers.it("follows the navigation layer in and out, and no other signal", function()
		Fixture.with(function(w)
			local Sentinels = require("hotstrings.engine.expander.control_sentinels")
			w.keymap.observe_tap_hold_signal(Sentinels.NAV_LAYER_ENTERED)
			helpers.assert_eq(w.state.nav_layer_active, true)
			w.keymap.observe_tap_hold_signal("another signal")
			helpers.assert_eq(w.state.nav_layer_active, true)
			w.keymap.observe_tap_hold_signal(Sentinels.NAV_LAYER_EXITED)
			helpers.assert_eq(w.state.nav_layer_active, false)
		end)
	end)

	helpers.it("needs a named recording field", function()
		Fixture.with(function(w)
			helpers.assert_throws(function() w.keymap.set_recording_field("", true) end)
			helpers.assert_throws(function() w.keymap.set_recording_field(3, true) end)
			helpers.assert_eq(w.keymap.is_recording_field_held(), false)
		end)
	end)
end)

helpers.describe("keymap forwarding", function()
	helpers.it("offers the registry's deferred sort and the bridge's AI settings", function()
		Fixture.with(function(w)
			w.keymap.defer_sort()
			w.keymap.flush_sort()
			w.keymap.set_llm_nav_modifiers("alt")
			helpers.assert_eq(w.forwarded, { "nav", "alt" })
			w.keymap.set_llm_inline_autotype(true)
			helpers.assert_eq(w.forwarded, { "inline", true })
		end)
	end)

	helpers.it("answers true for a custom end character it added", function()
		Fixture.with(function(w)
			helpers.assert_eq(w.keymap.add_custom_terminator("custom_tilde", "~", "Tilde", false), true)
			helpers.assert_eq(w.keymap.add_custom_terminator("", "", "", false), false)
		end)
	end)
end)
