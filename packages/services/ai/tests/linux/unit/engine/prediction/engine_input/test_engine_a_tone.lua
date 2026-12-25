--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_tone.lua

--- ==============================================================================
--- MODULE: Tone Step Authority
--- DESCRIPTION:
--- A tone step reads the selection, asks for a rewrite and types over what is
--- selected: every one of those moments must still belong to the step that began
--- it. Covers each refusal before the read, each change during the read, the
--- request and the answer, and what is remembered for the next step.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")
local Rewrite = require("ai.engine.prediction.rewrite")

local SELECTION = "Salut les amis"
local REWRITE = "Bonjour à tous"
local NO_TARGET_KEY = "llm.text_target_unavailable"
local BASE = { world = { buffer = "" }, preferences = { ["llm.generation.temperature"] = 0.6 } }

--- Presses the « more formal » step.
local function step(w) return w.engine.shift_tone(Tone.MORE_FORMAL, false) end

--- Answers the last selection read.
local function read(w, text) return w.reads[#w.reads].done(true, text or SELECTION, nil, "receipt") end

--- Runs a step up to its request.
local function ask(w)
	helpers.assert_eq(step(w), true)
	read(w)
	return w.last()
end

local CHANGES = {
	["the engine closed"] = function(w) w.close() end,
	["a settings transaction began"] = function(w) w.take_scope() end,
	["the user typed"] = function(w) w.engine.drop_tone("typing") end,
}





-- =======================================
-- =======================================
-- ======= 1/ Before The Selection =======
-- =======================================
-- =======================================

for name, port in pairs({ ["read"] = "read_selection", ["replaced"] = "replace_selection" }) do
	World.it("refuses when the selection cannot be " .. name, { ports = { [port] = false } }, function(w)
		helpers.assert_eq(step(w), false)
		helpers.assert_eq(#w.reads, 0)
		w.assert_logged("error", "Tone step refused: no selection surface was injected.")
	end)
end

World.it("rejects a direction that is none", BASE, function(w)
	helpers.assert_contains(tostring(helpers.assert_throws(function() w.engine.shift_tone(0, false) end)), "direction must be")
end)

for reason, opts in pairs({ paused = { world = { paused = true } }, disabled = { disabled = true },
	backend_not_ready = { world = { model = false } } }) do
	World.it("refuses before the read: " .. reason, opts, function(w)
		helpers.assert_eq(step(w), false)
		helpers.assert_eq(w.notices, { w.text("llm.manual_prediction." .. reason) })
		helpers.assert_eq(#w.reads, 0)
		w.assert_logged("info", "Tone step refused (" .. reason .. ").")
	end)
end

World.it("reads nothing from a password field", { world = { secure = true } }, function(w)
	helpers.assert_eq(step(w), false)
	helpers.assert_eq(w.notices, { w.text(NO_TARGET_KEY) })
	helpers.assert_eq(#w.reads, 0)
	w.assert_logged("debug", "Tone step suppressed: secure field or excluded context.")
end)

World.it("reads nothing in an excluded application", { preferences = { ["llm.trigger.disabled_apps"] = { "editor" } } }, function(w)
	helpers.assert_eq(step(w), false)
	helpers.assert_eq(#w.reads, 0)
	w.assert_logged("info", "Tone step refused: the focused app is excluded from the AI.")
end)

World.it("reads nothing in a window it cannot name", { world = { focus = "" } }, function(w)
	helpers.assert_eq(step(w), false)
	helpers.assert_eq(w.notices, { w.text(NO_TARGET_KEY) })
	helpers.assert_eq(#w.reads, 0)
	w.assert_logged("warn", "Tone step refused: the focused window cannot be identified.")
end)

World.it("reports a read that was not accepted", BASE, function(w)
	w.on.read = function() return false end
	helpers.assert_eq(step(w), false)
	w.on.read = function() w.reads[#w.reads].done(false, nil, "no_selection") end
	helpers.assert_eq(step(w), false, "a read that ended in a refusal is no accepted step")
	w.on.read = function() read(w) end
	helpers.assert_eq(step(w), true)
end)





-- =========================================
-- =========================================
-- ========== 2/ While It Is Read ==========
-- =========================================
-- =========================================

for name, change in pairs({ ["the engine closed"] = CHANGES["the engine closed"], ["the user typed"] = CHANGES["the user typed"],
	["a settings transaction began"] = CHANGES["a settings transaction began"],
	["the offer changed"] = function(w) w.engine.dismiss() end, ["the daemon was paused"] = function(w) w.paused = true end }) do
	World.it("asks nothing when " .. name .. " during the read", BASE, function(w)
		step(w)
		helpers.assert_eq(w.reads[1].authorized(), true)
		change(w)
		helpers.assert_eq(w.reads[1].authorized(), false)
		local probes = w.focus_probes
		read(w)
		helpers.assert_eq(#w.chats, 0)
		helpers.assert_eq(w.focus_probes, probes)
		helpers.assert_eq(w.notices, {})
	end)
end

World.it("asks nothing when the focus moved during the read", BASE, function(w)
	step(w)
	w.focus = "x11:other"
	read(w)
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.notices, { w.text(NO_TARGET_KEY) })
	w.assert_logged("info", "Tone step refused: focus changed while the selection was read.")
end)

World.it("asks nothing when the user typed during the focus check", BASE, function(w)
	step(w)
	w.on.focus = function() w.on.focus = nil; w.engine.drop_tone("typing") end
	read(w)
	helpers.assert_eq(#w.chats, 0)
end)

World.it("explains in the log why there is nothing to rewrite", BASE, function(w)
	step(w)
	w.reads[1].done(false, nil, "no_selection")
	w.assert_logged("info", "Tone step ignored: nothing is selected.")
	step(w)
	w.reads[2].done(false, nil, "clipboard")
	w.assert_logged("warn", "Tone step ignored: the selection could not be read (clipboard).")
	step(w)
	read(w, "  ")
	w.assert_logged("info", "Tone step ignored: the selection is blank.")
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.notices, {})
end)

World.it("asks nothing without the ladder's prompt, a usable one, or a backend", BASE, function(w)
	local resolve = w.profile_settings.resolve_id
	for index, profile in ipairs({ false, { id = "tone_formal" }, { id = "tone_formal", system_single = "" } }) do
		w.profile_settings.resolve_id = function() return profile or nil end
		step(w)
		read(w)
		helpers.assert_eq(#w.chats, 0, "case " .. index)
	end
	w.assert_logged("error", "Tone step refused: the built-in prompt 'tone_formal' is missing.")
	w.assert_logged("error", "Tone prompt 'tone_formal' has no usable system prompt.", 2)
	w.profile_settings.resolve_id = resolve
	step(w)
	w.model = nil
	read(w)
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("warn", "No model selected")
end)





-- ==================================
-- ==================================
-- ========= 3/ The Request =========
-- ==================================
-- ==================================

World.it("asks for the selection alone, unstreamed, with a rewrite's budget", BASE, function(w)
	local chat = ask(w)
	helpers.assert_eq({ chat.backend, chat.target, chat.model }, { "ollama", World.ORIGIN, "local-model" })
	helpers.assert_eq(w.reads[1].focus, World.FOCUS)
	helpers.assert_contains(chat.messages[2].content, SELECTION)
	helpers.assert_eq(chat.delta, nil)
	local opts = chat.opts
	helpers.assert_eq({ opts.stream, opts.verify_local_model, opts.temperature, opts.max_tokens, opts.line_mode },
		{ false, true, 0.6, Rewrite.max_tokens(SELECTION), true })
	helpers.assert_true(type(opts.runtime_response) == "table")
	w.assert_logged("info", "Sending tone rewrite (backend=ollama, model=local-model, profile=tone_formal, 14 byte(s)).")
end)

World.it("fills the ladder's prompt from the settings", {
	preferences = { ["llm.generation.min_words"] = 4, ["llm.generation.max_words"] = 8 },
}, function(w)
	w.profile_settings.resolve_id = function(id)
		return { id = id, system_single = "{min_words}-{max_words}-{language}-{n}" }
	end
	helpers.assert_eq(ask(w).messages[1].content, "4-8-fr-1")
end)

World.it("withdraws the prediction pending, running or on offer", BASE, function(w)
	w.engine.on_char(" ", "Bonjour à tous ", { app_id = "kate" })
	ask(w)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.engine.predict("Bonjour à tous ")
	w.on.read = function() read(w) end
	step(w)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.engine.predict("Bonjour à tous ")
	w.last().done("et à toutes")
	step(w)
	helpers.assert_eq(w.rows(), {})
end)

World.it("supersedes its own step in flight, and only that one", BASE, function(w)
	local first = ask(w)
	helpers.assert_eq(w.cancels, {})
	ask(w)
	helpers.assert_eq(w.cancels, { "ollama" })
	w.assert_logged("info", "Shortcut 'tone' pressed again")
	first.done("REWRITE: " .. REWRITE)
	helpers.assert_eq(#w.replacements, 0, "the superseded answer replaces nothing")
	w.last().done("REWRITE: " .. REWRITE)
	helpers.assert_eq(#w.replacements, 1)
	ask(w)
	helpers.assert_eq(#w.cancels, 1, "a settled step has nothing to stop")
end)

World.it("goes on, and logs it, when the superseded step cannot be stopped", BASE, function(w)
	ask(w)
	w.on.cancel = function() return false end
	ask(w)
	w.assert_logged("error", "The superseded tone request could not be cancelled: termination refused.")
	w.on.cancel = function() error("no transport") end
	ask(w)
	w.assert_logged("error", "no transport")
	helpers.assert_eq(#w.chats, 3)
end)

World.it("counts for the minimum interval of the next automatic prediction", {
	preferences = { ["llm.trigger.min_request_interval_ms"] = 500 },
}, function(w)
	ask(w)
	w.engine.predict("Bonjour à tous ")
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.scheduler.activeCount(), 1)
end)

--- Runs `change` at the last focus or privacy check before the request leaves.
local function before_sending(w, boundary, change)
	local base_url
	base_url = function()
		w.on.base_url = nil
		w.on[boundary] = function() w.on[boundary] = nil; change(w) end
	end
	step(w)
	w.on.base_url = base_url
	read(w)
end

for name, change in pairs(CHANGES) do
	for _, boundary in ipairs({ "focus", "guard", "clock" }) do
		World.it("sends nothing when " .. name .. " during the last " .. boundary .. " check", BASE, function(w)
			w.ports.privacy_guard = function() if w.on.guard then w.on.guard() end return false end
			w.engine.init(w.ports)
			w.logs = {}
			before_sending(w, boundary, change)
			helpers.assert_eq(#w.chats, 0)
			helpers.assert_eq(w.logged("info", "Tone request dropped"), 0)
		end)
	end
end

World.it("sends nothing once the field changed or became private", BASE, function(w)
	before_sending(w, "clock", function() w.focus = "x11:other" end)
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("info", "Tone request dropped: the active text field changed before it was sent.")
	w.focus = World.FOCUS
	local private = false
	w.ports.privacy_guard = function() return private end
	w.engine.init(w.ports)
	before_sending(w, "clock", function() private = true end)
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("info", "Tone request dropped", 2)
end)
