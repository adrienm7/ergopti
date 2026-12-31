--- tests/unit/hotstrings/engine/expander/owners/test_engine_state_defaults.lua

--- ==============================================================================
--- MODULE: Typing Engine Neutral Defaults
--- DESCRIPTION:
--- What a bare engine state does before the menu seeds it, how long a kept
--- buffer is guarded by default and what an unreadable magic-key data file says.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("typing engine neutral defaults", function()
	helpers.it("continues the word on an arrow until the menu says otherwise", function()
		local State = require("hotstrings.engine.expander.state")
		local state = State.new({ trigger_char = "*", expansion_delay = 0.4 }, {})
		helpers.assert_eq(state.arrow_resets_word, false)
		helpers.assert_eq(state.shortcut_resets_word, false)
		helpers.assert_eq(state.tap_hold_resets_word, false)
		helpers.assert_eq(state.backspace_restore_enabled, false)
		helpers.assert_eq(state.typed_sums_enabled, false, "no sum is typed before the setting is read")
	end)

	helpers.it("guards a kept buffer for three tenths of a second by default", function()
		helpers.with_fresh_modules({ "hotstrings.engine.expander.state", "core.events.timer_scheduler" }, function()
			package.loaded["core.events.timer_scheduler"] = { hotstring_time = function() return 10 end }
			local State = require("hotstrings.engine.expander.state")
			local state = State.new({ trigger_char = "*", expansion_delay = 0.4 }, {})
			helpers.assert_eq(state.suppress_rescan_keep_buffer(), true)
			helpers.assert_eq(state.no_rescan_until, 10.3)
			helpers.assert_eq(state.no_rescan_keeps_buffer, true)
			state.suppress_rescan_keep_buffer(2)
			helpers.assert_eq(state.no_rescan_until, 12)
		end)
	end)

	helpers.it("says which magic-key data file it cannot read", function()
		local NAME = "hotstrings.engine.magic_key_display"
		helpers.with_fresh_modules({ NAME, "core.fs.adapters.json_codec" }, function()
			package.loaded["core.fs.adapters.json_codec"] = { decode_file = function() return nil, "torn" end }
			local ok, failure = pcall(require(NAME).rules)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(failure, "magic key rules: hotstrings/data/magic_key.json is unreadable: torn")
		end)
	end)
end)
