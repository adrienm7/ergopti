--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_word_limit.lua

--- ==============================================================================
--- MODULE: The Word Limit A Prompt Is Given
--- DESCRIPTION:
--- The menu's maximum word count reaches the model as that number, one word
--- included; zero means no limit.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

for limit, expected in pairs({ [0] = "AT MOST unlimited words", [1] = "AT MOST 1 words", [7] = "AT MOST 7 words" }) do
	World.it("asks for " .. expected, { preferences = { ["llm.profiles.active"] = "basic",
		["llm.generation.max_words"] = limit } }, function(w)
		w.engine.predict("Bonjour à tous ")
		local system = w.last().messages[1].content
		helpers.assert_true(system:find(expected, 1, true) ~= nil, system)
	end)
end
