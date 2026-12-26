--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_action_endings.lua

--- ==============================================================================
--- MODULE: How Selection And Screen Actions End
--- DESCRIPTION:
--- A rewrite, a translation or a screen reading applies only the answer of the
--- step that is still current. A refused or idle start disturbs nothing, and
--- only a missing local model is offered for download.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")

local SELECTION = "Salut les amis"
local REWRITE = "Bonjour à vous, chers amis"
local WORD = "Bonjour à tous "
local BASE = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false }
local TARGET = { format = "ollama", url = "vision" }

--- Runs one case with a capture surface the case settles.
local function screen_it(name, opts, body)
	World.it(name, opts, function(w)
		w.captures = {}
		w.ports.capture_screen = function(_, _, on_done)
			local capture = { done = on_done, cancels = 0 }
			capture.handle = { path = "/nonexistent/screen.png",
				cancel = function() capture.cancels = capture.cancels + 1 end, discard = function() return true end }
			w.captures[#w.captures + 1] = capture
			return capture.handle
		end
		w.engine.init(w.ports)
		w.logs = {}
		body(w)
	end)
end

local function region(w) return w.engine.read_screen("llm_screen_region", "local") end

--- Runs a tone step up to its request.
local function ask_tone(w)
	helpers.assert_eq(w.engine.shift_tone(Tone.MORE_FORMAL, false), true)
	w.reads[#w.reads].done(true, SELECTION, nil, "receipt")
	return w.last()
end





-- ================================
-- ================================
-- ======= 1/ Stale Answers =======
-- ================================
-- ================================

for name, interrupt in pairs({
	["the user typed"] = function(w) w.engine.drop_tone("typing") end,
	["nothing happened"] = function() end,
}) do
	World.it("ignores the answer of a superseded tone step when " .. name, {}, function(w)
		local older = ask_tone(w)
		interrupt(w)
		ask_tone(w)
		older.done(REWRITE)
		helpers.assert_eq(#w.replacements, 0)
	end)
end

World.it("replaces nothing with an answer that carries no text", {}, function(w)
	ask_tone(w).done(nil)
	helpers.assert_eq(#w.replacements, 0)
end)

World.it("keeps the translation in flight for the transaction that holds the engine", {}, function(w)
	helpers.assert_eq(w.engine.translate_selection("de"), true)
	w.reads[1].done(true, SELECTION, nil, "receipt")
	w.take_scope()
	w.last().done(REWRITE)
	helpers.assert_eq(w.engine.is_predicting(), true)
	helpers.assert_eq(#w.shows, 1, "only the wait was drawn")
end)





-- ============================================
-- ============================================
-- ======= 2/ What A Start Leaves Alone =======
-- ============================================
-- ============================================

for name, start in pairs({
	["a translation"] = function(w)
		w.engine.translate_selection("de")
		w.reads[1].done(true, SELECTION, nil, "receipt")
	end,
	["a tone step"] = ask_tone,
}) do
	World.it("withdraws the armed pause when " .. name .. " starts", { preferences = BASE }, function(w)
		w.engine.on_char(" ", WORD, { app_id = "kate" })
		helpers.assert_eq(w.scheduler.activeCount(), 1)
		start(w)
		helpers.assert_eq(w.scheduler.activeCount(), 0)
	end)
end

World.it("hides nothing before the read of a tone step on an idle engine", {}, function(w)
	local hides = w.hides
	ask_tone(w)
	helpers.assert_eq(w.hides, hides)
end)

screen_it("hides nothing when a screen reading starts over an idle engine", {}, function(w)
	local hides = w.hides
	helpers.assert_eq(region(w), true)
	helpers.assert_eq(w.hides, hides)
end)

screen_it("keeps the running capture when a new reading is refused at once", {}, function(w)
	region(w)
	w.vision_target, w.vision_target_error = nil, "token refused"
	helpers.assert_eq(region(w), false)
	w.logs = {}
	w.engine.drop_vision("typing")
	w.assert_logged("info", "Screen reading dropped (typing).")
	helpers.assert_eq(w.captures[1].cancels, 1)
end)

screen_it("captures nothing when the vision settings are unreadable", { world = { vision_config = false } },
	function(w)
		helpers.assert_eq(region(w), false)
		helpers.assert_eq(#w.captures, 0)
		helpers.assert_eq(#w.targets, 0)
	end)





-- ====================================
-- ====================================
-- ======= 3/ The Missing Model =======
-- ====================================
-- ====================================

screen_it("offers no download when the screen was not read for another reason", {}, function(w)
	region(w)
	w.captures[1].done({ status = "cancelled" })
	w.logs = {}
	helpers.assert_eq(region(w), true)
	local Writer = require("core.text.engine.toml_codec.writer")
	local real = Writer.read_classified
	Writer.read_classified = function() return "image-bytes", "ok" end
	local ok, err = pcall(w.captures[2].done, { status = "ok", scaled = true })
	Writer.read_classified = real
	if not ok then error(err, 0) end
	w.vision_sends[1].done(nil, "HTTP 500")
	helpers.assert_eq(#w.offers, 0)
end)
