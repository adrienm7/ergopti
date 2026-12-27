--- tests/unit/keyboard/engine/guardian_recovery/test_quit_from_failed_disable.lua

--- ==============================================================================
--- MODULE: A Quit From The Answer Of A Failed Disable
--- DESCRIPTION:
--- A disable that failed, and whose way back failed too, starts a recovery once its
--- caller was answered. A caller that quits from that answer leaves nothing to start.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")

helpers.describe("a caller that quits when its disable failed", function()
	helpers.it("ends the bridge before any recovery looks at the script", function()
		fixture.with_remap({}, function(remap, calls)
			calls.disable_persist_failures_remaining = 1
			calls.token_failures_remaining = 1
			local queries, answers = 0, {}
			remap.set_enabled(false, function(ok)
				answers[#answers + 1] = ok
				helpers.assert_eq(remap.shutdown("quit"), true)
				calls.shortcuts.is_paused = function() queries = queries + 1; return false end
			end)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1], false)
			helpers.assert_eq(queries, 0)
		end)
	end)
end)
