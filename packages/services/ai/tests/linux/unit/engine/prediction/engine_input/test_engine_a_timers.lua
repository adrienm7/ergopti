--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_timers.lua

--- ==============================================================================
--- MODULE: Prediction Timers That Misbehave
--- DESCRIPTION:
--- Schedulers that refuse, fire at once or fire late: a timer that could not be
--- armed leaves no pending state, a late one touches nothing newer than itself,
--- and a settings transaction only starts once every timer is stopped.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local WORD = "Bonjour à tous "
local EDITOR = { app_id = "kate" }
local BASE = { preferences = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false,
	["llm.trigger.after_hotstring"] = true } }
local UNSCHEDULED = "Inactivity prediction could not be scheduled: timer unavailable."

--- Counts cancellations through the scheduler; `answer` may replace the real one.
local function count_cancels(w, answer)
	local handles = {}
	local real = w.scheduler.cancel
	w.scheduler.cancel = function(handle)
		handles[#handles + 1] = handle
		if answer then return answer(real, handle, #handles) end
		return real(handle)
	end
	return handles
end





-- =========================================
-- =========================================
-- ========= 1/ Timers Never Armed =========
-- =========================================
-- =========================================

for name, answer in pairs({
	["nothing"] = function() return nil end,
	["no handle"] = function() return "timer" end,
	["a handle that is not armed"] = function() return { armed = false } end,
}) do
	World.it("gives up when the scheduler answers " .. name, BASE, function(w)
		local handles = count_cancels(w, function() return true end)
		w.scheduler.after = answer
		w.engine.on_char(" ", WORD, EDITOR)
		helpers.assert_eq(w.engine.is_predicting(), false)
		helpers.assert_eq(#handles, name == "a handle that is not armed" and 1 or 0)
		helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), false)
		w.assert_logged("error", UNSCHEDULED)
		w.assert_logged("error", "Hotstring-expiry prediction could not be scheduled: timer unavailable.")
	end)
end

World.it("stops a timer that came back unarmed with the scheduler that gave it", BASE, function(w)
	local after = w.scheduler.after
	local first = count_cancels(w, function(_, _, count) return count > 1 end)
	w.scheduler.after = function() return { armed = false } end
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(#first, 1, "the refused stop is owed")
	w.scheduler.after = after
	local second = count_cancels(w)
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(first, { first[1], first[1] })
	helpers.assert_eq(#second, 0)
end)

World.it("sends nothing from a timer that fires while it is being armed", BASE, function(w)
	local handles = count_cancels(w)
	local after = w.scheduler.after
	w.scheduler.after = function(delay, fn) fn(); return after(delay, fn) end
	w.engine.on_char(" ", WORD, EDITOR)
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(#handles, 1, "the handle that came back too late is stopped")
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.assert_logged("error", UNSCHEDULED)
	w.scheduler.after = after
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 1, "the next keystroke arms again")
end)





-- ================================
-- ================================
-- ======== 2/ Late Timers ========
-- ================================
-- ================================

World.it("ignores a superseded timer that still fires", BASE, function(w)
	local handles = count_cancels(w)
	w.engine.on_char(" ", WORD, EDITOR)
	local late = select(2, next(w.scheduler.pending)).fn
	w.engine.on_char(" ", WORD .. "encore ", EDITOR)
	local stopped = #handles
	late()
	helpers.assert_eq(#handles, stopped + 1, "its handle is stopped again")
	helpers.assert_eq(handles[#handles], handles[1])
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.engine.is_predicting(), true, "the newer timer still waits")
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.last().messages[1].content, WORD .. "encore ")
end)

World.it("stops its own handle when it fires", BASE, function(w)
	local handles = count_cancels(w)
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(#handles, 1)
end)

World.it("tells the exclusion list that typing asked", BASE, function(w)
	local asked
	require("ai.engine.settings.trigger_settings").is_app_disabled = function(app, automatic)
		asked = { app, automatic }
		return true
	end
	w.engine.on_char(" ", WORD, EDITOR)
	w.scheduler.test.advance(0.3)
	helpers.assert_eq(asked, { "kate", true })
	helpers.assert_eq(#w.chats, 0)
end)





-- ===========================================
-- ===========================================
-- ======= 3/ Changes While Dismissing =======
-- ===========================================
-- ===========================================

local CHANGES = { ["the engine closed"] = function(w) w.close() end,
	["a settings transaction began"] = function(w) w.take_scope() end }

for name, change in pairs(CHANGES) do
	World.it("arms nothing when " .. name .. " while the old request stopped", BASE, function(w)
		w.engine.predict(WORD, EDITOR)
		w.on.cancel = function() w.on.cancel = nil; change(w) end
		w.engine.on_char(" ", WORD, EDITOR)
		helpers.assert_eq(w.scheduler.next_id, 0)
	end)
	World.it("answers false to an expiry when " .. name .. " while the old request stopped", BASE, function(w)
		w.engine.predict(WORD, EDITOR)
		w.on.cancel = function() w.on.cancel = nil; change(w) end
		helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), false)
		helpers.assert_eq(w.scheduler.next_id, 0)
	end)
	World.it("sends nothing when " .. name .. " while the fired timer was stopped", BASE, function(w)
		w.engine.on_char(" ", WORD, EDITOR)
		count_cancels(w)
		w.on.secure = function() error("the gate must not be reached") end
		local handle = select(2, next(w.scheduler.pending))
		change(w)
		handle.fn()
		helpers.assert_eq(#w.chats, 0)
		helpers.assert_eq(w.secure_probes, 0)
	end)
end

World.it("answers false to an expiry while a refused timer is owed", BASE, function(w)
	local refuse = true
	count_cancels(w, function(real, handle) return not refuse and real(handle) end)
	w.engine.on_char(" ", WORD, EDITOR)
	w.engine.withdraw()
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), false)
	refuse = false
	helpers.assert_eq(w.engine.on_hotstring_expired(WORD, EDITOR), true)
end)

World.it("starts a settings transaction once the pending timer is stopped", BASE, function(w)
	w.engine.on_char(" ", WORD, EDITOR)
	w.take_scope()
	helpers.assert_eq(w.engine.quiesce_configuration(w.scope), true)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	helpers.assert_eq(w.engine.configuration_snapshot(w.scope), { enabled = true })
end)

World.it("refuses a settings transaction at the first timer it cannot stop", BASE, function(w)
	local handles = count_cancels(w, function() return false end)
	w.engine.on_char(" ", WORD, EDITOR)
	w.take_scope()
	helpers.assert_eq(w.engine.quiesce_configuration(w.scope), false)
	helpers.assert_eq(#handles, 1, "nothing else is attempted over it")
	helpers.assert_eq(w.cancels, {})
end)
