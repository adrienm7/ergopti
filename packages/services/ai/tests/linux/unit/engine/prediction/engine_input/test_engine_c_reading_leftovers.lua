--- tests/unit/ai/engine/prediction/engine_input/test_engine_c_reading_leftovers.lua

--- ==============================================================================
--- MODULE: What A Screen Reading Leaves And Finds Behind
--- DESCRIPTION:
--- A reading refused at the end of its capture leaves nothing to drop. One that
--- follows a prediction a hotstring preview kept off the screen inherits nothing
--- of it: neither its live mode nor its announcement.
--- ==============================================================================

local helpers = require("tests.helpers")
local Captures = require("tests.support.ai.engine.capture_world")
local Writer = require("core.text.engine.toml_codec.writer")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local IGNORED = "Screen capture ignored: a newer action or an edit superseded it."

--- Runs the region action up to the end of its capture, with a readable image.
--- @param w table The world.
--- @param meanwhile function|nil Runs while the capture is under way.
local function read_screen(w, meanwhile)
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	if meanwhile then meanwhile() end
	local capture, read = w.captures[#w.captures], Writer.read_classified
	Writer.read_classified = function(path, ...)
		if path == capture.handle.path then return "pixels", "ok" end
		return read(path, ...)
	end
	local ok, err = pcall(capture.done, { status = "ok", scaled = true })
	Writer.read_classified = read
	if not ok then error(err, 0) end
end

--- Starts the engine again with a hotstring preview shown while `w.preview` is true.
local function with_preview(w)
	w.ports.hotstring_preview_showing = function() return w.preview == true end
	w.engine.init(w.ports)
	w.logs = {}
end

--- Ends a capture whose prediction's cancellation delivers one event.
local function interrupted_by(w, event)
	read_screen(w, function()
		w.engine.predict(WORD, EDITOR)
		w.on.cancel = function()
			w.on.cancel = nil
			event()
		end
	end)
	w.assert_logged("info", IGNORED)
	helpers.assert_eq(#w.vision_sends, 0)
end





-- ====================================
-- ====================================
-- ======= 1/ A Refused Reading =======
-- ====================================
-- ====================================

Captures.it("lets the settings transaction that stopped it take its snapshot", {}, function(w)
	interrupted_by(w, w.take_scope)
	helpers.assert_eq(w.engine.configuration_snapshot(w.scope), { enabled = true })
end)

Captures.it("has no reading left to drop at the key that follows a pause", {}, function(w)
	interrupted_by(w, function() w.paused = true end)
	w.paused = false
	w.engine.withdraw()
	w.assert_logged("info", "Screen reading dropped", 0)
end)





-- ===============================================
-- ===============================================
-- ======= 2/ After A Prediction Held Back =======
-- ===============================================
-- ===============================================

Captures.it("keeps the reading's tooltip when live mode is turned off", {}, function(w)
	with_preview(w)
	helpers.assert_eq(w.engine.set_live("raw"), true)
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(5)
	helpers.assert_eq(#w.chats, 1)
	w.preview = true
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), {}, "the preview keeps the window")
	w.preview = false
	read_screen(w)
	local hides = w.hides
	helpers.assert_eq(w.engine.set_live(nil), true)
	helpers.assert_eq({ w.visible, w.hides, #w.vision_sends }, { true, hides, 1 })
end)

Captures.it("announces the screen's answers after a partial the preview replaced",
	{ preferences = { ["llm.display.streaming"] = true } }, function(w)
		with_preview(w)
		w.engine.predict(WORD, { app_id = "kate", automatic = true })
		w.chats[1].delta(ANSWER)
		helpers.assert_eq(#w.offered, 1)
		w.chats[1].done(nil, "HTTP 500")
		helpers.assert_eq({ #w.chats, w.rows() }, { 2, {} }, "asked again, its partial withdrawn")
		w.preview = true
		w.chats[2].done(ANSWER)
		helpers.assert_eq({ w.rows(), #w.offered }, { {}, 1 }, "the preview keeps the window")
		w.preview = false
		read_screen(w)
		w.vision_sends[1].done("SCREEN:\nUn message d'erreur")
		w.last().done("ANSWER: D'accord")
		helpers.assert_eq({ w.rows(), #w.offered }, { { "D'accord" }, 2 })
		helpers.assert_eq(w.offered[2].context.profile, "llm_screen_region")
	end)
