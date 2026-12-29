--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_offer_succession.lua

--- ==============================================================================
--- MODULE: One Offer After Another
--- DESCRIPTION:
--- A screen reading runs for seconds, so another offer can come and go before
--- its answers do. Each offer is reported once, none hides the next one, and an
--- offer that settled leaves no request behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Captures = require("tests.support.ai.engine.capture_world")
local Writer = require("core.text.engine.toml_codec.writer")

local WORD = "Bonjour à tous "
local EDITOR = { app_id = "kate" }
local LIVE = { preferences = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.after_hotstring"] = true } }

local function region(w)
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	return w.captures[#w.captures]
end

--- Ends a capture with a readable picture; returns the vision request it sent.
local function captured(w, capture)
	local real = Writer.read_classified
	Writer.read_classified = function() return "image-bytes", "ok" end
	local ok, err = pcall(capture.done, { status = "ok", scaled = true })
	Writer.read_classified = real
	if not ok then error(err, 0) end
	return w.vision_sends[#w.vision_sends]
end

--- Answers every request sent from now on until the offer settles.
local function answer_all(w, answered, text)
	while #w.chats > answered do
		answered = answered + 1
		w.chats[answered].done(text)
	end
end

--- Reads the screen up to its answers on offer.
local function screen_answers(w)
	captured(w, region(w)).done("SCREEN:\nUn message d'erreur")
	answer_all(w, 0, "ANSWER: D'accord")
	helpers.assert_true(#w.rows() > 0, "the answers are on offer")
end

Captures.it("reports the screen's answers although a prediction was offered during the capture", {}, function(w)
	local capture = region(w)
	w.engine.predict(WORD, EDITOR)
	w.last().done("encore une fois")
	helpers.assert_eq(#w.offered, 1)
	captured(w, capture).done("SCREEN:\nUn message d'erreur")
	answer_all(w, 1, "ANSWER: D'accord")
	helpers.assert_eq(#w.offered, 2)
	helpers.assert_eq(w.offered[2].context.profile, "llm_screen_region")
end)

Captures.it("keeps the screen reading's tooltip when live mode is switched off under it", LIVE, function(w)
	helpers.assert_eq(w.engine.set_live("basic"), true)
	local capture = region(w)
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), true)
	w.scheduler.test.advance(0)
	w.last().done("Bonjour à toutes et à tous")
	helpers.assert_eq(w.offered[1].context.live, true)
	captured(w, capture)
	local hides = w.hides
	helpers.assert_eq(w.engine.stop_live("test", false), true)
	helpers.assert_eq(w.hides, hides)
end)

Captures.it("lets a settings transaction copy the engine once the screen's answers are on offer", {}, function(w)
	screen_answers(w)
	w.take_scope()
	helpers.assert_eq(w.engine.configuration_snapshot(w.scope), { enabled = true })
end)

Captures.it("types no screen answer into a field nobody could identify", { world = { focus = "" } }, function(w)
	screen_answers(w)
	helpers.assert_eq(w.engine.accept(1), false)
	helpers.assert_eq(#w.typed, 0)
end)
