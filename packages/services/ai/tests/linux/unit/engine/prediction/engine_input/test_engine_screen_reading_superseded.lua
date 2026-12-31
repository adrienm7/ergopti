--- tests/unit/ai/engine/prediction/engine_input/test_engine_screen_reading_superseded.lua

--- ==============================================================================
--- MODULE: A Prediction Asked While The Screen Is Being Read
--- DESCRIPTION:
--- A screen reading and a prediction share one tooltip. A reading that fails takes
--- down its own tooltip only, and one that starts withdraws a running prediction.
---
--- ROOT CAUSE ENCODED:
--- Each side cleared the shared offer without asking whose it was. The other
--- request went on without its offer: its answer was still drawn, but accepting
--- it typed nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Writer = require("core.text.engine.toml_codec.writer")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local IMAGE = "/nonexistent/screen.png"

-- The end of the capture under way.
local pending = nil

--- An engine whose screen capture ends when finish_capture() says so.
--- @return table options
local function with_capture()
	return { ports = { capture_screen = function(_, _, on_done)
		pending = on_done
		return { path = IMAGE, cancel = function() end, discard = function() return true end }
	end } }
end

--- Ends the capture with a readable image: its vision request is sent.
--- @param w table The world.
local function finish_capture(w)
	local read = Writer.read_classified
	Writer.read_classified = function(path, ...)
		if path == IMAGE then return "pixels", "ok" end
		return read(path, ...)
	end
	local ok, err = pcall(pending, { status = "ok", scaled = true })
	Writer.read_classified = read
	helpers.assert_eq({ ok, err }, { true, nil })
	helpers.assert_eq(#w.vision_sends, 1, "the screen is being read")
end

--- Starts a screen action and leaves its vision request unanswered.
--- @param w table The world.
local function start_reading(w)
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	finish_capture(w)
end

--- Asserts that the prediction of the last request is offered and types its text.
--- @param w table The world.
local function accepts_the_prediction(w)
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), { ANSWER })
	helpers.assert_eq(w.engine.accept(1), true, "the offer on screen can be accepted")
	helpers.assert_eq(#w.typed, 1)
end

for ending, finish in pairs({
	["fails"] = function(send) send.done(nil, "HTTP 500") end,
	["answers nothing usable"] = function(send) send.done("no block", nil) end,
}) do
	World.it("types the prediction asked for during a screen reading that then " .. ending, with_capture(),
		function(w)
			start_reading(w)
			w.engine.predict(WORD, EDITOR)
			helpers.assert_eq(#w.chats, 1)
			finish(w.vision_sends[1])
			helpers.assert_eq(#w.notices, 1, "the failure is told")
			accepts_the_prediction(w)
		end)

	World.it("takes its own tooltip down when a screen reading " .. ending, with_capture(), function(w)
		start_reading(w)
		local hides = w.hides
		finish(w.vision_sends[1])
		helpers.assert_eq(w.hides, hides + 1)
		helpers.assert_eq(#w.notices, 1)
	end)
end

World.it("withdraws the prediction still running when the capture ends", with_capture(), function(w)
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	w.engine.predict(WORD, EDITOR)
	helpers.assert_eq(w.engine.is_predicting(), true)
	finish_capture(w)
	helpers.assert_eq({ w.cancels, #w.vision_sends }, { { "ollama" }, 1 }, "the reading goes on alone")
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), {}, "the withdrawn prediction is not drawn")
	w.vision_sends[1].done("SCREEN:\nBonjour")
	helpers.assert_eq(#w.chats, 2, "the screen's answers are asked for")
end)
