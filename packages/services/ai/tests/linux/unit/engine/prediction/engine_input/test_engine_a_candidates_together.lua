--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_candidates_together.lua

--- ==============================================================================
--- MODULE: Variants Asked All At Once
--- DESCRIPTION:
--- The local backend is asked every variant together: each call carries the
--- user's temperature, an empty one is replaced once, a refused key ends the
--- request, and calls that all fail leave nothing on screen.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local TWO = { ["llm.profiles.num_predictions"] = 2, ["llm.generation.temperature"] = 0.45 }

--- Sends one request and returns the world's chats.
local function ask(w)
	w.engine.predict("Bonjour à tous ")
	helpers.assert_eq(#w.chats, 2, "both variants are asked at once")
	return w.chats
end

World.it("sends the user's temperature, in single-line mode", { preferences = TWO }, function(w)
	local chats = ask(w)
	helpers.assert_eq({ chats[1].opts.temperature, chats[1].opts.line_mode }, { 0.45, true })
end)

World.it("replaces an empty variant by one call, not two", { preferences = TWO }, function(w)
	local chats = ask(w)
	chats[1].done("")
	helpers.assert_eq(#w.chats, 3)
	chats[2].done("et à toutes")
	w.chats[3].done("mes chers amis")
	helpers.assert_eq(w.rows(), { "et à toutes", "mes chers amis" })
end)

World.it("asks nothing more once the key was refused", { preferences = TWO }, function(w)
	local chats = ask(w)
	chats[1].done(nil, "HTTP 401: unauthorized")
	w.assert_logged("warn", "Prediction stopped: the credential was refused (no retry).")
	chats[2].done(nil, "HTTP 401: unauthorized")
	helpers.assert_eq(#w.chats, 2)
	helpers.assert_eq({ w.rows(), w.engine.is_predicting(), w.visible }, { {}, false, false })
end)

World.it("ends with nothing on screen when every call failed", { preferences = TWO }, function(w)
	ask(w)
	local failed = 0
	while #w.chats > failed do
		failed = failed + 1
		w.chats[failed].done(nil, "HTTP 500")
	end
	helpers.assert_eq({ w.rows(), w.engine.is_predicting(), w.visible }, { {}, false, false })
end)
