--- tests/unit/ai/engine/prediction/engine_input/test_engine_c_interrupted_steps.lua

--- ==============================================================================
--- MODULE: Steps A Native Call Interrupts
--- DESCRIPTION:
--- A native probe, a warmup stop or a refused send can change the engine while a
--- step waits for it. The step then sends nothing, blames nothing on the user's
--- window, and leaves neither a timer nor a request to cancel.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")

local WORD = "Bonjour à tous "
local EDITOR = { app_id = "kate" }
local BASE = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false }

--- @return table context An ordinary window, as the privacy owner names it.
local function native_context()
	return { app_id = "kate", title = "notes", native_identity = "window-1" }
end

--- Starts the engine again with another privacy guard and a broken scheduler:
--- the new guard is taken, then the wiring check raises.
--- @param w table The world.
--- @param context function|nil The privacy context, the same before and after.
local function restart_and_fail(w, context)
	local ports = {}
	for name, port in pairs(w.ports) do ports[name] = port end
	ports.privacy_context = context
	ports.privacy_guard = function() return false end
	ports.scheduler = {}
	local started, reason = pcall(w.engine.init, ports)
	helpers.assert_eq(started, false)
	helpers.assert_true(tostring(reason):find("TimerScheduler lacks", 1, true) ~= nil, tostring(reason))
end





-- ==========================================
-- ==========================================
-- ======= 1/ A Changed Privacy Guard =======
-- ==========================================
-- ==========================================

World.it("sends nothing on the word of a privacy guard replaced while it answered", { preferences = BASE },
	function(w)
		local probes = 0
		w.ports.privacy_guard = function()
			probes = probes + 1
			restart_and_fail(w, nil)
			return false
		end
		w.engine.init(w.ports)
		helpers.assert_eq(w.engine.predict(WORD, EDITOR), false)
		helpers.assert_eq(probes, 1)
		helpers.assert_eq(#w.chats, 0)
	end)

World.it("sends nothing when the guard is replaced while the window is read", { preferences = BASE }, function(w)
	local reads = 0
	local function context()
		reads = reads + 1
		if reads == 1 then restart_and_fail(w, w.ports.privacy_context) end
		return native_context()
	end
	w.ports.privacy_guard = function() return false end
	w.ports.privacy_context = context
	w.engine.init(w.ports)
	helpers.assert_eq(w.engine.predict(WORD, EDITOR), false)
	helpers.assert_eq(#w.chats, 0)
end)





-- =========================================
-- =========================================
-- ======= 2/ A Superseded Admission =======
-- =========================================
-- =========================================

World.it("does not blame the window for a request its focus probe canceled", { preferences = BASE }, function(w)
	w.on.focus = function()
		if w.focus_probes == 2 then
			w.engine.dismiss()
			w.focus = "x11:terminal:2"
		end
	end
	helpers.assert_eq(w.engine.predict(WORD, EDITOR), false)
	helpers.assert_eq(w.focus_probes, 2)
	w.assert_logged("info", "the native typing target is unavailable or changed", 0)
	helpers.assert_eq(#w.chats, 0)
end)

World.it("leaves no timer of a word typed while the engine was starting again", { preferences = BASE }, function(w)
	local typed = 0
	w.on.warmup_stop = function()
		typed = typed + 1
		w.engine.on_char(" ", WORD, EDITOR)
		helpers.assert_eq(w.scheduler.activeCount(), 1, "the word armed its pause")
	end
	w.engine.init(w.ports)
	helpers.assert_eq(typed, 1)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	helpers.assert_eq(w.engine.is_predicting(), false)
end)

World.it("keeps a preview's pause pending when the word typed during it could not be scheduled",
	{ preferences = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false,
		["llm.trigger.after_hotstring"] = true } }, function(w)
		local after, cancel = w.scheduler.after, w.scheduler.cancel
		-- Canceling the first pause delivers a keystroke whose own timer is refused.
		w.scheduler.cancel = function(timer)
			w.scheduler.cancel = cancel
			w.scheduler.after = function() return nil end
			w.engine.on_char(" ", WORD, EDITOR)
			w.scheduler.after = after
			return cancel(timer)
		end
		helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), true)
		helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), true)
		w.assert_logged("error", "prediction could not be scheduled: timer unavailable.")
		helpers.assert_eq(w.engine.on_hotstring_expired("Bonj", EDITOR), false)
		helpers.assert_eq({ w.engine.is_predicting(), w.scheduler.activeCount() }, { true, 1 },
			"the refused keystroke is not a pause left to withdraw")
		w.scheduler.test.advance(0.3)
		helpers.assert_eq({ w.engine.is_predicting(), w.scheduler.activeCount(), #w.chats }, { false, 0, 0 })
	end)





-- ====================================
-- ====================================
-- ======= 3/ A Refused Request =======
-- ====================================
-- ====================================

World.it("cancels nothing for a held request once every candidate was refused",
	{ preferences = { ["llm.profiles.num_predictions"] = 2, ["llm.trigger.min_request_interval_ms"] = 5000 } },
	function(w)
		w.on.chat = function() return false end
		w.engine.predict(WORD, EDITOR)
		w.assert_logged("warn", "could not be dispatched: backend unavailable.", #w.chats)
		helpers.assert_eq(w.engine.is_predicting(), false)
		local sent = #w.chats
		w.engine.predict(WORD, EDITOR)
		helpers.assert_eq({ #w.chats, w.engine.is_predicting() }, { sent, true }, "held by the minimum interval")
		w.engine.dismiss()
		helpers.assert_eq(w.cancels, {}, "no request reached the backend")
	end)

World.it("refuses the tone step at once when its built-in prompt is missing", {}, function(w)
	w.profile_settings.resolve_id = function() return nil end
	w.on.read = function() w.reads[#w.reads].done(true, "Salut les amis", nil, "receipt") end
	helpers.assert_eq(w.engine.shift_tone(Tone.MORE_FORMAL, false), false)
	helpers.assert_eq(#w.reads, 1)
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("error", "Tone step refused: the built-in prompt '")
end)
