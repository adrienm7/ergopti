--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_late_ownership.lua

--- ==============================================================================
--- MODULE: Whose Offer Is It
--- DESCRIPTION:
--- An offer is taken down, redrawn or reported as refused only by what owns it: a
--- screen reading dropped late leaves the prediction asked for meanwhile, a part
--- streamed after the final answer draws nothing, and what the user accepted is
--- never told as refused, whichever observers listen.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Captures = require("tests.support.ai.engine.capture_world")
local Writer = require("core.text.engine.toml_codec.writer")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local PATH = "/nonexistent/screen.png"

--- Reads the screen up to its vision request.
local function read_screen(w)
	local read = Writer.read_classified
	Writer.read_classified = function(path, ...)
		if path == PATH then return "pixels", "ok" end
		return read(path, ...)
	end
	local ok, err = pcall(function()
		helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
		w.captures[#w.captures].done({ status = "ok", scaled = true })
	end)
	Writer.read_classified = read
	if not ok then error(err, 0) end
	helpers.assert_eq(#w.vision_sends, 1)
end

Captures.it("leaves the prediction asked for during a screen reading that is dropped", {}, function(w)
	read_screen(w)
	w.engine.predict(WORD)
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), { ANSWER })
	w.engine.drop_vision("replaced")
	helpers.assert_eq(w.vision_cancels, 1, "the reading itself is withdrawn")
	helpers.assert_eq(w.rows(), { ANSWER }, "the prediction stays on offer")
	helpers.assert_eq(w.dismissed, {})
	helpers.assert_eq(w.engine.accept(1), true, "and can be accepted")
end)

Captures.it("takes down the tooltip of the screen reading that is dropped", {}, function(w)
	read_screen(w)
	helpers.assert_eq(w.visible, true)
	w.engine.drop_vision("typing")
	helpers.assert_eq(w.visible, false)
end)

for name, final in pairs({ answer = { ANSWER }, failure = { nil, "HTTP 500" } }) do
	World.it("draws nothing for a part streamed after the final " .. name, {
		preferences = { ["llm.display.streaming"] = true, ["llm.generation.num_predictions"] = 1 },
	}, function(w)
		w.engine.predict(WORD)
		local call = w.last()
		call.delta(ANSWER)
		helpers.assert_eq(w.rows(), { ANSWER }, "a part is drawn while the answer comes")
		call.done(final[1], final[2])
		local settled = w.rows()
		if w.last() ~= call then w.last().done(nil, "HTTP 500"); settled = w.rows() end
		call.delta(" autre chose")
		helpers.assert_eq(w.rows(), settled)
	end)
end

World.it("tells no dismissal of an accepted prediction without an output observer", { ports = { on_output = false } }, function(w)
	w.engine.predict(WORD)
	w.last().done(ANSWER)
	helpers.assert_eq(w.engine.accept(1), true)
	helpers.assert_eq(w.typed[1].text, ANSWER)
	helpers.assert_eq(w.dismissed, {})
end)

World.it("tells no dismissal of an accepted translation without an output observer", { ports = { on_output = false } }, function(w)
	w.engine.translate_selection("de")
	w.reads[1].done(true, "Salut", nil, "receipt")
	w.last().done("TRANSLATION: Hallo")
	helpers.assert_eq(w.engine.accept(1), true)
	w.replacements[1].done(true)
	helpers.assert_eq(w.rows(), {})
	helpers.assert_eq(w.dismissed, {})
end)
