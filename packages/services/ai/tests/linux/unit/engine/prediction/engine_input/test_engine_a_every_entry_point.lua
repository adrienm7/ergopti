--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_every_entry_point.lua

--- ==============================================================================
--- MODULE: Every Entry Point Of An Engine That Ended
--- DESCRIPTION:
--- After the shutdown, or while a settings transaction holds the engine, every
--- public entry point answers its refusal and touches nothing: no port of the
--- daemon, no saved setting, no timer, no notice, no log line. The same call on
--- a live engine is checked first, so no line of the table can pass for nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")
local Captures = require("tests.support.ai.engine.capture_world")
local Evdev = require("platform.input.evdev_codes")
local Tone = require("ai.engine.prediction.tone")

local WORD = "Bonjour à tous "
local EDITOR = { app_id = "kate" }
local TYPING = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false,
	["llm.trigger.after_hotstring"] = true }
local HOOKS = { "chat", "cancel", "secure", "url", "profiles_init", "is_enabled", "base_url", "foreground",
	"model_offer", "warmup_stop", "show", "hide", "clock", "focus", "paused", "read", "replace", "capture" }

local ENDINGS = {
	["after the shutdown"] = function(w) w.close() end,
	["during a settings transaction"] = function(w) w.take_scope() end,
}

--- Records every boundary touched from now on.
--- @return table touched Names, in order.
local function watch(w)
	local touched = {}
	local function note(name) touched[#touched + 1] = name end
	for _, name in ipairs(HOOKS) do w.on[name] = function() note(name) end end
	for name, method in pairs(w.preferences) do
		if type(method) == "function" then
			w.preferences[name] = function(...) note("preferences." .. name); return method(...) end
		end
	end
	local after = w.scheduler.after
	w.scheduler.after = function(...) note("timer"); return after(...) end
	w.logs, w.notices = {}, {}
	w.selection_cancels = 0
	return touched
end

--- Puts one prediction on offer.
local function offer(w)
	w.engine.predict(WORD, EDITOR)
	w.last().done("encore une fois")
	helpers.assert_eq(#w.rows(), 1)
end

local function live(w) helpers.assert_eq(w.engine.set_live("basic"), true) end

--- The key that takes the first prediction, with the modifiers the settings ask for.
local function first_slot(w)
	local mods = {}
	for _, role in ipairs(require("ai.engine.settings.navigation_settings").get()) do
		mods[role == "cmd" and "super" or role] = true
	end
	for code, slot in pairs(Evdev.DIGIT_ROW_SLOT) do
		if slot == 1 then return w.engine.handle_shortcut({ code = code, mods = mods }) end
	end
end

local function settled() return { pending = function() return false end } end





-- ============================
-- ============================
-- ======= 1/ The Table =======
-- ============================
-- ============================

--- Each entry point, what the engine holds before the call, and its refusal
--- (false, or nothing where « none » says so).
local ENTRY_POINTS = {
	{ "trigger_now", function(w) return w.engine.trigger_now(EDITOR) end },
	{ "trigger_prompt", function(w) return w.engine.trigger_prompt("basic", EDITOR) end },
	{ "trigger_prompt with a wrong value", function(w) return w.engine.trigger_prompt("") end },
	{ "toggle_live on", function(w) return w.engine.toggle_live("basic") end },
	{ "toggle_live off", function(w) return w.engine.toggle_live("basic") end, before = live },
	{ "set_live on", function(w) return w.engine.set_live("basic") end },
	{ "set_live off", function(w) return w.engine.set_live(nil) end, before = live },
	{ "set_live off when it is off", function(w) return w.engine.set_live(nil) end },
	{ "shift_tone", function(w) return w.engine.shift_tone(Tone.MORE_FORMAL, false) end },
	{ "translate_selection", function(w) return w.engine.translate_selection("de") end },
	{ "read_screen", function(w) return w.engine.read_screen("llm_screen_region", "local") end },
	{ "agent_selection", function(w) return w.engine.agent_selection() end },
	{ "agent_command", function(w) return w.engine.agent_command() end },
	{ "set_agent_mode", function(w) return w.engine.set_agent_mode("off") end },
	{ "toggle_agent_auto", function(w) return w.engine.toggle_agent_auto() end },
	{ "on_char", function(w) return w.engine.on_char(" ", WORD, EDITOR) end },
	{ "on_char over an offer", function(w) return w.engine.on_char(" ", WORD, EDITOR) end, before = offer },
	{ "on_hotstring_expired", function(w) return w.engine.on_hotstring_expired(WORD, EDITOR) end },
	{ "predict", function(w) return w.engine.predict(WORD, EDITOR) end },
	{ "init", function(w) return w.engine.init(w.ports) end },
	{ "note_user_activity", function(w) return w.engine.note_user_activity("pointer") end, before = offer },
	{ "accept", function(w) return w.engine.accept(1) end, before = offer },
	{ "select", function(w) return w.engine.select(1) end, before = offer },
	{ "handle_shortcut", first_slot, before = offer },
	{ "enable", function(w) return w.engine.enable() end },
	{ "disable", function(w) return w.engine.disable() end },
	{ "set_triggers", function(w) return w.engine.set_triggers({ "@@" }) end },
	{ "set_backend", function(w) return w.engine.set_backend("api") end },
	{ "set_model", function(w) return w.engine.set_model("other") end },
	{ "refresh_models", function(w) return w.engine.refresh_models() end },
	{ "download_model", function(w) return w.engine.download_model("other", "Other") end },
	{ "delete_model", function(w) return w.engine.delete_model("other", function() end) end },
	{ "acquire_configuration", function(w) return w.engine.acquire_configuration(settled()) end },
	{ "begin_api_selection", function(w) return w.engine.begin_api_selection() end, none = true },
	{ "warmup_target", function(w) return w.engine.warmup_target() end, none = true },
	{ "capture_runtime_response", function(w) return w.engine.capture_runtime_response() end, none = true },
}

--- The profile owner's methods this world leaves out, each recording its call.
local function complete_profiles(w, note)
	local profiles = package.loaded["ai.engine.settings.profiles"]
	for _, name in ipairs({ "refresh_models", "set_model", "disable" }) do
		profiles[name] = function() note("profiles." .. name); return true end
	end
	package.loaded["ai.engine.local_servers.model_download"] = {
		start = function() note("download"); return true end, shutdown = function() return true end }
	package.loaded["ai.engine.local_servers.model_delete"] = {
		start = function() note("delete"); return true end, cancel = function() return true end }
end

--- Runs a case with the ports the agent's and the screen's actions need.
local function it(name, body)
	Captures.it(name, { preferences = TYPING }, function(w)
		local restore = helpers.keep_loaded({ "ai.engine.local_servers.model_download",
			"ai.engine.local_servers.model_delete" })
		w.ports.ask_text = function() return true end
		w.engine.init(w.ports)
		local ok, err = pcall(body, w)
		restore()
		if not ok then error(err, 0) end
	end)
end

for _, case in ipairs(ENTRY_POINTS) do
	local name, call = case[1], case[2]

	it(name .. " does something on a live engine", function(w)
		if case.before then case.before(w) end
		local touched = watch(w)
		complete_profiles(w, function(what) touched[#touched + 1] = what end)
		local answer = call(w)
		helpers.assert_true(#touched > 0 or #w.logs > 0 or (answer ~= nil and answer ~= false),
			"the refusal below would prove nothing")
	end)

	for ending, finish in pairs(ENDINGS) do
		it(name .. " refuses and touches nothing " .. ending, function(w)
			if case.before then case.before(w) end
			finish(w)
			local touched = watch(w)
			complete_profiles(w, function(what) touched[#touched + 1] = what end)
			local rows = w.rows()
			local answer = call(w)
			if case.none then helpers.assert_nil(answer) else helpers.assert_eq(answer, false) end
			helpers.assert_eq({ touched, w.logs, w.notices, w.selection_cancels }, { {}, {}, {}, 0 })
			helpers.assert_eq(w.rows(), rows, "the offer is left as it was")
		end)
	end
end





-- ===========================================
-- ===========================================
-- ======= 2/ A Transaction's Own Rule =======
-- ===========================================
-- ===========================================

--- Withdrawals still work after a shutdown: only a transaction refuses them.
for name, call in pairs({
	withdraw = function(w) return w.engine.withdraw() end,
	cancel = function(w) return w.engine.cancel() end,
	dismiss = function(w) return w.engine.dismiss() end,
}) do
	it(name .. " leaves the engine to the settings transaction that holds it", function(w)
		offer(w)
		w.take_scope()
		local touched = watch(w)
		helpers.assert_eq(call(w), false)
		helpers.assert_eq({ touched, w.selection_cancels, #w.rows() }, { {}, 0, 1 })
	end)
end

for name, prepare in pairs({
	["another owner"] = function(w) w.take_scope(); return settled() end,
	["an engine that closed"] = function(w) w.take_scope(); w.close(); return w.scope end,
}) do
	it("applies no settings for " .. name, function(w)
		local owner = prepare(w)
		local touched = watch(w)
		helpers.assert_eq(w.engine.apply_configuration(owner, { enabled = false }), false)
		helpers.assert_eq({ touched, w.engine.is_enabled() }, { {}, true })
	end)
end
