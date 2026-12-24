--- tests/unit/ai/engine/prediction/test_engine_a_pacing.lua

--- ==============================================================================
--- MODULE: Prediction Pacing And Withdrawal In Flight
--- DESCRIPTION:
--- The minimum interval between two automatic requests, and what ends a request
--- that is waiting or running: another window, a private field, changed settings,
--- a newer request, a closed engine. Whatever arrives afterwards is ignored.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")

local TEXT = "Bonjour à tous "
local ANSWER = "et à toutes"
local INTERVAL_MS = 500
local PACED = { preferences = { ["llm.trigger.min_request_interval_ms"] = INTERVAL_MS, ["llm.display.streaming"] = true } }
local UNPACED = "Prediction could not be paced: timer unavailable."
local MOVED = "Prediction withdrawn: another native window took the focus."
local PROMPT = { id = "user_x", label = "X", system_single = "{context}" }

--- Sends and settles one request, then lets `elapsed` seconds pass.
local function after_one(w, elapsed)
	w.engine.predict(TEXT)
	w.last().done(ANSWER)
	w.engine.dismiss()
	w.scheduler.test.advance(elapsed or 0.1)
	w.logs = {}
end

--- The one timer armed now.
local function armed(w)
	helpers.assert_eq(w.scheduler.activeCount(), 1)
	return select(2, next(w.scheduler.pending))
end





-- =======================================
-- =======================================
-- ======= 1/ The Minimum Interval =======
-- =======================================
-- =======================================

World.it("holds an automatic request until the interval has passed", PACED, function(w)
	after_one(w)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_true(math.abs(armed(w).at - INTERVAL_MS / 1000) < 1e-9, "due " .. armed(w).at)
	helpers.assert_eq(w.engine.is_predicting(), true)
	helpers.assert_eq(w.visible, true, "the wait is shown")
	w.scheduler.test.advance(0.4)
	helpers.assert_eq(#w.chats, 2)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), { ANSWER })
end)

World.it("holds live mode's request as any automatic one", PACED, function(w)
	after_one(w)
	w.engine.predict(TEXT, nil, { profile = PROMPT, live = true })
	helpers.assert_eq(#w.chats, 1)
	w.assert_logged("info", "Sending live prediction request")
	w.scheduler.test.advance(0.4)
	helpers.assert_eq(#w.chats, 2)
end)

World.it("never holds a typed trigger or a named prompt", PACED, function(w)
	after_one(w)
	w.engine.predict(TEXT, { explicit = true })
	helpers.assert_eq(#w.chats, 2)
	w.engine.dismiss()
	w.engine.predict(TEXT, nil, { profile = PROMPT })
	helpers.assert_eq(#w.chats, 3)
	w.engine.dismiss()
	w.engine.predict(TEXT, { explicit = "yes" })
	helpers.assert_eq(#w.chats, 3, "only a literal true is explicit")
end)

World.it("counts the interval from the last request sent, whatever its kind", PACED, function(w)
	after_one(w, 1)
	w.engine.predict(TEXT, { explicit = true })
	w.engine.dismiss()
	w.scheduler.test.advance(0.1)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 2)
end)

World.it("never holds the later variants of one request", {
	preferences = { ["llm.trigger.min_request_interval_ms"] = INTERVAL_MS, ["llm.models.selected"] = "api",
		["llm.profiles.num_predictions"] = 2 },
}, function(w)
	w.engine.predict(TEXT)
	w.last().done(ANSWER)
	helpers.assert_eq(#w.chats, 2)
end)





-- ========================================
-- ========================================
-- ======== 2/ A Pacing Timer Lost ========
-- ========================================
-- ========================================

--- Replaces the scheduler's timers and asks while the interval runs.
local function pace_with(w, after)
	after_one(w)
	local stopped = {}
	local cancel = w.scheduler.cancel
	w.scheduler.cancel = function(handle) stopped[#stopped + 1] = handle; return cancel(handle) end
	w.scheduler.after = after(w.scheduler.after)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	w.assert_logged("error", UNPACED)
	return stopped
end

World.it("gives up when the pacing timer is not armed", PACED, function(w)
	local handle = { armed = false }
	local stopped = pace_with(w, function() return function() return handle end end)
	helpers.assert_eq(#stopped, 1)
	helpers.assert_true(rawequal(stopped[1], handle), "the useless handle is given back")
end)

World.it("gives up when there is no pacing timer", PACED, function(w)
	helpers.assert_eq(pace_with(w, function() return function() end end), {})
end)

World.it("gives up when the pacing timer is no handle", PACED, function(w)
	pace_with(w, function() return function() return "timer" end end)
end)

World.it("sends nothing from a pacing timer that fires while it is being armed", PACED, function(w)
	local stopped = pace_with(w, function(after) return function(delay, fn) fn(); return after(delay, fn) end end)
	helpers.assert_eq(#stopped, 1)
end)

World.it("gives up when an older timer still cannot be stopped", PACED, function(w)
	after_one(w)
	local cancel = w.scheduler.cancel
	w.scheduler.cancel = function() return false end
	w.engine.predict(TEXT)
	w.engine.dismiss()
	helpers.assert_eq(w.engine.runtime_pending(), true)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.scheduler.next_id, 1, "nothing is armed over it")
	w.scheduler.cancel = cancel
end)

World.it("leaves a newer request alone when stopping the older timer started it", PACED, function(w)
	after_one(w)
	local cancel, refuse = w.scheduler.cancel, true
	w.scheduler.cancel = function(handle)
		if refuse then return false end
		w.engine.dismiss()
		w.engine.predict("Une autre phrase ", { explicit = true })
		return cancel(handle)
	end
	w.engine.predict(TEXT)
	w.engine.dismiss()
	refuse = false
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 2)
	helpers.assert_eq(w.last().messages[1].content, "Une autre phrase ")
	helpers.assert_eq(w.engine.is_predicting(), true)
end)

World.it("ignores a superseded pacing timer that still fires", PACED, function(w)
	after_one(w)
	w.engine.predict(TEXT)
	local late = armed(w)
	w.engine.dismiss()
	local stopped = {}
	w.scheduler.cancel = function(handle) stopped[#stopped + 1] = handle; return true end
	w.engine.predict(TEXT)
	late.fn()
	helpers.assert_eq(#stopped, 1, "its handle is given back again")
	helpers.assert_eq(#w.chats, 1)
	w.scheduler.test.advance(0.5)
	helpers.assert_eq(#w.chats, 2, "the newer one still fires")
	helpers.assert_eq(#stopped, 2)
end)





-- =============================================
-- =============================================
-- ======= 3/ Withdrawn Before It Leaves =======
-- =============================================
-- =============================================

World.it("sends nothing to another window's model once the wait is over", PACED, function(w)
	after_one(w)
	w.engine.predict(TEXT)
	w.focus = "x11:other"
	w.scheduler.test.advance(0.4)
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.visible, false)
	w.assert_logged("info", MOVED)
end)

for name, change in pairs({
	["the engine closed"] = function(w) w.close() end,
	["a settings transaction began"] = function(w) w.take_scope() end,
}) do
	World.it("sends nothing when " .. name .. " during the wait", PACED, function(w)
		after_one(w)
		w.engine.predict(TEXT)
		local timer = armed(w)
		local probes = w.focus_probes
		change(w)
		timer.fn()
		helpers.assert_eq(#w.chats, 1)
		helpers.assert_eq(w.focus_probes, probes)
	end)
end





-- ==========================================
-- ==========================================
-- ======= 4/ Withdrawn While It Runs =======
-- ==========================================
-- ==========================================

World.it("offers nothing in another window", {}, function(w)
	w.engine.predict(TEXT)
	w.focus = "x11:other"
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), {})
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_eq(w.cancels, { "ollama" })
	helpers.assert_eq(w.generations, {})
	w.assert_logged("info", MOVED)
end)

World.it("offers nothing once the field became private", {}, function(w)
	local private = false
	w.ports.privacy_guard = function() return private end
	w.engine.init(w.ports)
	w.engine.predict(TEXT)
	private = true
	local probes = w.focus_probes
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), {})
	helpers.assert_eq(w.focus_probes, probes, "a private field needs no focus probe")
	w.assert_logged("info", MOVED)
end)

World.it("draws no partial with settings changed since", PACED, function(w)
	w.engine.predict(TEXT)
	w.preferences.set("llm.models.selected", "api")
	w.last().delta(ANSWER)
	helpers.assert_eq(w.rows(), {})
	helpers.assert_eq(w.cancels, { "ollama" })
	w.assert_logged("info", "Prediction retired: its backend changed while it was in flight.")
end)

for name, change in pairs({
	["the user typed again"] = function(w) w.engine.dismiss() end,
	["the engine closed"] = function(w) w.close() end,
	["a settings transaction began"] = function(w) w.take_scope() end,
}) do
	World.it("ignores what arrives after " .. name, PACED, function(w)
		w.engine.predict(TEXT)
		change(w)
		local shows, probes = #w.shows, w.focus_probes
		w.last().delta(ANSWER)
		w.last().done(ANSWER)
		helpers.assert_eq(w.rows(), {})
		helpers.assert_eq({ #w.shows, w.focus_probes }, { shows, probes })
	end)
	for _, boundary in ipairs({ "focus", "guard" }) do
		World.it("drops the answer when " .. name .. " during its " .. boundary .. " check", {}, function(w)
			w.ports.privacy_guard = function() if w.on.guard then w.on.guard() end return false end
			w.engine.init(w.ports)
			w.engine.predict(TEXT)
			w.on[boundary] = function() w.on[boundary] = nil; change(w); w.hides = 0 end
			w.last().done(ANSWER)
			helpers.assert_eq(w.rows(), {})
			helpers.assert_eq(w.generations, {})
			helpers.assert_eq(w.hides, 0, "the older request hides nothing")
			w.assert_logged("info", MOVED, 0)
		end)
	end
end

World.it("defers the offer to a hotstring preview drawn meanwhile", PACED, function(w)
	w.ports.hotstring_preview_showing = function() return w.preview end
	w.engine.init(w.ports)
	w.logs = {}
	for _, case in ipairs({ { { automatic = true } }, { nil, { profile = PROMPT, live = true } } }) do
		w.preview = false
		w.engine.predict(TEXT, case[1], case[2])
		w.scheduler.test.advance(1)
		w.preview = true
		local shows = #w.shows
		w.last().done(ANSWER)
		helpers.assert_eq(#w.shows, shows)
		helpers.assert_eq(w.rows(), {})
		w.engine.dismiss()
	end
	w.assert_logged("debug", "Prediction not shown: a hotstring tooltip is shown.", 2)
	w.engine.predict(TEXT, { automatic = "yes" }, { profile = PROMPT })
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), { ANSWER }, "a request the user made covers the preview")
end)
