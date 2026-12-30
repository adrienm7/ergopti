--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_screen_settled.lua

--- ==============================================================================
--- MODULE: What A Screen Action Leaves Behind
--- DESCRIPTION:
--- Once the transcription is in, nothing of the screen read is left to drop;
--- once the answers are offered, no request is left to cancel. Global privacy
--- holds the first answer request back, and a refusal the desktop did not show
--- is still named in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Writer = require("core.text.engine.toml_codec.writer")

local PATH = "/nonexistent/screen.png"
local SCREEN = "SCREEN:\nUn message d'erreur"

--- Runs one case with a capture surface the case settles through `w.capture`.
--- @param name string The case.
--- @param opts table World.it() options.
--- @param body function Receives the world.
local function it(name, opts, body)
	World.it(name, opts, function(w)
		w.ports.capture_screen = function(_, _, on_done)
			w.capture = on_done
			return { path = PATH, cancel = function() end, discard = function() return true end }
		end
		w.ports.privacy_guard = function() return w.private == true end
		w.engine.init(w.ports)
		w.logs = {}
		local read = Writer.read_classified
		Writer.read_classified = function(path, ...)
			if path == PATH then return "pixels", "ok" end
			return read(path, ...)
		end
		local ok, err = pcall(body, w)
		Writer.read_classified = read
		if not ok then error(err, 0) end
	end)
end

--- Presses the region action, finishes its capture and returns the vision request.
local function capture(w)
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	w.capture({ status = "ok", scaled = true })
	return w.vision_sends[#w.vision_sends]
end

--- Answers every answer request with the given text until the offer settles.
local function answer_all(w, text)
	local answered = 0
	while #w.chats > answered do
		answered = answered + 1
		w.chats[answered].done(text)
	end
end

it("has nothing left to drop once the transcription is in", {}, function(w)
	capture(w).done(SCREEN)
	w.assert_logged("info", "Screen read (" .. #"Un message d'erreur" .. " byte(s) of transcription).")
	w.engine.drop_vision("typing")
	w.assert_logged("info", "Screen reading dropped", 0)
	helpers.assert_eq(w.vision_cancels, 0)
end)

it("leaves the offer of a prediction asked for during the reading", {}, function(w)
	capture(w)
	w.engine.predict("Bonjour à tous ")
	w.last().done("et à toutes")
	helpers.assert_eq(#w.engine.get_suggestions(), 1)
	w.engine.drop_vision("typing")
	helpers.assert_eq(w.vision_cancels, 1, "the reading itself is withdrawn")
	helpers.assert_eq(#w.engine.get_suggestions(), 1, "the prediction is still on offer")
	helpers.assert_eq(w.visible, true)
end)

it("cancels nothing when the offered answers are dismissed", {}, function(w)
	capture(w).done(SCREEN)
	answer_all(w, "ANSWER: D'accord")
	helpers.assert_true(#w.rows() > 0, "the answers are on offer")
	w.engine.dismiss()
	helpers.assert_eq(w.cancels, {})
end)

it("sends no answer request global privacy refuses", {}, function(w)
	local sent = capture(w)
	w.private = true
	sent.done(SCREEN)
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("info", "Screen answers dropped: global text privacy no longer admits the request.")
end)

local UNSEEN = {
	{ name = "a capture that failed", reason = "capture_failed",
		act = function(w) w.engine.read_screen("llm_screen_region", "local"); w.capture({ status = "failed" }) end },
	{ name = "an unreadable image", reason = "capture_failed",
		act = function(w)
			local read = Writer.read_classified
			Writer.read_classified = function() return "", "ok" end
			local ok, err = pcall(capture, w)
			Writer.read_classified = read
			if not ok then error(err, 0) end
		end },
	{ name = "a transcription that failed", reason = "read_failed",
		act = function(w) capture(w).done(nil, "HTTP 500") end },
	{ name = "a transcription without a screen block", reason = "read_failed",
		act = function(w) capture(w).done("désolé") end },
	{ name = "answers that are all unreadable", reason = "read_failed",
		act = function(w) capture(w).done(SCREEN); answer_all(w, "désolé") end },
	{ name = "no text backend left for the answers", reason = "backend_not_ready",
		act = function(w) local sent = capture(w); w.model = false; sent.done(SCREEN) end },
}

for _, case in ipairs(UNSEEN) do
	it("names the refusal nobody saw: " .. case.name, { world = { notice_shown = false } }, function(w)
		case.act(w)
		w.assert_logged("warn", "The '" .. case.reason .. "' refusal notice was not shown.")
	end)
end
