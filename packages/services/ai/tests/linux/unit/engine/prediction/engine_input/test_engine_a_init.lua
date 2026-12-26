--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_init.lua

--- ==============================================================================
--- MODULE: Prediction Engine Wiring
--- DESCRIPTION:
--- init() from the daemon's options: what each port replaces, what a missing or
--- malformed one falls back to, what a new wiring stops and forgets, and when it
--- is refused. Also the one rule every entry point shares: a closed engine or one
--- under a settings transaction does nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Tone = require("ai.engine.prediction.tone")

local TEXT = "Bonjour à tous "
local ANSWER = "et à toutes"
local EDITOR = { app_id = "kate" }





-- ================================
-- ================================
-- ======== 1/ The Options ========
-- ================================
-- ================================

World.it("starts with the shipped triggers and says what it was wired with", { no_init = true }, function(w)
	helpers.assert_eq(w.engine.get_triggers(), { "//", ";;", "--" })
	helpers.assert_eq(w.engine.is_enabled(), true)
	helpers.assert_eq(w.engine.is_predicting(), false)
	helpers.assert_nil(w.engine.init(w.ports))
	w.assert_logged("success", "Prediction engine initialised (triggers=3, max_context=" .. w.engine.get_max_context() .. ").")
	helpers.assert_eq(w.engine.get_triggers(), { "//", ";;", "--" })
	local revision = w.engine.streaming_revision()
	w.engine.init(w.ports)
	helpers.assert_eq(w.engine.streaming_revision(), revision + 1)
end)

World.it("runs without options, and then admits no field", { no_init = true }, function(w)
	helpers.assert_nil(w.engine.init(nil))
	helpers.assert_eq(w.engine.predict(TEXT), false)
	helpers.assert_nil(w.engine.init("options"))
	helpers.assert_eq(w.engine.predict(TEXT), false)
	helpers.assert_eq(#w.chats, 0)
end)

--- The entry points a malformed port must not break, each with what proves it.
local MALFORMED = {
	overlay = function(w) w.engine.predict(TEXT); w.last().done(ANSWER); helpers.assert_eq(w.rows(), { ANSWER }) end,
	on_output = function(w)
		w.engine.predict(TEXT)
		w.last().done(ANSWER)
		helpers.assert_eq(w.engine.accept(1), true)
		w.assert_logged("warn", "observer", 0)
	end,
	apply_prediction = function(w)
		w.engine.predict(TEXT)
		w.last().done(ANSWER)
		helpers.assert_eq(w.engine.accept(1), false)
		w.assert_logged("error", "Prediction acceptance failed", 0)
	end,
	notify = function(w) w.buffer = ""; w.engine.trigger_now(); w.assert_logged("error", "No notice surface injected") end,
	is_paused = function(w) helpers.assert_eq(w.engine.trigger_now(), true) end,
	context = function(w) helpers.assert_eq(w.engine.trigger_now(), false); helpers.assert_eq(#w.notices, 1) end,
	focus_id = function(w) helpers.assert_eq(w.engine.predict(TEXT), false) end,
	read_selection = function(w)
		helpers.assert_eq(w.engine.shift_tone(Tone.MORE_FORMAL), false)
		w.assert_logged("error", "no selection surface was injected")
	end,
	replace_selection = function(w)
		helpers.assert_eq(w.engine.shift_tone(Tone.MORE_FORMAL), false)
		w.assert_logged("error", "no selection surface was injected")
	end,
	cancel_selection = function(w)
		w.engine.drop_tone("typing")
		helpers.assert_eq(w.engine.shutdown_runtime(), true, "there is no selection to stop")
	end,
	capture_screen = function(w)
		helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), false)
		w.assert_logged("error", "no capture surface was injected")
	end,
	on_offer = function(w) w.engine.predict(TEXT); w.last().done(ANSWER); w.assert_logged("warn", "observer", 0) end,
	on_generation = function(w) w.engine.predict(TEXT); w.last().done(ANSWER); w.assert_logged("warn", "observer", 0) end,
	on_dismiss = function(w)
		w.engine.predict(TEXT)
		w.last().done(ANSWER)
		w.engine.dismiss()
		w.assert_logged("warn", "observer", 0)
	end,
	on_live_change = function(w)
		helpers.assert_eq(w.engine.set_live("basic"), true)
		w.assert_logged("warn", "observer", 0)
	end,
	hotstring_preview_showing = function(w)
		w.engine.predict(TEXT, { automatic = true })
		w.last().done(ANSWER)
		helpers.assert_eq(w.rows(), { ANSWER })
	end,
	clock_ms = function(w)
		w.engine.predict(TEXT)
		helpers.assert_eq(#w.chats, 1, "the system's clock paces the requests")
	end,
	on_models_changed = function(w) helpers.assert_nil(w.profiles_init.on_models_changed) end,
}
for port, check in pairs(MALFORMED) do
	World.it("ignores a malformed " .. port, { ports = { [port] = 5 } }, check)
end

World.it("hands the model settings their port and observer", { no_init = true }, function(w)
	w.ports.on_models_changed = function() end
	w.engine.init(w.ports)
	helpers.assert_eq(w.profiles_init, { port = 11435, on_models_changed = w.ports.on_models_changed })
end)

World.it("refuses a port that lacks a method, at the wiring", { no_init = true }, function(w)
	for port, expected in pairs({ scheduler = "TimerScheduler lacks", http_client = "HttpClient lacks", overlay = "TooltipRenderer lacks" }) do
		local good = w.ports[port]
		w.ports[port] = {}
		helpers.assert_contains(tostring(helpers.assert_throws(function() w.engine.init(w.ports) end)), expected)
		w.ports[port] = good
	end
	helpers.assert_nil(w.http_client)
	w.ports.http_client = { post = function() end, cancel = function() end }
	w.engine.init(w.ports)
	helpers.assert_true(rawequal(w.http_client, w.ports.http_client))
end)

World.it("wires the driver's own timers without a scheduler", { ports = { scheduler = false } }, function(w)
	local Scheduler = require("core.events.timer_scheduler")
	local after, delay = Scheduler.after, nil
	Scheduler.after = function(seconds) delay = seconds; return { armed = false } end
	local ok, err = pcall(w.engine.on_char, " ", TEXT, EDITOR)
	Scheduler.after = after
	helpers.assert_eq({ ok, err }, { true })
	helpers.assert_true(type(delay) == "number", "the timer was asked of the driver's scheduler")
end)





-- =======================================
-- =======================================
-- ======== 2/ What It Reads Back ========
-- =======================================
-- =======================================

World.it("reads the AI switch from the settings", { no_init = true, disabled = true }, function(w)
	w.engine.init(w.ports)
	helpers.assert_eq(w.engine.is_enabled(), false)
	w.ai_on = true
	w.engine.init(w.ports)
	helpers.assert_eq(w.engine.is_enabled(), true)
end)

World.it("keeps the switch when the settings cannot tell", { disabled = true }, function(w)
	require("ai.engine.settings.profiles").is_enabled = nil
	helpers.assert_nil(w.engine.init(w.ports))
	helpers.assert_eq(w.engine.is_enabled(), false)
end)

World.it("starts on without model settings", { no_init = true, disabled = true }, function(w)
	w.without("ai.engine.settings.profiles", function() helpers.assert_nil(w.engine.init(w.ports)) end)
	helpers.assert_eq(w.engine.is_enabled(), true)
	w.assert_logged("success", "Prediction engine initialised")
end)

World.it("is refused when the model settings are", {}, function(w)
	w.on.profiles_init = function() return false end
	w.ai_on = false
	helpers.assert_eq(w.engine.init(w.ports), false)
	helpers.assert_eq(w.engine.is_enabled(), true)
end)

for name, change in pairs({ ["closed"] = function(w) w.close() end, ["reconfigured"] = function(w) w.take_scope() end }) do
	for _, boundary in ipairs({ "warmup_stop", "profiles_init", "is_enabled" }) do
		World.it("is refused when the engine is " .. name .. " during " .. boundary, {}, function(w)
			w.ai_on = false
			w.on[boundary] = function() w.on[boundary] = nil; change(w) end
			w.ports.triggers = boundary == "warmup_stop" and { "@@" } or nil
			helpers.assert_eq(w.engine.init(w.ports), false)
			helpers.assert_eq(w.engine.is_enabled(), true)
			helpers.assert_eq(w.engine.get_triggers(), { "//", ";;", "--" })
			w.assert_logged("success", "initialised", 0)
		end)
	end
end

World.it("is refused while the served model does not stop", {}, function(w)
	w.warmup_stops = false
	w.ports.triggers = { "@@" }
	helpers.assert_eq(w.engine.init(w.ports), false)
	helpers.assert_eq(w.engine.get_triggers(), { "//", ";;", "--" })
end)





-- ============================================
-- ============================================
-- ============= 3/ What It Stops =============
-- ============================================
-- ============================================

local PACED = { preferences = { ["llm.trigger.min_request_interval_ms"] = 500 } }

World.it("stops the debounce and the paced request, and forgets the interval", PACED, function(w)
	w.engine.on_char(" ", TEXT, EDITOR)
	w.engine.init(w.ports)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.engine.predict(TEXT)
	w.engine.dismiss()
	w.engine.predict(TEXT)
	helpers.assert_eq({ #w.chats, w.scheduler.activeCount() }, { 1, 1 })
	w.engine.init(w.ports)
	helpers.assert_eq(w.scheduler.activeCount(), 0)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 2, "the first request of a wiring is not held")
end)

World.it("removes the offer without calling it a dismissal", {}, function(w)
	w.engine.predict(TEXT)
	w.last().done(ANSWER)
	w.engine.init(w.ports)
	helpers.assert_eq(w.rows(), {})
	helpers.assert_eq(w.visible, false)
	helpers.assert_eq(w.dismissed, {})
end)

World.it("ignores what a request of the older wiring answers", {}, function(w)
	w.engine.predict(TEXT)
	w.engine.init(w.ports)
	w.last().done(ANSWER)
	helpers.assert_eq(w.rows(), {})
	helpers.assert_nil(w.engine.predict(TEXT))
	helpers.assert_eq(#w.chats, 2)
end)

World.it("ends live mode in silence, the screen action and the tone step", {}, function(w)
	w.engine.set_live("basic")
	local notices, changes = #w.notices, #w.live_changes
	w.ports.capture_screen = function()
		return { path = "/nonexistent", cancel = function() w.stopped = true end, discard = function() return true end }
	end
	w.engine.init(w.ports)
	helpers.assert_nil(w.engine.get_live())
	helpers.assert_eq({ #w.notices, #w.live_changes }, { notices, changes })
	w.engine.read_screen("llm_screen_region", "local")
	w.engine.shift_tone(Tone.MORE_FORMAL)
	w.engine.init(w.ports)
	helpers.assert_eq(w.stopped, true)
	helpers.assert_eq(w.reads[1].authorized(), false)
	w.assert_logged("info", "Screen reading dropped (engine initialised).")
end)

World.it("forgets the typed field and application", {}, function(w)
	w.engine.on_char("B", "B", { app_id = "kate", focus = "x11:first" })
	helpers.assert_eq(w.engine.get_agent_last_app(), "kate")
	w.engine.init(w.ports)
	helpers.assert_nil(w.engine.get_agent_last_app())
	w.engine.predict(TEXT)
	helpers.assert_eq(#w.chats, 1, "the text is in the field focused now")
end)





-- ====================================
-- ====================================
-- ======== 4/ A Closed Engine ========
-- ====================================
-- ====================================

World.it("stops no timer while a settings transaction runs", {}, function(w)
	w.engine.on_char(" ", TEXT, EDITOR)
	w.take_scope()
	helpers.assert_eq(w.engine.init(w.ports), false)
	helpers.assert_eq(w.scheduler.activeCount(), 1, "the transaction owns what is running")
end)

--- Every entry point, each asked while the engine must do nothing.
local ENTRIES = {
	init = function(w) return w.engine.init({ triggers = { "@@" } }) end,
	on_char = function(w) return w.engine.on_char(" ", TEXT, EDITOR) end,
	on_hotstring_expired = function(w) return w.engine.on_hotstring_expired(TEXT, EDITOR) end,
	predict = function(w) return w.engine.predict(TEXT) end,
	trigger_now = function(w) return w.engine.trigger_now() end,
	trigger_prompt = function(w) return w.engine.trigger_prompt("a b") end,
	toggle_live = function(w) return w.engine.toggle_live("basic") end,
	set_live = function(w) return w.engine.set_live(nil) end,
	shift_tone = function(w) return w.engine.shift_tone(Tone.MORE_FORMAL) end,
	read_screen = function(w) return w.engine.read_screen("llm_screen_region", "local") end,
}
for state, change in pairs({ closed = function(w) w.close() end, reconfigured = function(w) w.take_scope() end }) do
	for name, call in pairs(ENTRIES) do
		World.it("does nothing for " .. name .. " once " .. state, {}, function(w)
			w.ports.triggers = { "%%" }
			w.engine.init(w.ports)
			change(w)
			w.logs = {}
			local probes, hides, cancels = w.focus_probes, w.hides, w.selection_cancels
			helpers.assert_eq(call(w), false)
			helpers.assert_eq({ w.focus_probes, w.hides, w.selection_cancels }, { probes, hides, cancels })
			helpers.assert_eq({ #w.chats, #w.reads, #w.targets, #w.notices, w.secure_probes, w.scheduler.next_id }, { 0, 0, 0, 0, 0, 0 })
			helpers.assert_eq(w.logs, {})
			helpers.assert_eq(w.engine.get_triggers(), { "%%" })
		end)
	end
end
