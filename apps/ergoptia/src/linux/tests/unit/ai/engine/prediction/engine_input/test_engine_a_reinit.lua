--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_reinit.lua

--- ==============================================================================
--- MODULE: What A New Initialisation Abandons
--- DESCRIPTION:
--- Initialising the engine again starts from nothing: a paced request, a tone
--- rewrite in flight, an offer and live mode of the previous run all end, and
--- none of their late answers touches the text.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")

local PACED = { preferences = { ["llm.trigger.min_request_interval_ms"] = 500 } }

World.it("sends no request that was still waiting for its turn", PACED, function(w)
	w.engine.predict(w.buffer)
	w.last().done("et à toutes")
	w.engine.dismiss()
	w.engine.predict(w.buffer)
	helpers.assert_eq(#w.chats, 1, "held by the minimum interval")
	w.engine.init(w.ports)
	w.scheduler.test.advance(1)
	helpers.assert_eq(#w.chats, 1)
end)

World.it("types nothing when a tone rewrite of the previous run answers", { world = { buffer = "" } }, function(w)
	helpers.assert_eq(w.engine.shift_tone(Tone.MORE_FORMAL, false), true)
	w.reads[1].done(true, "Salut les amis", nil, "receipt")
	w.engine.init(w.ports)
	w.chats[1].done("REWRITE: Bonjour à tous")
	helpers.assert_eq(w.replacements, {})
	w.engine.shift_tone(Tone.MORE_FORMAL, false)
	helpers.assert_eq(w.cancels, {}, "nothing is in flight anymore")
end)

World.it("starts with no offer and live mode off", {}, function(w)
	helpers.assert_eq(w.engine.set_live("basic"), true)
	w.engine.predict(w.buffer)
	w.last().done("et à toutes")
	w.engine.init(w.ports)
	helpers.assert_eq({ w.engine.get_live(), w.rows(), w.engine.is_predicting() }, { nil, {}, false })
end)
