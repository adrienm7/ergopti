--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_kept_variants.lua

--- ==============================================================================
--- MODULE: Variants Kept When A Later One Cannot Be Had
--- DESCRIPTION:
--- A request for several variants that stops early (the backend failed or
--- refused the next call) keeps what it received on offer and stops saying that
--- more is coming.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local ANSWER = "et à toutes"
local TOGETHER = { ["llm.profiles.num_predictions"] = 2 }
-- The API backend is asked one variant at a time; the local one for all at once.
local IN_TURN = { ["llm.profiles.num_predictions"] = 2, ["llm.models.selected"] = "api" }

--- Asserts the first answer is what stays on offer, with nothing more expected.
local function assert_kept(w)
	helpers.assert_eq(w.rows(), { ANSWER })
	helpers.assert_eq({ w.shows[#w.shows].rows, w.shows[#w.shows].loading }, { { ANSWER }, false })
	helpers.assert_eq(w.engine.is_predicting(), false)
end

World.it("keeps the first variant when every later call fails", { preferences = IN_TURN }, function(w)
	w.engine.predict("Bonjour à tous ")
	w.last().done(ANSWER)
	local failed = 1
	while #w.chats > failed do
		failed = failed + 1
		w.chats[failed].done(nil, "HTTP 500")
	end
	helpers.assert_true(failed > 1, "a second variant was asked for")
	assert_kept(w)
end)

for name, preferences in pairs({ ["sent together"] = TOGETHER, ["sent in turn"] = IN_TURN }) do
	World.it("keeps the first variant when the backend refuses the next one, " .. name, { preferences = preferences },
		function(w)
			w.on.chat = function() if #w.chats > 1 then return false end end
			w.engine.predict("Bonjour à tous ")
			w.chats[1].done(ANSWER)
			helpers.assert_true(w.logged("warn", "could not be dispatched: backend unavailable.") > 0)
			assert_kept(w)
		end)
end
