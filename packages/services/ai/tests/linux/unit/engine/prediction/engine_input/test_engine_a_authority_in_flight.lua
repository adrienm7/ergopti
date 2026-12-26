--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_authority_in_flight.lua

--- ==============================================================================
--- MODULE: A Request Whose Engine Lost Its Authority
--- DESCRIPTION:
--- Nothing of a request is drawn once the engine is closed or a settings
--- transaction holds it, a withdrawn partial judges no display, and live mode
--- names the count it will ask for.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local STREAMED = { ["llm.display.streaming"] = true }





-- ===============================
-- ===============================
-- ======= 1/ Late Answers =======
-- ===============================
-- ===============================

for name, ending in pairs({
	["the engine closed"] = function(w) w.close() end,
	["a settings transaction began"] = function(w) w.take_scope() end,
}) do
	World.it("draws nothing that arrives after " .. name, { preferences = STREAMED }, function(w)
		w.engine.predict(WORD, EDITOR)
		ending(w)
		local shows = #w.shows
		w.last().delta(ANSWER)
		w.last().done(ANSWER)
		helpers.assert_eq(#w.shows, shows)
		helpers.assert_eq(#w.offered, 0)
	end)
end

World.it("judges the display once when a failed attempt withdraws its partial", { preferences = STREAMED },
	function(w)
		w.engine.predict(WORD, EDITOR)
		w.last().delta(ANSWER)
		helpers.assert_eq(w.display.shown, 1)
		w.last().done(nil, "HTTP 500")
		helpers.assert_eq(w.rows(), {})
		helpers.assert_eq(w.display.shown, 1, "an empty wait is no display to judge")
	end)





-- ==================================
-- ==================================
-- ======= 2/ The Live Notice =======
-- ==================================
-- ==================================

for name, case in pairs({
	["the binding's count"] = { value = "basic|2", count = 2 },
	["the menu's count"] = { value = "basic", count = 3 },
}) do
	World.it("announces live mode with " .. name, { preferences = { ["llm.profiles.num_predictions"] = 3 } },
		function(w)
			w.engine.toggle_live(case.value)
			local label = w.profile_settings.menu_label(w.profile_settings.resolve_id("basic"), case.count)
			helpers.assert_eq(w.notices, { (w.text("llm.live.on"):gsub("{1}", function() return label end)) })
		end)
end
