--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_explicit_never_held.lua

--- ==============================================================================
--- MODULE: What The User Asks For Is Never Held
--- DESCRIPTION:
--- The minimum interval between two requests paces the predictions typing asks
--- for. A shortcut or a typed trigger is the user asking: it goes out at once,
--- right after another request included, as on Windows and macOS.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local WORD = "Bonjour à tous "
local EDITOR = { app_id = "kate" }
local PACED = { preferences = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false,
	["llm.trigger.min_request_interval_ms"] = 5000 } }

--- What the user does, and how many requests have left once its typing pause is over.
local ASKS = {
	{ name = "the shortcut", sent = 2, act = function(w) w.engine.trigger_now() end },
	{ name = "the shortcut in a named application", sent = 2, act = function(w) w.engine.trigger_now(EDITOR) end },
	{ name = "a prompt's shortcut", sent = 2, act = function(w) w.engine.trigger_prompt("basic", EDITOR) end },
	{ name = "a typed trigger", sent = 2, act = function(w) w.engine.on_char("/", "Bonjour //", EDITOR) end },
	{ name = "the end of a typed word", sent = 1, act = function(w) w.engine.on_char(" ", WORD, EDITOR) end },
}

for _, case in ipairs(ASKS) do
	World.it((case.sent == 2 and "sends at once for " or "holds back ") .. case.name, PACED, function(w)
		w.engine.predict(WORD, EDITOR)
		w.last().done("encore une fois")
		w.engine.dismiss()
		case.act(w)
		w.scheduler.test.advance(0.3)
		helpers.assert_eq(#w.chats, case.sent)
		helpers.assert_eq(w.engine.is_predicting(), true)
	end)
end
