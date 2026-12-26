--- tests/unit/hotstrings/engine/matcher/test_idle_delay_bounds.lua

--- ==============================================================================
--- MODULE: A Huge Idle Delay (macOS)
--- DESCRIPTION:
--- Lua 5.4 has integers, so a very long idle delay in seconds, converted to
--- milliseconds, could wrap round and reset the word after any pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local Delay = helpers.load_with_stubs("hotstrings.engine.matcher.delay_rules")

helpers.describe("shared.delay_rules: an idle delay beyond 64-bit milliseconds", function()
	helpers.it("never wraps round into a short delay", function()
		helpers.assert_eq(Delay.idle_resets_word(0, 1000000, 9223372036854776, 0), false)
		helpers.assert_eq(Delay.idle_resets_word(0, 1000000, 9223372036854775, 0), false)
		helpers.assert_eq(Delay.idle_resets_word(0, 9223372036854775000, 9223372036854775, 0), true)
		helpers.assert_eq(Delay.idle_resets_word(0, 9223372036854774999, 9223372036854775, 0), false)
	end)
end)
