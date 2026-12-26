--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_quiet_successes.lua

--- ==============================================================================
--- MODULE: Failures Named Only When They Happen
--- DESCRIPTION:
--- An observer, a capture stop or a missing-model offer that fails is named in
--- the log, one that succeeds is not, and a failure that is not a missing model
--- offers no download.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")

local MISSING = { reason = "model_missing", model = "m", base_url = World.ORIGIN }

--- Runs a tone step to its accepted rewrite.
local function rewrite(w)
	w.engine.shift_tone(Tone.MORE_FORMAL, false)
	w.reads[1].done(true, "Salut les amis", nil, "receipt")
	w.chats[1].done("REWRITE: Bonjour à tous")
	w.replacements[1].done(true)
end

World.it("says nothing of a tone observer that succeeded", { world = { buffer = "" } }, function(w)
	rewrite(w)
	helpers.assert_eq(#w.outputs, 1)
	helpers.assert_eq(w.logged("warn", "Tone output observer failed"), 0)
end)

World.it("names a tone observer that failed", {
	world = { buffer = "" }, ports = { on_output = function() error("closed") end },
}, function(w)
	rewrite(w)
	helpers.assert_eq(w.logged("warn", "Tone output observer failed"), 1)
end)

World.it("says nothing of a screen capture that stopped", {}, function(w)
	w.ports.capture_screen = function()
		return { path = "/nonexistent/screen.png", cancel = function() end, discard = function() return true end }
	end
	w.engine.init(w.ports)
	w.logs = {}
	w.engine.read_screen("llm_screen_region", "local")
	w.engine.drop_vision("typing")
	helpers.assert_eq(w.logged("error", "could not be stopped"), 0)
end)

--- Fails a translation with the given failure and returns the offers made.
local function translate_and_fail(w, failure)
	w.engine.translate_selection("de")
	w.reads[1].done(true, "Hallo", nil, "receipt")
	w.chats[1].done(nil, failure)
	return w.offers
end

World.it("offers no download for a failure that is not a missing model", {}, function(w)
	helpers.assert_eq(translate_and_fail(w, "HTTP 500"), {})
end)

--- Presses the region action and fails its transcription with a missing model.
local function read_and_miss(w)
	w.ports.capture_screen = function(_, _, on_done)
		w.finish = on_done
		return { path = "/nonexistent/screen.png", cancel = function() end, discard = function() return true end }
	end
	w.engine.init(w.ports)
	w.logs = {}
	local Writer = require("core.text.engine.toml_codec.writer")
	local read = Writer.read_classified
	Writer.read_classified = function(path, ...)
		if path == "/nonexistent/screen.png" then return "pixels", "ok" end
		return read(path, ...)
	end
	local ok, err = pcall(function()
		w.engine.read_screen("llm_screen_region", "local")
		w.finish({ status = "ok", scaled = true })
		w.vision_sends[1].done(nil, MISSING)
	end)
	Writer.read_classified = read
	if not ok then error(err, 0) end
end

World.it("says nothing of a missing-model offer that was made", {}, function(w)
	read_and_miss(w)
	helpers.assert_eq(#w.offers, 1)
	helpers.assert_eq(w.logged("warn", "Missing-model offer failed"), 0)
end)

World.it("names a missing-model offer that raised", {}, function(w)
	w.on.model_offer = function() error("no dialog") end
	read_and_miss(w)
	helpers.assert_eq(w.logged("warn", "Missing-model offer failed"), 1)
end)
