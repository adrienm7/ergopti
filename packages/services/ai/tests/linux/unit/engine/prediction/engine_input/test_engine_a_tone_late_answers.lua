--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_tone_late_answers.lua

--- ==============================================================================
--- MODULE: Late Answers Of A Tone Step
--- DESCRIPTION:
--- A tone step rewrites the selection the user pressed it on, once. The answer
--- of a step that something ended (a newer step, a restart, a settings
--- transaction) is never typed, however many steps ran since, and a step whose
--- authority ends just before its request sends nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")

local REWRITE = "REWRITE: Bonjour à vous"
local WORD = "Bonjour à tous "

--- Runs a tone step up to its request, and returns that request.
local function ask(w, selection)
	helpers.assert_eq(w.engine.shift_tone(Tone.MORE_FORMAL, false), true)
	w.reads[#w.reads].done(true, selection, nil, "receipt of " .. selection)
	return w.last()
end

--- Runs a settings transaction from its gate to its release.
local function transaction(w)
	local owner = { pending = function() return false end }
	helpers.assert_eq(w.engine.acquire_configuration(owner), true)
	helpers.assert_eq(w.engine.quiesce_configuration(owner), true)
	helpers.assert_eq(w.engine.release_configuration(owner), true)
end





-- ===========================
-- ===========================
-- ======= 1/ Too Late =======
-- ===========================
-- ===========================

World.it("types the newer step's rewrite alone when the older one answers after it", {}, function(w)
	local older = ask(w, "Salut")
	ask(w, "Salut les amis").done(REWRITE)
	older.done("REWRITE: trop tard")
	helpers.assert_eq(#w.replacements, 1)
	helpers.assert_eq({ w.replacements[1].text, w.replacements[1].receipt },
		{ "Bonjour à vous", "receipt of Salut les amis" })
end)

for name, finish in pairs({
	["a restart"] = function(w) w.engine.init(w.ports) end,
	["a settings transaction"] = transaction,
}) do
	World.it("types nothing of a step that " .. name .. " ended", {}, function(w)
		local older = ask(w, "Salut")
		finish(w)
		older.done("REWRITE: trop tard")
		helpers.assert_eq(#w.replacements, 0)
	end)

	World.it("types only the step pressed after " .. name, {}, function(w)
		local older = ask(w, "Salut")
		finish(w)
		local newer = ask(w, "Salut les amis")
		older.done("REWRITE: trop tard")
		helpers.assert_eq(#w.replacements, 0)
		newer.done(REWRITE)
		helpers.assert_eq(#w.replacements, 1)
		helpers.assert_eq(w.replacements[1].text, "Bonjour à vous")
	end)
end





-- =======================================
-- =======================================
-- ======= 2/ Ended Before Sending =======
-- =======================================
-- =======================================

for name, finish in pairs({
	["the engine closes"] = function(w) w.close() end,
	["a settings transaction begins"] = function(w) w.take_scope() end,
	["the user types"] = function(w) w.engine.drop_tone("typing") end,
}) do
	World.it("sends no rewrite and checks nothing more when " .. name .. " as the offer is hidden", {}, function(w)
		local checks, seen = 0, nil
		w.ports.privacy_guard = function() checks = checks + 1; return false end
		w.engine.init(w.ports)
		w.engine.predict(WORD)
		w.last().done("encore une fois")
		helpers.assert_eq(w.engine.shift_tone(Tone.MORE_FORMAL, false), true)
		w.on.hide = function()
			w.on.hide = nil
			finish(w)
			seen = checks
		end
		w.reads[1].done(true, "Salut les amis", nil, "receipt")
		helpers.assert_eq({ #w.chats, checks }, { 1, seen }, "only the prediction's own request was sent")
	end)
end

World.it("refuses the step when the prompt of its register is empty", {}, function(w)
	local Selector = require("ai.engine.settings.profile_selector")
	local real = Selector.resolve_system_prompt
	w.on.read = function() w.reads[#w.reads].done(true, "Salut les amis", nil, "receipt") end
	Selector.resolve_system_prompt = function() return { system = "" } end
	local ok, accepted = pcall(w.engine.shift_tone, Tone.MORE_FORMAL, false)
	Selector.resolve_system_prompt = real
	helpers.assert_eq({ ok, accepted, #w.chats }, { true, false, 0 })
	helpers.assert_eq(w.logged("error", "has no usable system prompt."), 1)
end)
