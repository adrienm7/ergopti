--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_request.lua

--- ==============================================================================
--- MODULE: Prediction Request Content
--- DESCRIPTION:
--- What a request asks for: the profile that wins, the prompt's variables, the
--- context and token budgets, and the sentence a rewrite is asked for.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local TEXT = "Bonjour à tous "
local ANSWER = "et à toutes"
-- Shows every variable the engine fills in
local PROBE = { id = "user_probe", label = "Ma sonde",
	system_single = "n={n} min={min_words} max={max_words} lang={language} context=[{context}]" }

--- Makes a profile the menu's choice.
local function use(w, profile)
	w.profile_settings.resolve = function(model) w.resolved_for = model; return profile end
end

--- The system turn of the last request.
local function system_turn(w)
	helpers.assert_eq(w.last().messages[1].role, "system")
	return w.last().messages[1].content
end

--- The user turn of the last request.
local function user_turn(w)
	local messages = w.last().messages
	return messages[#messages].content
end

--- A copy of the probe with some fields changed.
local function probe(changes)
	local profile = {}
	for key, value in pairs(PROBE) do profile[key] = value end
	for key, value in pairs(changes) do profile[key] = value end
	return profile
end





-- =======================================
-- =======================================
-- ======== 1/ Which Profile Wins ========
-- =======================================
-- =======================================

World.it("asks with the menu's profile for the model answering", {}, function(w)
	use(w, PROBE)
	w.engine.predict(TEXT, { app_id = "kate" })
	helpers.assert_eq(w.resolved_for, "local-model")
	w.last().done(ANSWER)
	helpers.assert_eq(w.offered[1].context.profile, "user_probe")
end)

World.it("asks with the application's own profile first", {}, function(w)
	use(w, PROBE)
	local asked = {}
	w.profile_settings.resolve_for_app = function(app)
		asked[#asked + 1] = app or "none"
		return app == "kate" and probe({ id = "user_kate" }) or nil
	end
	w.engine.predict(TEXT, { app_id = "kate" })
	w.last().done(ANSWER)
	helpers.assert_eq(w.offered[1].context.profile, "user_kate")
	w.engine.dismiss()
	w.engine.predict(TEXT)
	w.last().done(ANSWER)
	helpers.assert_eq(w.offered[2].context.profile, "user_probe")
	helpers.assert_eq(asked, { "kate", "none" })
end)

World.it("asks with the prompt a request names, whatever the application maps", {}, function(w)
	w.profile_settings.resolve_for_app = function() return PROBE end
	w.engine.predict(TEXT, { app_id = "kate" }, { profile = probe({ id = "user_named" }) })
	w.last().done(ANSWER)
	helpers.assert_eq(w.offered[1].context.profile, "user_named")
	helpers.assert_eq(w.offered[1].context.live, false)
end)

World.it("sends nothing without a profile catalogue", {}, function(w)
	use(w, nil)
	helpers.assert_nil(w.engine.predict(TEXT))
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.assert_logged("error", "Prediction profile catalogue is unavailable.")
end)

World.it("sends nothing with a profile that has no prompt", {}, function(w)
	use(w, { id = "user_broken", label = "Cassé" })
	helpers.assert_nil(w.engine.predict(TEXT))
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("error", "Prediction profile 'user_broken' has no usable system prompt.")
end)





-- =========================================
-- =========================================
-- ======= 2/ The Prompt's Variables =======
-- =========================================
-- =========================================

World.it("fills the prompt from the settings and sends the text once", {
	preferences = { ["llm.generation.min_words"] = 2, ["llm.generation.max_words"] = 9 },
}, function(w)
	use(w, PROBE)
	w.engine.predict(TEXT)
	helpers.assert_eq(system_turn(w), "n=1 min=2 max=9 lang=fr context=[]")
	helpers.assert_eq(user_turn(w), TEXT)
end)

World.it("reads no maximum as « unlimited »", { preferences = { ["llm.generation.max_words"] = 0 } }, function(w)
	use(w, PROBE)
	w.engine.predict(TEXT)
	helpers.assert_contains(system_turn(w), "max=unlimited ")
end)

World.it("lets live mode set its own minimum", { preferences = { ["llm.generation.min_words"] = 3 } }, function(w)
	w.engine.predict(TEXT, nil, { profile = PROBE, min_words = 0 })
	helpers.assert_contains(system_turn(w), "min=0 ")
	w.engine.dismiss()
	w.engine.predict(TEXT, nil, { profile = PROBE })
	helpers.assert_contains(system_turn(w), "min=3 ")
end)

--- Runs body with the interface's locale reader replaced.
local function with_locale(reader, body)
	local I18n = require("core.i18n.engine.i18n")
	local real = I18n.get_locale
	I18n.get_locale = reader
	local ok, err = pcall(body)
	I18n.get_locale = real
	if not ok then error(err, 0) end
end

World.it("falls back to the interface's language", {}, function(w)
	use(w, PROBE)
	with_locale(function() return "de" end, function() w.engine.predict(TEXT) end)
	helpers.assert_contains(system_turn(w), "lang=de ")
end)

for name, reader in pairs({ ["empty"] = function() return "" end, ["missing"] = function() end, ["unreadable"] = 0 }) do
	World.it("falls back to the system's language when the interface's is " .. name, {}, function(w)
		use(w, PROBE)
		with_locale(reader, function() w.engine.predict(TEXT) end)
		local fallback = require("core.text._generated.identifiers").locales.system_fallback
		helpers.assert_contains(system_turn(w), "lang=" .. fallback .. " ")
	end)
end

World.it("falls back to the system's language without a catalogue", {}, function(w)
	use(w, PROBE)
	w.without("core.i18n.engine.i18n", function() w.engine.predict(TEXT) end)
	local fallback = require("core.text._generated.identifiers").locales.system_fallback
	helpers.assert_contains(system_turn(w), "lang=" .. fallback .. " ")
end)





-- ================================
-- ================================
-- ======== 3/ The Budgets ========
-- ================================
-- ================================

World.it("sends no more context than the user allows", { preferences = { ["llm.generation.context_length"] = 100 } }, function(w)
	w.engine.predict(string.rep("mot ", 100))
	helpers.assert_true(#user_turn(w) <= 100, "the context is capped: " .. #user_turn(w))
	helpers.assert_true(#user_turn(w) > 50)
end)

World.it("sends the default context when the setting cannot be read", {}, function(w)
	local settings = require("ai.engine.settings.settings")
	local get = settings.get
	settings.get = function(name) if name ~= "context_length" then return get(name) end end
	local default = require("ai.engine.bridge").DEFAULT_CONTEXT_LENGTH
	helpers.assert_eq(w.engine.get_max_context(), default)
	w.engine.predict(string.rep("mot ", default))
	helpers.assert_true(#user_turn(w) <= default)
	helpers.assert_true(#user_turn(w) > default / 2)
end)

World.it("asks with the user's temperature and budget", { preferences = { ["llm.generation.temperature"] = 0.7 } }, function(w)
	w.engine.predict(TEXT)
	helpers.assert_eq(w.last().opts.temperature, 0.7)
	local max_words = require("ai.engine.settings.settings").get("max_words")
	local budget = require("ai.engine.prediction.prompt_builder_core").build_params(TEXT, { max_words = max_words }).max_tokens
	helpers.assert_eq(w.last().opts.max_tokens, budget, "the word limit sets the budget")
	w.engine.dismiss()
	helpers.assert_true(w.engine.set_max_tokens(17))
	w.engine.predict(TEXT)
	helpers.assert_eq(w.last().opts.max_tokens, 17)
end)

World.it("asks a continuation on one line, a correction on two", {}, function(w)
	w.engine.predict(TEXT)
	helpers.assert_eq(w.last().opts.line_mode, true)
	helpers.assert_eq(w.last().opts.candidate, nil)
	helpers.assert_true(type(w.last().opts.runtime_response) == "table", "the originating runtime is named")
	w.engine.dismiss()
	w.engine.predict(TEXT, nil, { profile = probe({ system_single = "TAIL_CORRECTED: x" }) })
	helpers.assert_eq(w.last().opts.line_mode, false)
end)





-- ===================================
-- ===================================
-- ======= 4/ Rewrite Profiles =======
-- ===================================
-- ===================================

local REWRITE = { id = "user_rewrite", label = "Réécris",
	system_single = "PREFIX TAIL\nREWRITE: {context}" }

World.it("rewrites the sentence being typed, whole", { preferences = { ["llm.generation.context_length"] = 80 } }, function(w)
	local sentence = string.rep("une phrase longue ", 20)
	w.engine.predict("Avant. " .. sentence, nil, { profile = REWRITE })
	helpers.assert_eq(user_turn(w), 'PREFIX: "' .. sentence .. '"\nTAIL: "' .. sentence .. '"')
	local Rewrite = require("ai.engine.prediction.rewrite")
	helpers.assert_eq(w.last().opts.max_tokens, Rewrite.max_tokens(sentence))
	w.engine.dismiss()
	w.engine.set_max_tokens(5)
	w.engine.predict("Avant. " .. sentence, nil, { profile = REWRITE })
	helpers.assert_eq(w.last().opts.max_tokens, Rewrite.max_tokens(sentence), "a cut rewrite would erase what it cannot retype")
end)

World.it("keeps the text before a short sentence as context", {}, function(w)
	w.engine.predict("Avant. Une phrase", nil, { profile = REWRITE })
	helpers.assert_eq(user_turn(w), 'PREFIX: "Avant. Une phrase"\nTAIL: "Une phrase"')
end)

World.it("refuses a rewrite when no sentence is being typed", {}, function(w)
	helpers.assert_eq(w.engine.predict("   ", nil, { profile = REWRITE }), "empty_context")
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("debug", "Rewrite suppressed: no sentence is being typed.")
end)
