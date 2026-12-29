--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_native_timer_reentry.lua

--- ==============================================================================
--- MODULE: A Timer Whose Stop Delivers Something Else
--- DESCRIPTION:
--- Stopping a native timer can deliver another keystroke, Escape, a settings
--- transaction or the shutdown before it returns. Whatever it delivers, the text
--- of the stopped timer is asked about once or not at all, and a timer is always
--- stopped by the scheduler that armed it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local BASE = { preferences = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false,
	["llm.trigger.after_hotstring"] = true } }
local PACED = { preferences = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false,
	["llm.trigger.min_request_interval_ms"] = 5000 } }

--- Runs one event inside each of the next native stops of a timer. An event may
--- answer for the scheduler; without an answer the timer is really stopped. Set
--- before the timer is armed.
local function on_stops(w, ...)
	local events, count = { ... }, 0
	local real = w.scheduler.cancel
	w.scheduler.cancel = function(handle)
		count = count + 1
		local verdict = nil
		if events[count] then verdict = events[count](w) end
		if verdict ~= nil then return verdict end
		return real(handle)
	end
end

local function refuse() return false end
local function escape(w) w.engine.withdraw() end

--- Sends, settles and dismisses one request, so the next automatic one is paced.
local function sent_once(w)
	w.engine.predict(WORD, EDITOR)
	w.last().done(ANSWER)
	w.engine.dismiss()
end





-- ====================================
-- ====================================
-- ======= 1/ A Pause That Ends =======
-- ====================================
-- ====================================

World.it("sends nothing when Escape arrives while the elapsed pause is stopped", BASE, function(w)
	on_stops(w, escape)
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.engine.is_predicting(), false)
end)

World.it("asks only about the newer text when a word ends while the elapsed pause is stopped", BASE, function(w)
	on_stops(w, function() w.engine.on_char(" ", WORD .. "encore ", EDITOR) end)
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 0, "the older text is not sent")
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.last().messages[1].content, WORD .. "encore ")
end)

for name, event in pairs({
	["the shutdown arrives"] = function(w) w.close() end,
	["a settings transaction begins"] = function(w) w.take_scope() end,
	["the scheduler refuses"] = refuse,
}) do
	World.it("explains no decision about a letter when " .. name .. " as the old pause stops", BASE, function(w)
		-- Twice: a refused stop is tried again before the plan is asked
		on_stops(w, event, event)
		w.engine.on_char(" ", WORD, EDITOR)
		w.engine.on_char("e", WORD .. "e", EDITOR)
		w.assert_logged("debug", "No prediction armed", 0)
		helpers.assert_eq(w.engine.is_predicting(), false)
	end)
end

World.it("arms the pause at a preview's expiry over one canceled while it was being created", BASE, function(w)
	local after = w.scheduler.after
	w.scheduler.after = function(delay, fn)
		w.scheduler.after = after
		w.engine.withdraw()
		return after(delay, fn)
	end
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), true)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 1)
end)





-- ======================================
-- ======================================
-- ======= 2/ A Request Held Back =======
-- ======================================
-- ======================================

World.it("lets no settings transaction pass over a pacing timer still being stopped", PACED, function(w)
	sent_once(w)
	local answers = {}
	on_stops(w, function()
		w.take_scope()
		answers.during = w.engine.quiesce_configuration(w.scope)
	end)
	local after = w.scheduler.after
	w.scheduler.after = function(delay, fn)
		local handle = after(delay, fn)
		handle.armed = false
		return handle
	end
	w.engine.predict(WORD, EDITOR)
	answers.later = w.engine.quiesce_configuration(w.scope)
	helpers.assert_eq(answers, { during = false, later = true })
	helpers.assert_eq(w.scheduler.activeCount(), 0)
end)

World.it("holds nothing back when Escape arrives while an owed timer is stopped", PACED, function(w)
	sent_once(w)
	on_stops(w, refuse, escape)
	w.engine.on_char(" ", WORD, EDITOR)
	w.engine.withdraw()
	helpers.assert_eq(w.scheduler.activeCount(), 1, "the scheduler refused to stop it")
	w.engine.predict(WORD, EDITOR)
	helpers.assert_eq({ w.scheduler.activeCount(), #w.chats, w.engine.is_predicting() }, { 0, 1, false })
end)

World.it("asks for the focused field as often for a held request as for a sent one", PACED, function(w)
	w.engine.predict(WORD, EDITOR)
	local sent = w.focus_probes
	w.last().done(ANSWER)
	w.engine.dismiss()
	local before = w.focus_probes
	w.engine.predict(WORD, EDITOR)
	helpers.assert_eq(w.scheduler.activeCount(), 1, "the request is held")
	helpers.assert_eq(w.focus_probes - before, sent)
end)

World.it("stops a held request with the scheduler that armed it", PACED, function(w)
	sent_once(w)
	w.engine.predict(WORD, EDITOR)
	helpers.assert_eq(w.scheduler.activeCount(), 1, "the request is held")
	local strangers = 0
	w.scheduler.cancel = function() strangers = strangers + 1; return true end
	w.engine.dismiss()
	helpers.assert_eq({ w.scheduler.activeCount(), strangers }, { 0, 0 })
end)

World.it("keeps the newer request held when the older one's timer still fires", PACED, function(w)
	sent_once(w)
	w.engine.predict(WORD, EDITOR)
	local late = select(2, next(w.scheduler.pending)).fn
	w.engine.dismiss()
	w.engine.predict(WORD .. "encore ", EDITOR)
	late()
	helpers.assert_eq(#w.chats, 1, "the older request is not sent")
	helpers.assert_eq(w.scheduler.activeCount(), 1)
	w.engine.dismiss()
	helpers.assert_eq(w.scheduler.activeCount(), 0, "the newer timer is still known, so it can be stopped")
end)
