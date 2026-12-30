--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_late_callbacks.lua

--- ==============================================================================
--- MODULE: Answers And Timers That Outlive The Engine
--- DESCRIPTION:
--- A shutdown or a settings transaction can come while a request, a capture or a
--- timer is out, or inside the very native call that starts one. What comes
--- back then reads nothing, shows nothing, types nothing and sends nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Captures = require("tests.support.ai.engine.capture_world")
local Writer = require("core.text.engine.toml_codec.writer")
local Tone = require("ai.engine.prediction.tone")

local WORD = "Bonjour à tous "
local EDITOR = { app_id = "kate" }
local TYPING = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false }
local PACED = { ["llm.trigger.min_request_interval_ms"] = 5000 }
local HOOKS = { "chat", "cancel", "secure", "url", "base_url", "foreground", "model_offer", "show", "hide", "clock",
	"focus", "paused", "read", "replace", "capture" }

local ENDINGS = {
	["the shutdown"] = function(w) w.close() end,
	["a settings transaction"] = function(w) w.take_scope() end,
}

--- Records every boundary touched from now on, and forgets the log.
local function watch(w)
	local touched = {}
	for _, name in ipairs(HOOKS) do w.on[name] = function() touched[#touched + 1] = name end end
	w.logs, w.notices = {}, {}
	return touched
end

--- Runs a case with a privacy guard and a preview both watched, and readable captures.
local function it(name, preferences, body)
	Captures.it(name, { preferences = preferences }, function(w)
		w.ports.privacy_guard = function() if w.on.guard then w.on.guard() end return false end
		w.ports.hotstring_preview_showing = function() if w.on.preview then w.on.preview() end return false end
		w.engine.init(w.ports)
		local read = Writer.read_classified
		Writer.read_classified = function(path, ...)
			if path == "/nonexistent/screen.png" then return "image-bytes", "ok" end
			return read(path, ...)
		end
		local ok, err = pcall(body, w)
		Writer.read_classified = read
		if not ok then error(err, 0) end
	end)
end

local function selection(w) w.reads[#w.reads].done(true, "Salut les amis", nil, "receipt") end

--- Reads the screen up to its vision request.
local function screen(w)
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	w.captures[#w.captures].done({ status = "ok", scaled = true })
	return w.vision_sends[#w.vision_sends]
end





-- ==========================================
-- ==========================================
-- ======= 1/ What Was Out At The End =======
-- ==========================================
-- ==========================================

--- What is out, and what comes back.
local OUT = {
	{ "a prediction", {}, function(w) w.engine.predict(WORD, EDITOR); return w.last().done end, "encore une fois" },
	{ "a streamed part", { ["llm.display.streaming"] = true }, function(w)
		w.engine.predict(WORD, EDITOR)
		return w.last().delta
	end, "encore une fois" },
	{ "a tone rewrite", {}, function(w)
		w.engine.shift_tone(Tone.MORE_FORMAL, false)
		selection(w)
		return w.last().done
	end, "REWRITE: Bonjour" },
	{ "a translation", {}, function(w)
		w.engine.translate_selection("de")
		selection(w)
		return w.last().done
	end, "Hallo" },
	{ "a screen transcription", {}, function(w) return screen(w).done end, "SCREEN:\nUne erreur" },
	{ "a failed screen transcription", {}, function(w)
		local send = screen(w)
		return function() send.done(nil, "HTTP 500") end
	end },
	{ "a screen answer", {}, function(w) screen(w).done("SCREEN:\nUne erreur"); return w.last().done end, "ANSWER: Oui" },
	{ "a failed screen answer", {}, function(w)
		screen(w).done("SCREEN:\nUne erreur")
		local done = w.last().done
		return function() done(nil, "HTTP 500") end
	end },
}

for _, case in ipairs(OUT) do
	for ending, finish in pairs(ENDINGS) do
		it("ignores " .. case[1] .. " that comes back after " .. ending, case[2], function(w)
			local back = case[3](w)
			finish(w)
			local touched, pending = watch(w), w.engine.is_predicting()
			w.on.guard = function() touched[#touched + 1] = "guard" end
			back(case[4])
			helpers.assert_eq({ touched, w.logs, w.notices, w.replacements, w.typed }, { {}, {}, {}, {}, {} })
			helpers.assert_eq({ w.rows(), w.engine.is_predicting() }, { {}, pending })
		end)
	end
end

it("asks nothing about the preview once a settings transaction began in the pause", TYPING, function(w)
	w.engine.on_char(" ", WORD, EDITOR)
	w.take_scope()
	local touched = watch(w)
	w.on.preview = function() touched[#touched + 1] = "preview" end
	w.scheduler.test.advance(0.3)
	helpers.assert_eq({ touched, w.logs }, { {}, {} })
end)





-- ==============================================
-- ==============================================
-- ======= 2/ An End Inside A Native Call =======
-- ==============================================
-- ==============================================

--- Which native call brings the end, and what may still be asked after it.
local INSIDE = {
	{ name = "the wait of a translation is drawn", on = "show", start = function(w)
		w.engine.translate_selection("de")
		selection(w)
	end },
	{ name = "a translation checks privacy", on = "guard", from = "show", start = function(w)
		w.engine.translate_selection("de")
		selection(w)
	end },
	{ name = "a translation checks its field", on = "focus", from = "clock", start = function(w)
		w.engine.translate_selection("de")
		selection(w)
	end },
	{ name = "the wait of the screen's answers is drawn", on = "show", start = function(w, sent)
		sent.done("SCREEN:\nUne erreur")
	end, screen = true },
	{ name = "the screen's answers check privacy", on = "guard", from = "clock", start = function(w, sent)
		sent.done("SCREEN:\nUne erreur")
	end, screen = true },
}

for _, case in ipairs(INSIDE) do
	for ending, finish in pairs(ENDINGS) do
		it("sends nothing when " .. ending .. " comes while " .. case.name, {}, function(w)
			local sent = case.screen and screen(w) or nil
			local touched = {}
			local function strike()
				w.on[case.on] = nil
				finish(w)
				touched = watch(w)
				w.on.guard = function() touched[#touched + 1] = "guard" end
			end
			if case.from then w.on[case.from] = function() w.on[case.from] = nil; w.on[case.on] = strike end
			else w.on[case.on] = strike end
			case.start(w, sent)
			helpers.assert_eq({ #w.chats, touched }, { 0, {} })
		end)
	end
end

for ending, finish in pairs(ENDINGS) do
	it("answers a refusal when " .. ending .. " comes as a request with old settings is retired", {}, function(w)
		w.engine.predict(WORD, EDITOR)
		w.model = "local-model"
		w.preferences.set("llm.models.selected", "api")
		w.on.cancel = function() w.on.cancel = nil; finish(w) end
		helpers.assert_eq(w.engine.predict("", EDITOR), false)
		helpers.assert_eq(#w.chats, 1)
	end)

	it("answers false to a start whose AI switch was read when " .. ending .. " came", {}, function(w)
		w.on.is_enabled = function() w.on.is_enabled = nil; finish(w) end
		helpers.assert_eq(w.engine.init(w.ports), false)
	end)
end
