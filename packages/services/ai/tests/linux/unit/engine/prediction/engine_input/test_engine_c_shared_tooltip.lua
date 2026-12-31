--- tests/unit/ai/engine/prediction/engine_input/test_engine_c_shared_tooltip.lua

--- ==============================================================================
--- MODULE: The Tooltip A Screen Reading And A Prediction Share
--- DESCRIPTION:
--- A reading takes down the tooltip it drew and never a newer prediction's. A
--- capture that ends withdraws the prediction still running; whatever that
--- withdrawal starts or ends meanwhile wins over the reading. An offer drawn after
--- the previous one was withdrawn is announced like any other.
--- ==============================================================================

local helpers = require("tests.helpers")
local Captures = require("tests.support.ai.engine.capture_world")
local World = require("tests.support.prediction_engine_world")
local Writer = require("core.text.engine.toml_codec.writer")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local SCREEN = "SCREEN:\nUn message d'erreur"
local IGNORED = "Screen capture ignored: a newer action or an edit superseded it."

--- Presses the region action: its capture is started and left running.
local function press(w)
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
end

--- Ends the capture of the given rank with a readable image.
local function finish_capture(w, rank)
	local read, path = Writer.read_classified, w.captures[rank].handle.path
	Writer.read_classified = function(asked, ...)
		if asked == path then return "pixels", "ok" end
		return read(asked, ...)
	end
	local ok, err = pcall(w.captures[rank].done, { status = "ok", scaled = true })
	Writer.read_classified = read
	if not ok then error(err, 0) end
end

--- Asserts that the last request's answer is offered and typed when accepted.
local function assert_accepted(w)
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), { ANSWER })
	helpers.assert_eq({ w.engine.accept(1), #w.typed }, { true, 1 })
end





-- =====================================================
-- =====================================================
-- ======= 1/ A Reading That Ends Without Answer =======
-- =====================================================
-- =====================================================

local ENDINGS = {
	["fails"] = function(w) w.vision_sends[1].done(nil, "HTTP 500") end,
	["holds no transcription"] = function(w) w.vision_sends[1].done("désolé") end,
	["ends during a pause"] = function(w)
		w.paused = true
		w.vision_sends[1].done(SCREEN)
		w.paused = false
	end,
	["finds no text model left"] = function(w)
		w.model = false
		w.vision_sends[1].done(SCREEN)
	end,
}

for ending, finish in pairs(ENDINGS) do
	Captures.it("takes its own tooltip down when it " .. ending, {}, function(w)
		press(w)
		finish_capture(w, 1)
		helpers.assert_eq({ #w.vision_sends, w.visible }, { 1, true })
		finish(w)
		helpers.assert_eq({ w.visible, #w.chats }, { false, 0 })
	end)

	Captures.it("leaves a newer prediction its tooltip when it " .. ending, {}, function(w)
		press(w)
		finish_capture(w, 1)
		w.engine.predict(WORD, EDITOR)
		local hides = w.hides
		finish(w)
		helpers.assert_eq({ w.visible, w.hides }, { true, hides })
		assert_accepted(w)
	end)
end





-- ================================================
-- ================================================
-- ======= 2/ A Capture That Ends Meanwhile =======
-- ================================================
-- ================================================

Captures.it("draws its tooltip without hiding one when nothing else runs", {}, function(w)
	press(w)
	local hides = w.hides
	finish_capture(w, 1)
	helpers.assert_eq({ w.hides, w.visible, #w.vision_sends }, { hides, true, 1 })
	w.vision_sends[1].done(SCREEN)
	helpers.assert_eq(#w.chats, 1, "the screen's answers are asked for")
end)

Captures.it("withdraws the prediction still running and reads the screen", {}, function(w)
	press(w)
	w.engine.predict(WORD, EDITOR)
	finish_capture(w, 1)
	helpers.assert_eq({ w.cancels, #w.vision_sends, w.visible }, { { "ollama" }, 1, true })
	w.assert_logged("info", IGNORED, 0)
	w.chats[1].done(ANSWER)
	helpers.assert_eq(w.rows(), {}, "the withdrawn prediction is not drawn")
	w.vision_sends[1].done(SCREEN)
	helpers.assert_eq(#w.chats, 2, "the screen's answers are asked for")
end)

Captures.it("counts the offer it replaces as dismissed", {}, function(w)
	press(w)
	w.engine.predict(WORD, EDITOR)
	w.last().done(ANSWER)
	helpers.assert_eq({ #w.offered, #w.dismissed }, { 1, 0 })
	finish_capture(w, 1)
	helpers.assert_eq({ #w.offered, #w.dismissed }, { 1, 1 })
	helpers.assert_eq({ #w.vision_sends, w.visible }, { 1, true }, "the reading goes on")
end)

-- What the withdrawn prediction's cancellation can deliver before it returns
local MEANWHILE = {
	["a shutdown"] = { act = function(w) w.close() end },
	["a settings transaction"] = { act = function(w) w.take_scope() end },
	["a newer screen action"] = { act = press, check = function(w)
		finish_capture(w, 2)
		helpers.assert_eq(#w.vision_sends, 1, "the newer action reads the screen")
		w.vision_sends[1].done(SCREEN)
		helpers.assert_eq(#w.chats, 2)
	end },
	["Escape"] = { act = function(w) w.engine.withdraw() end },
	["a typed character"] = { act = function(w) w.engine.on_char("x", WORD .. "x", EDITOR) end },
	["a pause"] = { act = function(w) w.paused = true end },
	["the AI switched off"] = { act = function(w) w.engine.disable() end },
	["a newer prediction"] = { act = function(w) w.engine.predict(WORD, EDITOR) end, check = function(w)
		helpers.assert_eq(#w.chats, 2)
		assert_accepted(w)
	end },
}

for event, case in pairs(MEANWHILE) do
	Captures.it("sends no screenshot when the withdrawal delivers " .. event, {}, function(w)
		press(w)
		w.engine.predict(WORD, EDITOR)
		w.on.cancel = function()
			w.on.cancel = nil
			case.act(w)
		end
		finish_capture(w, 1)
		helpers.assert_eq(w.cancels[1], "ollama")
		helpers.assert_eq(#w.vision_sends, 0)
		w.assert_logged("info", IGNORED)
		if case.check then case.check(w) end
	end)
end





-- ===============================================
-- ===============================================
-- ======= 3/ An Offer Drawn After Another =======
-- ===============================================
-- ===============================================

World.it("announces an offer drawn after the one its failure withdrew",
	{ preferences = { ["llm.display.streaming"] = true } }, function(w)
		w.engine.predict(WORD, EDITOR)
		w.chats[1].delta(ANSWER)
		helpers.assert_eq({ #w.offered, #w.dismissed }, { 1, 0 })
		w.chats[1].done(nil, "cancelled")
		helpers.assert_eq({ w.rows(), #w.dismissed }, { {}, 1 }, "the failure withdraws the partial")
		w.chats[1].delta(" pour vous")
		helpers.assert_eq({ w.rows(), #w.offered }, { {}, 1 }, "a part of an ended request draws nothing")
		w.engine.predict(WORD, EDITOR)
		w.last().delta(ANSWER)
		helpers.assert_eq({ w.rows(), #w.offered }, { { ANSWER }, 2 }, "every drawn offer is announced once")
	end)
