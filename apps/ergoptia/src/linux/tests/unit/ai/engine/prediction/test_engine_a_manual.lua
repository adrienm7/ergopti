--- tests/unit/ai/engine/prediction/test_engine_a_manual.lua

--- ==============================================================================
--- MODULE: Manual Predictions And Their Refusals
--- DESCRIPTION:
--- The chords that ask for a prediction now, with the menu's prompt or a named
--- one: each refusal reaches the user as a notice and the log as a reason, a
--- mashed chord supersedes its own request, and the catalogue's actions run the
--- function they name.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")

local ANSWER = "et à toutes"
local NO_TARGET_KEY = "llm.text_target_unavailable"





-- ===================================
-- ===================================
-- =========== 1/ Refusals ===========
-- ===================================
-- ===================================

for reason, opts in pairs({
	paused = { world = { paused = true, buffer = "" }, disabled = true },
	disabled = { world = { model = false, buffer = "" }, disabled = true },
	backend_not_ready = { world = { model = false, buffer = "" } },
	empty_context = { world = { buffer = "" } },
}) do
	World.it("says why it cannot run: " .. reason .. ", ahead of any later reason", opts, function(w)
		helpers.assert_eq(w.engine.trigger_now({ app_id = "kate" }), false)
		helpers.assert_eq(w.notices, { w.text("llm.manual_prediction." .. reason) })
		helpers.assert_eq(#w.chats, 0)
		w.assert_logged("info", "Manual prediction refused (" .. reason .. ").")
	end)
end

for name, context in pairs({ ["no typing context"] = false, ["an unreadable one"] = { text = function() return 5 end } }) do
	World.it("refuses with " .. name .. " as when nothing was typed", { ports = { context = context } }, function(w)
		helpers.assert_eq(w.engine.trigger_now(), false)
		helpers.assert_eq(w.notices, { w.text("llm.manual_prediction.empty_context") })
	end)
end

World.it("logs a refusal nobody can be shown", { world = { buffer = "" }, ports = { notify = false } }, function(w)
	helpers.assert_eq(w.engine.trigger_now(), false)
	w.assert_logged("error", "No notice surface injected — the 'empty_context' refusal is only logged.")
end)

World.it("logs a notice the desktop did not show", { world = { buffer = "", notice_shown = "sent" } }, function(w)
	w.engine.trigger_now()
	w.assert_logged("warn", "The 'empty_context' refusal notice was not shown.")
	w.notice_shown = true
	w.engine.trigger_now()
	w.assert_logged("warn", "refusal notice was not shown")
end)

World.it("tells the user when the field cannot be proved", { world = { focus = "" } }, function(w)
	helpers.assert_eq(w.engine.trigger_now(), false)
	helpers.assert_eq(w.notices, { w.text(NO_TARGET_KEY) })
end)

World.it("tells the user when a rewrite has no sentence", { world = { buffer = "   " } }, function(w)
	helpers.assert_eq(w.engine.trigger_prompt("rewrite"), false)
	helpers.assert_eq(w.notices, { w.text("llm.manual_prediction.empty_context") })
	w.assert_logged("info", "Manual prediction refused (empty_context).")
end)





-- ===================================
-- ===================================
-- =========== 2/ Requests ===========
-- ===================================
-- ===================================

World.it("asks for the whole typing context at once, in place of the pending timer", {}, function(w)
	w.engine.on_char(" ", w.buffer, { app_id = "kate" })
	helpers.assert_eq(w.scheduler.activeCount(), 1)
	helpers.assert_eq(w.engine.trigger_now({ app_id = "kate" }), true)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	helpers.assert_eq(w.last().messages[1].content, w.buffer)
	helpers.assert_eq(w.notices, {})
	w.assert_logged("info", "Manual prediction requested (" .. #w.buffer .. " context byte(s), prompt from the menu).")
	w.last().done(ANSWER)
	helpers.assert_eq(w.offered[1].context.app_id, "kate")
end)

World.it("supersedes its own request when mashed, and says so", {}, function(w)
	w.engine.trigger_now()
	helpers.assert_eq(w.logged("info", "pressed again"), 0)
	helpers.assert_eq(w.engine.trigger_now(), true)
	helpers.assert_eq(#w.chats, 2)
	helpers.assert_eq(w.cancels, { "ollama" })
	w.assert_logged("info", "Shortcut 'prediction:menu' pressed again: the request in flight is superseded.")
	w.chats[1].done(ANSWER)
	helpers.assert_eq(w.rows(), {}, "the superseded answer is ignored")
end)

World.it("replaces the offer on screen", {}, function(w)
	w.engine.trigger_now()
	w.last().done(ANSWER)
	helpers.assert_eq(w.engine.trigger_now(), true)
	helpers.assert_eq(#w.dismissed, 1)
	helpers.assert_eq(#w.chats, 2)
	helpers.assert_eq(w.logged("info", "pressed again"), 0)
end)

World.it("dismisses nothing when nothing is on screen", {}, function(w)
	local hides = w.hides
	w.engine.trigger_now()
	helpers.assert_eq(w.hides, hides)
end)

World.it("asks with a named prompt and its own count", { preferences = { ["llm.models.selected"] = "api" } }, function(w)
	helpers.assert_eq(w.engine.trigger_prompt("basic|2", { app_id = "kate" }), true)
	w.last().done(ANSWER)
	w.last().done("mes chers amis")
	helpers.assert_eq(w.rows(), { ANSWER, "mes chers amis" })
	helpers.assert_eq({ w.offered[1].context.profile, w.offered[1].context.app_id }, { "basic", "kate" })
	w.assert_logged("info", "prompt basic).")
	w.engine.trigger_prompt("basic|2")
	w.engine.trigger_prompt("basic|2")
	w.assert_logged("info", "Shortcut 'prediction:basic' pressed again")
end)

World.it("refuses a prompt that no longer exists, and never replaces it", {}, function(w)
	helpers.assert_eq(w.engine.trigger_prompt("user_gone"), false)
	helpers.assert_eq(w.notices, { w.text("llm.prompt_prediction.unknown_prompt") })
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("warn", "Prompt prediction refused: the prompt 'user_gone' no longer exists.")
end)

World.it("refuses a binding it cannot read, in the log only", {}, function(w)
	helpers.assert_eq(w.engine.trigger_prompt("a b"), false)
	helpers.assert_eq(w.engine.trigger_prompt(nil), false)
	helpers.assert_eq(w.notices, {})
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("warn", "Prompt prediction refused: invalid parameter 'a b' (invalid profile id).")
	w.assert_logged("warn", "Prompt prediction refused: invalid parameter 'nil' (not a string).")
end)

World.it("translates what is typed into the binding's language", {}, function(w)
	helpers.assert_eq(w.engine.trigger_prompt("translate|1|Klingon"), true)
	helpers.assert_contains(w.last().messages[1].content, "Klingon")
	local Translation = require("ai.engine.prediction.translation")
	local data = Translation.data
	Translation.data = function() end
	local ok, started = pcall(w.engine.trigger_prompt, "translate|1|Klingon")
	Translation.data = data
	helpers.assert_eq({ ok, started }, { true, false }, "without its files there is no such prompt")
end)





-- ==========================================
-- ==========================================
-- ======= 3/ The Catalogue's Actions =======
-- ==========================================
-- ==========================================

--- Replaces engine functions with recorders; returns the calls.
local function record(w, names)
	local calls = {}
	for _, name in ipairs(names) do
		w.engine[name] = function(...) calls[#calls + 1] = { name, ... }; return "answer of " .. name end
	end
	return calls
end

World.it("runs the function each action names, with its parameter", {}, function(w)
	local calls = record(w, { "trigger_now", "trigger_prompt", "toggle_live", "read_screen", "translate_selection",
		"agent_selection", "agent_command", "toggle_agent_auto", "shift_tone" })
	local handlers = w.engine.action_handlers()
	local Tone = require("ai.engine.prediction.tone")
	for action, expected in pairs({
		llm_generate_prediction = { "trigger_now" },
		llm_prompt_prediction = { "trigger_prompt", "p" },
		llm_live_prompt_toggle = { "toggle_live", "p" },
		llm_screen_region = { "read_screen", "llm_screen_region", "p" },
		llm_screen_full = { "read_screen", "llm_screen_full", "p" },
		llm_screen_error = { "read_screen", "llm_screen_error", "p" },
		llm_translate_selection = { "translate_selection", "p" },
		llm_agent_selection = { "agent_selection" },
		llm_agent_command = { "agent_command" },
		llm_agent_auto_toggle = { "toggle_agent_auto" },
		llm_tone_more_formal = { "shift_tone", Tone.MORE_FORMAL, false },
		llm_tone_more_formal_cycle = { "shift_tone", Tone.MORE_FORMAL, true },
		llm_tone_more_familiar = { "shift_tone", Tone.MORE_FAMILIAR, false },
		llm_tone_more_familiar_cycle = { "shift_tone", Tone.MORE_FAMILIAR, true },
		llm_translate_context = { "trigger_prompt", "translate|1|p" },
	}) do
		helpers.assert_eq(handlers[action]("tap_3", "p"), "answer of " .. expected[1], action)
		helpers.assert_eq(calls[#calls], expected, action)
	end
end)

World.it("offers one action per built-in prompt, and refuses an empty language", {}, function(w)
	local calls = record(w, { "trigger_prompt" })
	local handlers = w.engine.action_handlers()
	for _, profile in ipairs(w.profile_settings.list_built_in()) do
		helpers.assert_eq(handlers["llm_predict_" .. profile.id](), "answer of trigger_prompt")
		helpers.assert_eq(calls[#calls], { "trigger_prompt", profile.id })
	end
	local asked = #calls
	helpers.assert_eq(handlers.llm_translate_context("tap_3", ""), false)
	helpers.assert_eq(#calls, asked)
end)
