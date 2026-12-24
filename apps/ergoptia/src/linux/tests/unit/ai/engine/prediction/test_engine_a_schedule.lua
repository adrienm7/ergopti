--- tests/unit/ai/engine/prediction/test_engine_a_schedule.lua

--- ==============================================================================
--- MODULE: Prediction Timers And Typing Triggers
--- DESCRIPTION:
--- Drives the typing entry points over a recording scheduler: which keystroke
--- arms a timer, for how long, what the timer sends, and who still owns a timer
--- the scheduler refused to stop. A refused or late timer must never send, and
--- no new one may be armed over it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local BASE = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false,
	["llm.trigger.after_hotstring"] = true }

--- BASE with some keys changed.
local function with(changes)
	local merged = {}
	for key, value in pairs(BASE) do merged[key] = value end
	for key, value in pairs(changes) do merged[key] = value end
	return { preferences = merged }
end

--- The one timer armed now.
local function armed(w)
	helpers.assert_eq(w.scheduler.activeCount(), 1, "one timer is armed")
	return select(2, next(w.scheduler.pending))
end

--- Makes the scheduler answer cancellations with `answer`, counting them.
local function script_cancel(w, answer)
	local calls = {}
	local real = w.scheduler.cancel
	w.scheduler.cancel = function(handle)
		calls[#calls + 1] = handle
		return answer(real, handle, #calls)
	end
	w.engine.init(w.ports)
	calls[1] = nil
	return calls
end





-- ========================================
-- ========================================
-- ======= 1/ What A Keystroke Arms =======
-- ========================================
-- ========================================

World.it("arms the debounce after a word and sends the typed text when it ends", with({}), function(w)
	helpers.assert_nil(w.engine.on_char(" ", WORD, EDITOR))
	helpers.assert_eq(armed(w).at, 0.3)
	w.assert_logged("debug", "Inactivity prediction scheduled in 300 ms.")
	helpers.assert_true(w.engine.is_predicting(), "an armed timer is a prediction pending")
	helpers.assert_eq(#w.chats, 0)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 1)
	w.last().done(ANSWER)
	helpers.assert_eq(w.engine.is_predicting(), false)
	local context = w.offered[1].context
	helpers.assert_eq({ context.app_id, context.automatic, context.live, context.input_chars }, { "kate", true, false, 0 })
	helpers.assert_eq(w.scheduler.activeCount(), 0)
end)

World.it("asks from a driver that names no application", with({}), function(w)
	w.engine.on_char(" ", WORD)
	w.scheduler.test.advance(0.3)
	w.last().done(ANSWER)
	helpers.assert_nil(w.offered[1].context.app_id)
	helpers.assert_eq(w.offered[1].context.automatic, true)
end)

World.it("arms nothing inside a word, and says so", with({}), function(w)
	w.engine.on_char("j", "Bonj", EDITOR)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.assert_logged("debug", "No prediction armed for this typing: the debounce plan decided none.")
end)

World.it("arms nothing without a typing context", with({}), function(w)
	w.engine.on_char(" ", "", EDITOR)
	helpers.assert_eq(w.engine.on_hotstring_expired(nil, EDITOR), false)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.assert_logged("debug", "No prediction armed: the typing context is empty.", 2)
end)

World.it("ignores a keystroke that is not text", with({}), function(w)
	w.engine.on_char(" ", WORD, EDITOR)
	w.engine.on_char(nil, WORD, EDITOR)
	w.engine.on_char(" ", nil, EDITOR)
	helpers.assert_eq(armed(w).id, 1, "the pending timer is left as it was")
end)

World.it("sends a typed trigger without its characters and without holding it back", with({}), function(w)
	w.engine.on_char("/", "Bonjour //", EDITOR)
	w.assert_logged("debug", "Explicit-trigger prediction scheduled in 300 ms.")
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(w.last().messages[#w.last().messages].content, "Bonjour ")
	w.last().done(ANSWER)
	local context = w.offered[1].context
	helpers.assert_eq({ context.app_id, context.automatic, context.input_chars }, { "kate", false, 2 })
	helpers.assert_eq(w.engine.get_suggestions()[1].deletes, 2, "accepting erases the trigger")
end)

World.it("fires a trigger from a driver that names no application", with({}), function(w)
	w.engine.on_char("/", "Bonjour //")
	w.scheduler.test.advance(0.3)
	w.last().done(ANSWER)
	helpers.assert_nil(w.offered[1].context.app_id)
end)

World.it("reads the triggers the daemon passes at init, and only a list of them", with({}), function(w)
	w.ports.triggers = { "@@" }
	w.engine.init(w.ports)
	helpers.assert_eq(w.engine.get_triggers(), { "@@" })
	w.ports.triggers = "@"
	w.engine.init(w.ports)
	helpers.assert_eq(w.engine.get_triggers(), { "@@" })
	w.engine.on_char("@", "mot@@", EDITOR)
	armed(w)
end)

World.it("only withdraws what is left once the AI is off", { preferences = BASE, disabled = true }, function(w)
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	helpers.assert_eq(w.hides, 1, "init's own hide: nothing was on offer to dismiss")
	w.assert_logged("debug", "No prediction asked for this keystroke: the AI is switched off.")
end)





-- =======================================
-- =======================================
-- ======= 2/ Typing Over An Offer =======
-- =======================================
-- =======================================

World.it("dismisses the offer and the request in flight at the next keystroke", with({}), function(w)
	w.engine.predict(WORD, EDITOR)
	w.engine.on_char("a", WORD .. "a", EDITOR)
	helpers.assert_eq(w.cancels, { "ollama" }, "the request in flight is withdrawn")
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.engine.predict(WORD, EDITOR)
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), { ANSWER })
	w.engine.on_char("a", WORD .. "a", EDITOR)
	helpers.assert_eq(w.rows(), {})
	helpers.assert_eq(#w.cancels, 1, "a settled request has nothing to withdraw")
end)

World.it("keeps the field of the first character for the whole word", with({}), function(w)
	w.engine.on_char("B", "B", { app_id = "kate", focus = "x11:first" })
	helpers.assert_eq(w.focus_probes, 0, "the admission of the key already proved its field")
	w.engine.on_char(" ", WORD, { app_id = "kate", focus = "x11:second" })
	w.focus = "x11:second"
	helpers.assert_eq(w.engine.predict(WORD, EDITOR), false, "the text was typed in the first field")
	w.focus = "x11:first"
	w.engine.predict(WORD, EDITOR)
	helpers.assert_eq(#w.chats, 1)
end)

for name, focus in pairs({ ["empty"] = "", ["unnamed"] = 12 }) do
	World.it("probes the field when the admission leaves it " .. name, with({}), function(w)
		w.focus = "x11:probed"
		w.engine.on_char("B", "B", { app_id = "kate", focus = focus })
		helpers.assert_eq(w.focus_probes, 1)
		w.focus = "x11:other"
		helpers.assert_eq(w.engine.predict(WORD, EDITOR), false)
	end)
end





-- ================================================
-- ================================================
-- =========== 3/ The Hotstring Preview ===========
-- ================================================
-- ================================================

local PREVIEW = { app_id = "kate", hotstring_preview_visible = true }
local BOTH = { ["llm.trigger.while_hotstring_tooltip"] = "both" }

World.it("waits for a hotstring preview to go, then asks at once", with({}), function(w)
	helpers.assert_eq(w.engine.shows_with_hotstring_rows(), false)
	w.engine.on_char(" ", WORD, PREVIEW)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.assert_logged("debug", "Typing prediction held for this keystroke: a hotstring preview is shown.")
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), true)
	helpers.assert_eq(armed(w).at, 0)
	w.assert_logged("debug", "Hotstring-expiry prediction scheduled in 0 ms.")
end)

World.it("asks beside the preview when both are shown, and not again at its expiry", with(BOTH), function(w)
	helpers.assert_eq(w.engine.shows_with_hotstring_rows(), true)
	w.engine.on_char(" ", WORD, PREVIEW)
	helpers.assert_eq(armed(w).at, 0.3)
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), false)
	w.assert_logged("debug", "it was asked beside the preview")
	helpers.assert_eq(armed(w).at, 0.3)
end)

World.it("asks nothing at the expiry when the user switched that off", with({ ["llm.trigger.after_hotstring"] = false }),
	function(w)
		helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), false)
		helpers.assert_eq(w.scheduler.activeCount(), 0)
		w.assert_logged("debug", "llm.trigger.after_hotstring is off")
	end)

World.it("asks nothing at the expiry while the AI is off", { preferences = BASE, disabled = true }, function(w)
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), false)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.assert_logged("debug", "No prediction asked at the preview's expiry: the AI is switched off.")
end)

World.it("replaces the pending timer at the expiry, and withdraws it inside a word", with({}), function(w)
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), true)
	helpers.assert_eq(armed(w).at, 0, "the debounce it replaces is stopped")
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD .. "enc", EDITOR), false)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.assert_logged("debug", "No prediction armed for this expiry")
end)

World.it("dismisses what is on offer or in flight before the expiry asks", with({}), function(w)
	w.engine.predict(WORD, EDITOR)
	w.engine.on_hotstring_expired(WORD, EDITOR)
	helpers.assert_eq(w.cancels, { "ollama" })
	w.scheduler.test.advance(0)
	w.last().done(ANSWER)
	w.engine.on_hotstring_expired(WORD, EDITOR)
	helpers.assert_eq(w.rows(), {})
end)

--- A world whose preview probe answers w.preview.
local function preview_world(changes)
	local opts = with(changes)
	opts.ports = {}
	return opts
end

--- Puts the preview probe in place.
local function probe_preview(w, probe)
	w.ports.hotstring_preview_showing = probe
	w.engine.init(w.ports)
	w.logs = {}
end

World.it("defers a timer that ends while a preview holds the window", preview_world({}), function(w)
	probe_preview(w, function() return true end)
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("debug", "Automatic prediction deferred: a hotstring tooltip is shown.")
	w.engine.on_char("/", "Bonjour //", EDITOR)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 1, "a typed trigger asked for it")
end)

World.it("sends beside the preview when both are shown", preview_world(BOTH), function(w)
	probe_preview(w, function() return true end)
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 1)
end)

for name, probe in pairs({ ["fails"] = function() error("no window") end, ["answers no boolean"] = function() return 1 end }) do
	World.it("sends when the preview probe " .. name, preview_world({}), function(w)
		probe_preview(w, probe)
		w.engine.on_char(" ", WORD, EDITOR)
		w.scheduler.test.advance(0.3)
		helpers.assert_eq(#w.chats, 1)
	end)
end





-- ===========================================
-- ===========================================
-- ======= 4/ Who Owns A Refused Timer =======
-- ===========================================
-- ===========================================

for name, refusal in pairs({
	["refuses"] = function() return false end,
	["answers no literal true"] = function() return "closed" end,
	["fails"] = function() error("the loop is closing") end,
}) do
	World.it("arms nothing over a timer whose cancellation " .. name, with({}), function(w)
		local stopped = false
		local calls = script_cancel(w, function(real, handle)
			if stopped then return real(handle) end
			return refusal()
		end)
		w.engine.on_char(" ", WORD, EDITOR)
		w.engine.on_char(" ", WORD .. " ", EDITOR)
		helpers.assert_eq(w.scheduler.next_id, 1, "no second timer")
		helpers.assert_eq(w.engine.runtime_pending(), true, "the engine still owes a cancellation")
		helpers.assert_eq(calls[#calls], calls[1], "it is always the same timer")
		stopped = true
		helpers.assert_eq(w.engine.runtime_pending(), false)
		local settled = #calls
		helpers.assert_eq(w.engine.runtime_pending(), false)
		helpers.assert_eq(#calls, settled, "a retired timer is not stopped twice")
		w.engine.on_char(" ", WORD, EDITOR)
		armed(w)
	end)
end

World.it("stops a timer with the scheduler that armed it", with({}), function(w)
	local first = w.scheduler
	local refuse, stopped = true, 0
	local real = first.cancel
	first.cancel = function(handle)
		stopped = stopped + 1
		if refuse then return false end
		return real(handle)
	end
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.engine.init(w.ports), false, "the refused timer blocks a new wiring")
	refuse, stopped = false, 0
	first.cancel = function() error("a cancel replaced since is not the one that armed it") end
	helpers.assert_eq(w.engine.runtime_pending(), false)
	helpers.assert_eq(stopped, 1, "the function captured with the timer ran, not the field")
end)

World.it("asks once for a cancellation that re-enters the engine", with({}), function(w)
	local nested
	local calls = script_cancel(w, function(real, handle, count)
		if count == 1 then return false end
		nested = w.engine.runtime_pending()
		return real(handle)
	end)
	w.engine.on_char(" ", WORD, EDITOR)
	w.engine.withdraw()
	helpers.assert_eq(#calls, 1)
	helpers.assert_eq(w.engine.runtime_pending(), false)
	helpers.assert_eq(nested, true, "the inner call sees the cancellation still running")
	helpers.assert_eq(#calls, 2)
end)

--- Arms a timer, lets a preview expire over it, and runs `during` while it is stopped.
local function replace_while(w, during)
	script_cancel(w, function(real, handle)
		during()
		return real(handle)
	end)
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), false)
	helpers.assert_eq(w.scheduler.next_id, 1, "nothing is armed after the change")
end

World.it("arms nothing when the engine closed while the previous timer stopped", with({}), function(w)
	replace_while(w, function() w.close() end)
end)

World.it("arms nothing when a settings transaction began while the previous timer stopped", with({}), function(w)
	replace_while(w, function() w.take_scope() end)
end)

World.it("arms nothing when the previous timer cannot be stopped", with({}), function(w)
	script_cancel(w, function() return false end)
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), false)
	helpers.assert_eq(w.scheduler.next_id, 1)
end)
