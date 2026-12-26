--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_translation_log.lua

--- ==============================================================================
--- MODULE: Why A Selection Was Not Translated
--- DESCRIPTION:
--- Each way a translation request ends without an offer is explained in the
--- log, without the selected text, and nothing is sent once it has ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local SELECTION = "Hallo zusammen"
local BASE = { world = { buffer = "" } }

--- Presses the translation action.
local function translate(w, value) return w.engine.translate_selection(value or "de") end

--- Answers the last selection read.
local function read(w, ok, text, why) return w.reads[#w.reads].done(ok, text, why, "receipt") end

--- Runs a request up to its backend call.
local function ask(w)
	helpers.assert_eq(translate(w), true)
	read(w, true, SELECTION)
	return w.last()
end

--- @return string The translated block the shipped configuration expects.
local function answer(text)
	return require("ai.engine.prediction.translation").data().config.tag .. " " .. text
end

local BEFORE_THE_READ = {
	{ name = "no selection surface", opts = { ports = { read_selection = false } }, level = "error",
		line = "Translation refused: no selection surface was injected." },
	{ name = "a paused daemon", opts = { world = { paused = true } }, level = "info",
		line = "Translation refused (paused)." },
	{ name = "an excluded application", opts = { preferences = { ["llm.trigger.disabled_apps"] = { "editor" } } },
		level = "info", line = "Translation refused: the focused app is excluded from the AI." },
	{ name = "an unreadable binding", value = "", level = "warn",
		line = "Translation refused: invalid parameter ''." },
	{ name = "a password field", opts = { world = { secure = true } }, level = "debug",
		line = "Translation suppressed: secure field or excluded context." },
	{ name = "no identified window", opts = { world = { focus = "" } }, level = "warn",
		line = "Translation refused: the focused window cannot be identified." },
}

for _, case in ipairs(BEFORE_THE_READ) do
	World.it("reads nothing and says why: " .. case.name, case.opts or {}, function(w)
		helpers.assert_eq(translate(w, case.value), false)
		helpers.assert_eq(#w.reads, 0)
		w.assert_logged(case.level, case.line)
	end)
end

local DURING_THE_READ = {
	{ name = "the window changed", level = "info", line = "Translation refused: focus changed while the selection was read.",
		act = function(w) w.focus = "x11:other:2"; read(w, true, SELECTION) end },
	{ name = "nothing was selected", level = "info", line = "Translation refused: nothing is selected.",
		act = function(w) read(w, false, nil, "no_selection") end },
	{ name = "no model is left", level = "info", line = "Translation refused (backend_not_ready).",
		act = function(w) w.model = false; read(w, true, SELECTION) end },
}

for _, case in ipairs(DURING_THE_READ) do
	World.it("sends nothing and says why: " .. case.name, BASE, function(w)
		translate(w)
		case.act(w)
		helpers.assert_eq(#w.chats, 0)
		w.assert_logged(case.level, case.line)
	end)
end

local AFTER_THE_ANSWER = {
	{ name = "the window changed", level = "info", line = "Translation dropped: the active text field changed while it ran.",
		act = function(w) w.focus = "x11:other:2"; w.last().done(answer("Bonjour")) end },
	{ name = "the backend failed", level = "warn", line = "Translation failed: ",
		act = function(w) w.last().done(nil, "HTTP 500") end },
}

for _, case in ipairs(AFTER_THE_ANSWER) do
	World.it("offers nothing and says why: " .. case.name, BASE, function(w)
		ask(w)
		case.act(w)
		helpers.assert_eq(w.rows(), {})
		w.assert_logged(case.level, case.line)
	end)
end

World.it("reports the size of an offered translation, and cancels nothing when it is dismissed", BASE, function(w)
	ask(w).done(answer("Bonjour à tous"))
	helpers.assert_eq(w.rows(), { "Bonjour à tous" })
	w.assert_logged("info", "Translation on offer (" .. #"Bonjour à tous" .. " byte(s)).")
	w.engine.dismiss()
	helpers.assert_eq(w.cancels, {})
end)
