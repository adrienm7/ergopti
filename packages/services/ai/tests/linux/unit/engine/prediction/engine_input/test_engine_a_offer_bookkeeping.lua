--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_offer_bookkeeping.lua

--- ==============================================================================
--- MODULE: What An Offer Records And Leaves Behind
--- DESCRIPTION:
--- Each new offer is reported once, a streamed partial erases nothing of its
--- own, a pacing timer is forgotten once it ran or was refused, and a mode that
--- ends takes its armed pause with it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local BASE = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false }
local STREAMED = { ["llm.display.streaming"] = true }
local PACED = { ["llm.trigger.min_request_interval_ms"] = 5000 }

--- Sends and settles one request so the next one is held by the pacing timer.
local function held(w)
	w.engine.predict(WORD, EDITOR)
	w.last().done(ANSWER)
	w.engine.dismiss()
	w.scheduler.test.advance(0.1)
	w.engine.predict(WORD, EDITOR)
	helpers.assert_eq(#w.chats, 1, "the second request waits")
end





-- ==========================================
-- ==========================================
-- ======= 1/ What An Offer Reports =========
-- ==========================================
-- ==========================================

World.it("reports the offer of each request, the one replacing a shown offer included", {}, function(w)
	w.engine.predict(WORD, EDITOR)
	w.last().done(ANSWER)
	w.engine.predict(WORD, EDITOR)
	w.last().done("une autre suite")
	helpers.assert_eq(#w.offered, 2)
end)

World.it("erases nothing for a streamed partial, and draws it alone", { preferences = STREAMED }, function(w)
	w.engine.predict(WORD, EDITOR)
	w.last().delta(ANSWER)
	helpers.assert_eq(w.rows(), { ANSWER })
	helpers.assert_eq(w.engine.get_suggestions()[1].deletes, 0)
	w.last().done(ANSWER .. " demain")
	helpers.assert_eq(w.rows(), { ANSWER .. " demain" }, "the partial leaves with the answer")
end)

World.it("erases nothing for the partial of one candidate among several",
	{ preferences = { ["llm.display.streaming"] = true, ["llm.profiles.num_predictions"] = 2 } }, function(w)
		w.engine.predict(WORD, EDITOR)
		w.chats[1].delta(ANSWER)
		helpers.assert_eq(w.rows(), { ANSWER })
		helpers.assert_eq(w.engine.get_suggestions()[1].deletes, 0)
	end)

World.it("judges no display while only the wait is drawn", {}, function(w)
	w.engine.predict(WORD, EDITOR)
	helpers.assert_eq(w.display.shown, 0)
	w.last().done(ANSWER)
	helpers.assert_eq(w.display.shown, 1)
end)

World.it("reports no generation when no candidate could be sent",
	{ preferences = { ["llm.profiles.num_predictions"] = 2 } }, function(w)
		w.on.chat = function() return false end
		w.engine.predict(WORD, EDITOR)
		helpers.assert_eq(#w.generations, 0)
		helpers.assert_eq(w.engine.is_predicting(), false)
	end)





-- ===================================
-- ===================================
-- ======= 2/ The Pacing Timer =======
-- ===================================
-- ===================================

World.it("forgets the pacing timer once it has sent", { preferences = PACED }, function(w)
	held(w)
	w.scheduler.test.advance(5)
	helpers.assert_eq(#w.chats, 2)
	w.last().done(nil, "cancelled")
	helpers.assert_eq(w.engine.note_user_activity("pointer"), false)
end)

World.it("forgets a pacing timer it could not arm", { preferences = PACED }, function(w)
	w.engine.predict(WORD, EDITOR)
	w.last().done(ANSWER)
	w.engine.dismiss()
	local after = w.scheduler.after
	w.scheduler.after = function(delay, fn)
		local handle = after(delay, fn)
		handle.armed = false
		return handle
	end
	w.engine.predict(WORD, EDITOR)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.engine.note_user_activity("pointer"), false)
end)





-- =====================================
-- =====================================
-- ======= 3/ A Mode That Ends =========
-- =====================================
-- =====================================

World.it("withdraws the armed pause when live mode is switched off", { preferences = BASE }, function(w)
	helpers.assert_eq(w.engine.set_live("basic"), true)
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.scheduler.activeCount(), 1)
	w.engine.stop_live("test", false)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
end)

World.it("keeps live mode as it is while a settings transaction holds the engine", { preferences = BASE },
	function(w)
		helpers.assert_eq(w.engine.set_live("basic"), true)
		w.take_scope()
		helpers.assert_eq(w.engine.toggle_live("basic"), false)
		helpers.assert_eq(w.engine.set_live("raw"), false)
		helpers.assert_eq(w.engine.get_live() ~= nil, true)
	end)

World.it("hides nothing more when live mode starts over an idle engine", { preferences = BASE }, function(w)
	local hides = w.hides
	helpers.assert_eq(w.engine.set_live("basic"), true)
	helpers.assert_eq(w.hides, hides)
end)

World.it("names the prompt wherever the notice's translation puts it", { preferences = BASE }, function(w)
	local I18n = require("core.i18n.engine.i18n")
	local real = I18n.get
	I18n.get = function(key, ...)
		if key == "llm.live.on" then return "{1} en direct" end
		return real(key, ...)
	end
	local ok, err = pcall(w.engine.set_live, "basic")
	I18n.get = real
	if not ok then error(err, 0) end
	local label = w.profile_settings.menu_label(w.profile_settings.resolve_id("basic"), 1)
	helpers.assert_eq(w.notices, { label .. " en direct" })
end)
