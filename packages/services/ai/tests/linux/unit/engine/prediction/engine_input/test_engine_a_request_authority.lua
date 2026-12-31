--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_request_authority.lua

--- ==============================================================================
--- MODULE: Who Still Owns A Request
--- DESCRIPTION:
--- Each native check can deliver another action, so a request asks for no more
--- of them than it needs, and asks for none once a check ended its authority.
--- A restart takes what a collaborator started meanwhile.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Captures = require("tests.support.ai.engine.capture_world")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local TWO = { ["llm.profiles.num_predictions"] = 2 }
local OK = { ok = true }





-- ================================
-- ================================
-- ======= 1/ Native Checks =======
-- ================================
-- ================================

local function backend_refuses() return false end

for _, case in ipairs({
	{ name = "one request a backend takes", chats = 1, probes = 3 },
	{ name = "one request a backend refuses", chats = 1, probes = 3, answer = backend_refuses },
	{ name = "two candidates a backend takes", chats = 2, probes = 4, preferences = TWO },
	{ name = "two candidates a backend refuses", chats = 1, probes = 3, preferences = TWO, answer = backend_refuses },
}) do
	World.it("checks the field once before each sending: " .. case.name, { preferences = case.preferences },
		function(w)
			w.on.chat = case.answer
			w.engine.predict(WORD, EDITOR)
			helpers.assert_eq({ #w.chats, w.focus_probes }, { case.chats, case.probes })
		end)
end

for name, finish in pairs({
	["the engine closes"] = function(w) w.close() end,
	["a settings transaction begins"] = function(w) w.take_scope() end,
	["the user types"] = function(w) w.engine.dismiss() end,
}) do
	World.it("checks no field once " .. name .. " during the privacy check of an answer", {}, function(w)
		local armed = false
		w.ports.privacy_guard = function()
			if armed then armed = false; finish(w) end
			return false
		end
		w.engine.init(w.ports)
		w.engine.predict(WORD, EDITOR)
		local before = w.focus_probes
		armed = true
		w.last().done(ANSWER)
		helpers.assert_eq(w.focus_probes, before)
		helpers.assert_eq({ w.rows(), #w.generations }, { {}, 0 })
	end)
end

World.it("does not call a prediction an erasing one because its window went away",
	{ preferences = { ["llm.trigger.inline_autotype"] = true } }, function(w)
		w.ports.on_generation = function() w.focus = "x11:other:2" end
		w.engine.init(w.ports)
		w.engine.predict(WORD, EDITOR)
		w.last().done(ANSWER)
		helpers.assert_eq(#w.typed, 0)
		w.assert_logged("info", "Inline mode leaves an erasing prediction to the offer.", 0)
	end)

World.it("lets a settings transaction copy the engine after a request no backend took", {}, function(w)
	w.on.chat = backend_refuses
	w.engine.predict(WORD, EDITOR)
	w.take_scope()
	helpers.assert_eq(w.engine.configuration_snapshot(w.scope), { enabled = true })
end)





-- ==============================
-- ==============================
-- ======= 2/ A Restart =========
-- ==============================
-- ==============================

World.it("leaves no pause armed by a collaborator of the restart", { preferences = {
	["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false } }, function(w)
	local remote = package.loaded["ai.engine.api.api_remote"]
	remote.set_inference_client = function() w.engine.on_char(" ", WORD, EDITOR) end
	w.ports.http_client = { get = function() end, post = function() end, stream = function() end,
		request = function() end, cancel = function() end, postStream = function() end, delete = function() end }
	w.engine.init(w.ports)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.scheduler.test.advance(1)
	helpers.assert_eq(#w.chats, 0)
end)




-- =====================================
-- =====================================
-- ======= 3/ The Missing Model ========
-- =====================================
-- =====================================

--- Answers a request with a missing model, runs `during` while the dialog is
--- open, and returns whether the consent then still holds.
local function consent(w, request, during)
	local current
	w.on.model_offer = function(_, options)
		options.modal_observer("before", OK)
		helpers.assert_eq(options.current(), true, "the consent holds when the dialog opens")
		during(w)
		current = options.current()
		return true, false
	end
	request(nil, { reason = "model_missing", model = "m", base_url = World.ORIGIN })
	helpers.assert_eq(#w.offers, 1)
	return current
end

--- Reads the screen up to the vision request.
local function vision(w)
	local Writer = require("core.text.engine.toml_codec.writer")
	helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	local real = Writer.read_classified
	Writer.read_classified = function() return "image-bytes", "ok" end
	local ok, err = pcall(w.captures[1].done, { status = "ok", scaled = true })
	Writer.read_classified = real
	if not ok then error(err, 0) end
	return w.vision_sends[1].done
end

--- Reads the screen up to the first answer's request.
local function answers(w)
	vision(w)("SCREEN:\nUn message d'erreur")
	return w.last().done
end

local function switch_off(w) helpers.assert_eq(w.engine.disable(), true) end
local function dismiss_then_reset(w) w.engine.dismiss(); w.engine.cancel() end

for name, reach in pairs({ ["the screen reading"] = vision, ["a screen answer"] = answers }) do
	Captures.it("downloads no model for " .. name .. " once the AI is switched off in the dialog", {}, function(w)
		helpers.assert_eq(consent(w, reach(w), switch_off), false)
	end)
	Captures.it("does not renew the consent of " .. name .. " the user dismissed in the dialog", {}, function(w)
		helpers.assert_eq(consent(w, reach(w), dismiss_then_reset), false)
	end)
end
