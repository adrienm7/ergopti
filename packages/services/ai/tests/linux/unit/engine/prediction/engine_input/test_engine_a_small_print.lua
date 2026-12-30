--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_small_print.lua

--- ==============================================================================
--- MODULE: What Is Sent, Shown And Reported Exactly
--- DESCRIPTION:
--- The parts of a request nobody notices until they are wrong: the text put in
--- a prompt, its temperature, the name over the offer, what the metrics count
--- as a dismissal and what a start that failed answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local TYPING = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false }

--- TYPING with some keys changed.
local function typing(changes)
	local merged = {}
	for key, value in pairs(TYPING) do merged[key] = value end
	for key, value in pairs(changes) do merged[key] = value end
	return { preferences = merged }
end





-- ================================
-- ================================
-- ======= 1/ What Is Sent ========
-- ================================
-- ================================

World.it("leaves the text out of the prompt, which is sent it once", {}, function(w)
	w.engine.predict(WORD, EDITOR, { profile = { id = "mine", system_single = "Continue [{context}][{tail}]" },
		num_predictions = 1 })
	helpers.assert_true(w.last().messages[1].content:find("Continue [][]", 1, true) ~= nil, w.last().messages[1].content)
end)

World.it("asks a batch at the user's temperature", { preferences = { ["llm.generation.temperature"] = 0.9,
	["llm.generation.auto_raise_temp"] = false } }, function(w)
	w.engine.predict(WORD, EDITOR, { profile = { id = "mine", batch = true, system_single = "Continue.", system_multi_template = "Continue." },
		num_predictions = 3 })
	helpers.assert_eq({ #w.chats, w.last().opts.temperature }, { 1, 0.9 })
end)

World.it("asks for no second look at a field it could not identify", { world = { focus = "" } }, function(w)
	helpers.assert_eq(w.engine.predict(WORD, EDITOR), false)
	helpers.assert_eq(w.focus_probes, 1)
end)

World.it("sends no live prediction while the excluded applications are unreadable",
	typing({ ["llm.trigger.disabled_apps"] = "kate" }), function(w)
		helpers.assert_eq(w.engine.set_live("basic"), true)
		w.engine.on_char(" ", WORD, EDITOR)
		w.scheduler.test.advance(5)
		helpers.assert_eq(#w.chats, 0)
	end)

World.it("sends nothing when live mode ends in the very check before its request", typing({}), function(w)
	helpers.assert_eq(w.engine.set_live("basic"), true)
	w.engine.on_char(" ", WORD, EDITOR)
	w.on.paused = function() w.on.paused = nil; w.engine.stop_live("test", false) end
	w.scheduler.test.advance(5)
	helpers.assert_eq({ #w.chats, w.engine.get_live() }, { 0, nil })
end)

World.it("looks at no field once Escape came with the check of the excluded applications", {}, function(w)
	require("ai.engine.settings.trigger_settings").is_app_disabled = function() w.engine.dismiss(); return false end
	helpers.assert_eq(w.engine.predict(WORD, EDITOR), false)
	helpers.assert_eq({ #w.chats, w.focus_probes }, { 0, 0 })
end)

World.it("leaves nothing pending when a refused timer brought another key", typing({}), function(w)
	local after = w.scheduler.after
	w.scheduler.after = function()
		w.scheduler.after = after
		w.engine.on_char(" ", WORD .. "encore ", EDITOR)
		return nil
	end
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.scheduler.test.advance(5)
	helpers.assert_eq(#w.chats, 0)
end)





-- ====================================
-- ====================================
-- ======= 2/ What Is Reported ========
-- ====================================
-- ====================================

World.it("shows a prompt's id when the catalogue only gives its key back", {}, function(w)
	local I18n = require("core.i18n.engine.i18n")
	local has, get = I18n.has, I18n.get
	I18n.has, I18n.get = function() return true end, function(key) return key end
	local ok, err = pcall(w.engine.predict, WORD, EDITOR, { profile = { id = "mine", system_single = "Go" } })
	I18n.has, I18n.get = has, get
	if not ok then error(err, 0) end
	helpers.assert_eq(w.shows[1].profile, "mine")
end)

World.it("names the menu's count in live mode's notice", { preferences = { ["llm.profiles.num_predictions"] = 3 } },
	function(w)
		local counted
		for _, profile in ipairs(w.profile_settings.list_built_in()) do
			local label = w.profile_settings.menu_label
			if label(profile, 1) ~= label(profile, 3) then counted = profile end
		end
		helpers.assert_true(counted ~= nil, "a built-in prompt names its count")
		helpers.assert_eq(w.engine.set_live(counted.id), true)
		helpers.assert_true(w.notices[1]:find(w.profile_settings.menu_label(counted, 3), 1, true) ~= nil, w.notices[1])
	end)

World.it("counts no dismissal of a partial the backend already took back",
	{ preferences = { ["llm.display.streaming"] = true } }, function(w)
		w.engine.predict(WORD, EDITOR)
		w.last().delta(ANSWER)
		helpers.assert_eq(w.rows(), { ANSWER })
		w.last().done(nil, "HTTP 500")
		helpers.assert_eq({ w.rows(), w.engine.is_predicting() }, { {}, true }, "it is asked again")
		w.engine.dismiss()
		helpers.assert_eq(w.dismissed, {})
	end)

World.it("hides nothing when live mode ends after its offer was dismissed", typing({}), function(w)
	helpers.assert_eq(w.engine.set_live("basic"), true)
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(5)
	w.last().done("Bonjour à toutes et à tous")
	helpers.assert_eq(#w.rows(), 1)
	w.engine.dismiss()
	local hides = w.hides
	helpers.assert_eq(w.engine.stop_live("test", false), true)
	helpers.assert_eq(w.hides, hides)
end)

World.it("refuses live mode, and says why, when its file has no place on this computer", {}, function(w)
	local Paths = require("core.fs.engine.paths")
	local Writer = require("core.text.engine.toml_codec.writer")
	local shared, read, reads = Paths.shared, Writer.read_classified, 0
	Paths.shared = function() return nil end
	Writer.read_classified = function(...) reads = reads + 1; return read(...) end
	local ok, started = pcall(w.engine.set_live, "basic")
	Paths.shared, Writer.read_classified = shared, read
	helpers.assert_eq({ ok, started, reads }, { true, false, 0 })
	helpers.assert_eq(w.logged("error", "Live mode unavailable"), 1)
end)





-- ============================
-- ============================
-- ======= 3/ A Restart =======
-- ============================
-- ============================

World.it("answers false to a restart over a timer that cannot be stopped", typing({}), function(w)
	w.scheduler.cancel = function() return false end
	w.engine.init(w.ports)
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.engine.init(w.ports), false)
end)

World.it("cancels nothing for the first tone step after a restart", {}, function(w)
	helpers.assert_eq(w.engine.shift_tone(Tone.MORE_FORMAL, false), true)
	w.reads[1].done(true, "Salut les amis", nil, "receipt")
	helpers.assert_eq(#w.chats, 1, "the first engine's request never answers")
	w.engine.init(w.ports)
	helpers.assert_eq(w.engine.shift_tone(Tone.MORE_FORMAL, false), true)
	helpers.assert_eq(w.cancels, {})
end)

World.it("hides nothing when a translation opens over an idle engine, and ends with it", {}, function(w)
	local hides = w.hides
	helpers.assert_eq(w.engine.translate_selection("de"), true)
	w.reads[1].done(true, "Salut les amis", nil, "receipt")
	helpers.assert_eq({ #w.chats, w.hides }, { 1, hides })
end)
