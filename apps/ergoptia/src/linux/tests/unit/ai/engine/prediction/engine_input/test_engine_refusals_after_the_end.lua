--- tests/unit/ai/engine/prediction/engine_input/test_engine_refusals_after_the_end.lua

--- ==============================================================================
--- MODULE: Entry Points After The End, And Notices Nobody Saw
--- DESCRIPTION:
--- A closed engine and one whose settings are being rewritten answer nothing at
--- all, at every entry point. A refusal notice the desktop did not show names
--- its reason in the log. Live mode announces the prompt and the count it will
--- ask with, and a tone step tracks exactly the request it has in flight.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")

local SELECTION = "Salut les amis"
local BASE = { world = { buffer = "" } }

--- Presses the « more formal » step.
local function step(w) return w.engine.shift_tone(Tone.MORE_FORMAL, false) end

--- Answers the last selection read.
local function read(w, text) return w.reads[#w.reads].done(true, text or SELECTION, nil, "receipt") end





-- ================================
-- ================================
-- ======= 1/ After The End =======
-- ================================
-- ================================

local ENTRY_POINTS = {
	trigger_now = function(w) return w.engine.trigger_now() end,
	trigger_prompt = function(w) return w.engine.trigger_prompt("basic") end,
	toggle_live = function(w) return w.engine.toggle_live("basic") end,
	["set_live with a prompt"] = function(w) return w.engine.set_live("basic") end,
	["set_live off"] = function(w) return w.engine.set_live(nil) end,
	shift_tone = step,
	on_char = function(w) return w.engine.on_char(" ", w.buffer, { app_id = "editor" }) end,
	on_hotstring_expired = function(w) return w.engine.on_hotstring_expired(w.buffer, { app_id = "editor" }) end,
	predict = function(w) return w.engine.predict("Bonjour ", { app_id = "editor" }) end,
	init = function(w) return w.engine.init(w.ports) end,
}

local ENDINGS = {
	["after the shutdown"] = function(w) w.close() end,
	["during a settings transaction"] = function(w) w.take_scope() end,
}

for ending, finish in pairs(ENDINGS) do
	for name, call in pairs(ENTRY_POINTS) do
		World.it(name .. " does nothing " .. ending, {}, function(w)
			finish(w)
			w.logs, w.notices = {}, {}
			local hides = w.hides
			local answer = call(w)
			-- on_char and predict report nothing, or a refusal: never a success.
			helpers.assert_true(answer == nil or answer == false, "answered " .. tostring(answer))
			helpers.assert_eq({ w.notices, #w.chats, #w.reads, w.scheduler.activeCount(), w.hides },
				{ {}, 0, 0, 0, hides })
			local seen = {}
			for index, line in ipairs(w.logs) do seen[index] = line.level .. " " .. line.text end
			helpers.assert_eq(seen, {})
		end)
	end
end





-- =====================================
-- =====================================
-- ======= 2/ Notices Nobody Saw =======
-- =====================================
-- =====================================

local UNSEEN = {
	{ name = "an unknown prompt", reason = "unknown_prompt",
		press = function(w) w.engine.trigger_prompt("user_gone") end },
	{ name = "live mode on an unknown prompt", reason = "unknown_prompt",
		press = function(w) w.engine.set_live("user_gone") end },
	{ name = "a prediction with no provable field", reason = "text_target_unavailable", world = { focus = "" },
		press = function(w) w.engine.trigger_now() end },
	{ name = "a tone step in a password field", reason = "text_target_unavailable", world = { secure = true },
		press = step },
	{ name = "a tone step with no identified window", reason = "text_target_unavailable", world = { focus = "" },
		press = step },
	{ name = "a tone step whose window changed during the read", reason = "text_target_unavailable",
		press = function(w) step(w); w.focus = "x11:other:2"; read(w) end },
}

for _, case in ipairs(UNSEEN) do
	local world = { buffer = "Bonjour à tous ", notice_shown = false }
	for key, value in pairs(case.world or {}) do world[key] = value end
	World.it("names the refusal nobody saw: " .. case.name, { world = world }, function(w)
		case.press(w)
		w.assert_logged("warn", "The '" .. case.reason .. "' refusal notice was not shown.")
	end)
end





-- =======================================
-- =======================================
-- ======= 3/ What Live Mode Says ========
-- =======================================
-- =======================================

--- The notice live mode shows for a prompt and a count.
local function live_notice(w, count)
	for _, profile in ipairs(w.profile_settings.list_built_in()) do
		if profile.id == "basic" then
			local label = w.profile_settings.menu_label(profile, count)
			return (w.text("llm.live.on"):gsub("{1}", function() return label end))
		end
	end
	error("the built-in prompt 'basic' is missing")
end

local THREE = { preferences = { ["llm.profiles.num_predictions"] = 3 } }

World.it("announces live mode with the menu's prompt count", THREE, function(w)
	helpers.assert_eq(w.engine.set_live("basic"), true)
	helpers.assert_eq(w.notices, { live_notice(w, 3) })
end)

World.it("announces live mode with the binding's own count", THREE, function(w)
	helpers.assert_eq(w.engine.toggle_live("basic|2"), true)
	helpers.assert_eq(w.notices, { live_notice(w, 2) })
end)

World.it("warns about a tray that fails to redraw only when it fails", {}, function(w)
	helpers.assert_eq(w.engine.set_live("basic"), true)
	helpers.assert_eq(w.logged("warn", "Live mode observer failed"), 0)
end)





-- =================================================
-- =================================================
-- ======= 4/ The Tone Request In Flight ===========
-- =================================================
-- =================================================

--- Runs a step up to its request.
local function ask(w)
	helpers.assert_eq(step(w), true)
	read(w)
end

World.it("cancels the request a second step supersedes, once and silently", BASE, function(w)
	ask(w)
	step(w)
	helpers.assert_eq(w.cancels, { "ollama" })
	step(w)
	helpers.assert_eq(w.cancels, { "ollama" }, "a cancelled request is no longer in flight")
	helpers.assert_eq(w.logged("error", "could not be cancelled"), 0)
end)

World.it("has nothing to cancel once the rewrite was answered", BASE, function(w)
	ask(w)
	w.last().done("REWRITE: Bonjour à tous")
	step(w)
	helpers.assert_eq(w.cancels, {})
	helpers.assert_eq(w.logged("info", "pressed again"), 0)
end)

World.it("keeps tracking the newer request when the superseded one answers late", BASE, function(w)
	ask(w)
	ask(w)
	w.chats[1].done("REWRITE: trop tard")
	step(w)
	helpers.assert_eq(w.cancels, { "ollama", "ollama" })
end)

for name, case in pairs({
	["a refused termination"] = { answer = function() return false end, fragment = "termination refused" },
	["a raising backend"] = { answer = function() error("no child") end, fragment = "no child" },
}) do
	World.it("reports the superseded request it could not cancel: " .. name, BASE, function(w)
		ask(w)
		w.on.cancel = case.answer
		step(w)
		w.assert_logged("error", "The superseded tone request could not be cancelled: ")
		helpers.assert_eq(w.logged("error", case.fragment), 1)
	end)
end

for name, case in pairs({
	["a blank selection"] = { selection = "   " },
	["no model left to ask"] = { selection = SELECTION, before = function(w) w.model = false end },
}) do
	World.it("reports a step it could not start as not accepted: " .. name, BASE, function(w)
		w.on.read = function()
			if case.before then case.before(w) end
			read(w, case.selection)
		end
		helpers.assert_eq(step(w), false)
		helpers.assert_eq(#w.chats, 0)
	end)
end
