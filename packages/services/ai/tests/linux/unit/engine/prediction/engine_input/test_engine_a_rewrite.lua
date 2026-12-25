--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_rewrite.lua

--- ==============================================================================
--- MODULE: Tone Rewrites Received
--- DESCRIPTION:
--- What a tone step does with its answer: it replaces the selection once, in the
--- window it was read from, while the step is still the current one, and only a
--- replacement that was committed is remembered for the next step.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")

local SELECTION = "Salut les amis"
local REWRITE = "Bonjour à tous"
local ANSWER = "REWRITE: " .. REWRITE
local ANOTHER_WINDOW = "Tone rewrite dropped: another window took the focus while it ran."

--- Runs a step up to its request, on a selection.
local function ask(w, direction, selection, cycle)
	w.engine.shift_tone(direction or Tone.MORE_FORMAL, cycle or false)
	w.reads[#w.reads].done(true, selection or SELECTION, nil, "receipt")
	return w.last()
end





-- ====================================
-- ====================================
-- ======== 1/ The Replacement ========
-- ====================================
-- ====================================

World.it("replaces the selection it read and reports the output", {}, function(w)
	ask(w).done("<think>hum</think>" .. ANSWER)
	helpers.assert_eq(#w.replacements, 1)
	local replacement = w.replacements[1]
	helpers.assert_eq({ replacement.text, replacement.receipt }, { REWRITE, "receipt" })
	helpers.assert_eq(replacement.authorized(), true)
	helpers.assert_eq(w.outputs, {}, "nothing was typed yet")
	replacement.done(true)
	helpers.assert_eq(#w.outputs, 1)
	helpers.assert_eq(w.outputs[1], { text = REWRITE })
	w.assert_logged("info", "Selection rewritten to tone_formal (15 byte(s)).")
end)

World.it("goes on along the ladder from the original text once a rewrite was typed", {}, function(w)
	ask(w).done(ANSWER)
	w.replacements[1].done(true)
	local chat = ask(w, Tone.MORE_FORMAL, REWRITE)
	helpers.assert_contains(chat.messages[2].content, SELECTION)
	w.assert_logged("info", "profile=tone_very_formal")
	chat.done("REWRITE: Mesdames")
	w.replacements[2].done(true)
	ask(w, Tone.MORE_FORMAL, "Mesdames")
	helpers.assert_eq(#w.chats, 2)
	helpers.assert_eq(w.notices, { w.text("llm.tone.most_formal") })
	w.assert_logged("info", "Tone step refused: already at the end of the ladder.")
	helpers.assert_contains(ask(w, Tone.MORE_FORMAL, "Mesdames", true).messages[2].content, SELECTION)
	w.assert_logged("info", "profile=tone_familiar")
end)

World.it("names the other end of the ladder", {}, function(w)
	ask(w, Tone.MORE_FAMILIAR).done(ANSWER)
	w.replacements[1].done(true)
	ask(w, Tone.MORE_FAMILIAR, REWRITE)
	helpers.assert_eq(w.notices, { w.text("llm.tone.most_familiar") })
end)

World.it("starts again from what is selected after a new wiring", {}, function(w)
	ask(w).done(ANSWER)
	w.replacements[1].done(true)
	w.engine.init(w.ports)
	helpers.assert_contains(ask(w, Tone.MORE_FORMAL, REWRITE).messages[2].content, REWRITE)
	helpers.assert_eq(w.cancels, {}, "a wiring forgets the step it superseded")
end)

for name, commit in pairs({
	["was refused"] = function(done) done(false) end,
	["was not acknowledged"] = function(done) done("yes") end,
}) do
	World.it("remembers and reports nothing when the replacement " .. name, {}, function(w)
		ask(w).done(ANSWER)
		commit(w.replacements[1].done)
		helpers.assert_eq(w.outputs, {})
		helpers.assert_contains(ask(w, Tone.MORE_FORMAL, REWRITE).messages[2].content, REWRITE)
	end)
end

World.it("reports nothing when the user typed before the replacement ended", {}, function(w)
	ask(w).done(ANSWER)
	w.engine.drop_tone("typing")
	helpers.assert_eq(w.replacements[1].authorized(), false)
	w.replacements[1].done(true)
	helpers.assert_eq(w.outputs, {})
end)

World.it("logs a replacement that is not accepted", {}, function(w)
	w.on.replace = function() return false end
	ask(w).done(ANSWER)
	w.assert_logged("error", "Tone rewrite selection verification was refused.")
	w.on.replace = function() error("no injector") end
	ask(w).done(ANSWER)
	w.assert_logged("error", "Tone rewrite selection verification was refused.", 2)
	w.on.replace = nil
	ask(w).done(ANSWER)
	w.assert_logged("error", "verification was refused", 2)
end)

World.it("keeps its memory whatever the output observer does", { ports = { on_output = function() error("locked") end } },
	function(w)
		ask(w).done(ANSWER)
		w.replacements[1].done(true)
		w.assert_logged("warn", "Tone output observer failed: ")
		helpers.assert_contains(ask(w, Tone.MORE_FORMAL, REWRITE).messages[2].content, SELECTION)
	end)

World.it("needs no output observer", { ports = { on_output = false } }, function(w)
	ask(w).done(ANSWER)
	w.replacements[1].done(true)
	w.assert_logged("warn", "observer", 0)
end)





-- ======================================
-- ======================================
-- ========= 2/ Answers Dropped =========
-- ======================================
-- ======================================

World.it("drops the answer of another window, an unknown one or a private field", {}, function(w)
	for index, focus in ipairs({ "x11:other", "" }) do
		w.focus = World.FOCUS
		local chat = ask(w)
		w.focus = focus
		chat.done(ANSWER)
		w.assert_logged("info", ANOTHER_WINDOW, index)
	end
	w.focus = World.FOCUS
	local private = false
	w.ports.privacy_guard = function() return private end
	w.engine.init(w.ports)
	local chat = ask(w)
	private = true
	chat.done(ANSWER)
	helpers.assert_eq(#w.replacements, 0)
	w.assert_logged("info", ANOTHER_WINDOW, 3)
end)

World.it("takes one answer per step", {}, function(w)
	local chat = ask(w)
	chat.done(ANSWER)
	chat.done(ANSWER)
	helpers.assert_eq(#w.replacements, 1)
	w.assert_logged("debug", "Tone answer ignored: a newer step or an edit superseded it.")
end)

World.it("drops the answer once the daemon is paused", {}, function(w)
	local chat = ask(w)
	w.paused = true
	chat.done(ANSWER)
	helpers.assert_eq(#w.replacements, 0)
	w.assert_logged("info", "Tone answer dropped: the AI was paused or switched off while it ran.")
end)

for name, change in pairs({ closed = function(w) w.close() end, reconfigured = function(w) w.take_scope() end }) do
	World.it("drops the answer in silence once the engine is " .. name, {}, function(w)
		local chat = ask(w)
		change(w)
		w.logs = {}
		chat.done(ANSWER)
		helpers.assert_eq(#w.replacements, 0)
		helpers.assert_eq(w.logs, {})
	end)
end

World.it("logs a failure, but not a cancellation", {}, function(w)
	ask(w).done(nil, "cancelled")
	helpers.assert_eq(w.logged("warn", ""), 0)
	ask(w).done(nil, "HTTP 500")
	w.assert_logged("warn", "Tone rewrite failed: ")
	helpers.assert_eq(#w.replacements, 0)
end)

World.it("drops an answer that holds no rewrite", {}, function(w)
	ask(w).done(REWRITE)
	w.assert_logged("warn", "Tone rewrite dropped: the answer holds no REWRITE line (15 chars).")
	ask(w).done(nil)
	w.assert_logged("warn", "Tone rewrite dropped: the answer holds no REWRITE line (0 chars).")
	helpers.assert_eq(#w.replacements, 0)
end)

World.it("drops a selection cancelled by typing even when the surface fails", {
	ports = { cancel_selection = function() error("no selection owner") end },
}, function(w)
	local chat = ask(w)
	w.engine.drop_tone("typing")
	chat.done(ANSWER)
	helpers.assert_eq(#w.replacements, 0)
end)

World.it("tells the selection owner of every edit", {}, function(w)
	local cancels = w.selection_cancels
	w.engine.drop_tone("typing")
	helpers.assert_eq(w.selection_cancels, cancels + 1)
end)
