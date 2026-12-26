--- tests/unit/ai/engine/remote/test_bug_remote_late_summary_counts.lua

--- ==============================================================================
--- MODULE: the sequential summary counts each candidate twice
--- DESCRIPTION:
--- The summary line tells how many candidates a prediction request received.
--- The sequential strategy shares one statistics table with the request it
--- sends, and both insert the prediction, so two answers read as four.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.remote_late_fixture")

helpers.describe("the sequential summary", function()

	helpers.it("counts one candidate per answer", function()
		local w = Fixture.new()
		w.load_engine()
		w.use(Fixture.entry())
		w.api.fetch_sequential("Hello", "Hello", nil, 0, 20, 2, { id = "s", batch = false, system_single = "Base." },
			function() end, function() end, nil, nil, nil, function() return 0 end)
		w.sent[1].answer(Fixture.chat_answer("alpha beta gamma"))
		w.sent[2].answer(Fixture.chat_answer("delta epsilon zeta"))
		w.assert_logged("info", "[sequential]: demandées=2, candidates=2, doublons=0, retenues=2")
	end)
end)
