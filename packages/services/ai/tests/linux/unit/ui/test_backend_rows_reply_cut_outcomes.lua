--- tests/unit/ai/ui/test_backend_rows_reply_cut_outcomes.lua

--- ==============================================================================
--- MODULE: AI Test Reply Preview
--- DESCRIPTION:
--- The reply quoted in the test verdict is cut between characters, so an accented
--- letter at the cut never becomes an invalid byte in the dialog.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.backend_rows_world")

helpers.describe("backend rows: a long test reply", function()
	helpers.it("is cut before an accented letter that would straddle the limit", function()
		World.with_world(function(w)
			local cloud = World.entry("a", "cloud")
			w.entries, w.active = { cloud }, cloud
			w.page()
			w.act("cloud/c-def", "test")
			w.tests[1].done(true, string.rep("a", 119) .. "é and more", 1)
			helpers.assert_eq(w.infos[1][2], "cloud/c-def in 1 ms: " .. string.rep("a", 119) .. "...")
		end)
	end)
end)
