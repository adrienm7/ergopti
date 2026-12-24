--- tests/unit/ai/engine/prediction/test_engine_a_predict.lua

--- ==============================================================================
--- MODULE: Prediction Request Admission
--- DESCRIPTION:
--- When predict() sends and when it must not: another request in flight, changed
--- settings, an unknown or changed target field, no backend, and everything that
--- can happen while a native probe runs. An older admission sends nothing and
--- cleans nothing up, since what is on screen may belong to its successor.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.prediction.test_engine_a_world")

local TEXT = "Bonjour à tous "
local ANSWER = "et à toutes"
local API = { ["llm.models.selected"] = "api" }

--- A copy of the API entry with some fields changed.
local function entry_with(changes)
	local entry = {}
	for key, value in pairs(World.ENTRY) do entry[key] = value end
	for key, value in pairs(changes) do entry[key] = value end
	return entry
end





-- ============================================
-- ============================================
-- ========== 1/ A Request In Flight ==========
-- ============================================
-- ============================================

World.it("waits for the request in flight while its settings stand", {}, function(w)
	helpers.assert_nil(w.engine.predict(TEXT))
	helpers.assert_nil(w.engine.predict(TEXT))
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.cancels, {})
	helpers.assert_eq(w.chats[1].target, World.ORIGIN)
	helpers.assert_eq(w.chats[1].model, "local-model")
end)

World.it("asks nothing without text", {}, function(w)
	helpers.assert_nil(w.engine.predict(""))
	helpers.assert_nil(w.engine.predict(nil))
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.focus_probes, 0)
end)

World.it("retires the request in flight when the backend changed", {}, function(w)
	w.engine.predict(TEXT)
	w.preferences.set("llm.models.selected", "api")
	w.engine.predict(TEXT)
	helpers.assert_eq(w.cancels, { "ollama" })
	helpers.assert_eq({ w.last().backend, w.last().target, w.last().model }, { "api", World.ENTRY, "remote-model" })
	w.assert_logged("info", "Prediction in flight retired: its backend changed.")
end)

for field, case in pairs({
	entry = { id = "entry-2" }, provider = { provider = "openai" }, model = { model = "other" },
	endpoint = { base_url = "https://other" }, key = { token = "k2" },
}) do
	World.it("retires the request in flight when the API entry's " .. field .. " changed", { preferences = API }, function(w)
		w.engine.predict(TEXT)
		w.entry = entry_with(case)
		w.engine.predict(TEXT)
		helpers.assert_eq(#w.chats, 2)
		helpers.assert_eq(w.cancels, { "api" })
		w.assert_logged("info", "Prediction in flight retired: its " .. field .. " changed.")
	end)
end

World.it("retires the request in flight when its API entry is gone", { preferences = API }, function(w)
	w.engine.predict(TEXT)
	w.entry = nil
	helpers.assert_nil(w.engine.predict(TEXT))
	helpers.assert_eq(#w.chats, 1)
	helpers.assert_eq(w.engine.is_predicting(), false)
	w.assert_logged("info", "its entry changed")
end)

for name, case in pairs({
	["API entries"] = { "ai.engine.settings.api_entries", API, "entry" },
	["model settings"] = { "ai.engine.settings.profiles", {}, "endpoint" },
}) do
	World.it("retires the request in flight when the " .. name .. " cannot be read", { preferences = case[2] }, function(w)
		w.engine.predict(TEXT)
		w.without(case[1], function() helpers.assert_nil(w.engine.predict(TEXT)) end)
		helpers.assert_eq(#w.chats, 1)
		w.assert_logged("info", "its " .. case[3] .. " changed")
	end)
end

for name, change in pairs({ closed = function(w) w.close() end, taken = function(w) w.take_scope() end }) do
	World.it("sends no successor when the engine was " .. name .. " while the old request stopped", {}, function(w)
		w.engine.predict(TEXT)
		w.preferences.set("llm.models.selected", "api")
		w.on.cancel = function() w.on.cancel = nil; change(w) end
		helpers.assert_eq(w.engine.predict(TEXT), false)
		helpers.assert_eq(#w.chats, 1)
	end)
end

World.it("sends nothing without a backend, and says why", { world = { model = false } }, function(w)
	helpers.assert_nil(w.engine.predict(TEXT))
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.shows, {})
	w.assert_logged("warn", "No model selected")
end)





-- ====================================
-- ====================================
-- =========== 2/ The Field ===========
-- ====================================
-- ====================================

local NO_TARGET = "Prediction suppressed: the native typing target is unavailable or changed."

for name, probe in pairs({
	["is unknown"] = function() return "" end,
	["is not text"] = function() return 7 end,
	["cannot be probed"] = function() error("no display") end,
}) do
	World.it("sends nothing when the focused field " .. name, { ports = { focus_id = probe } }, function(w)
		helpers.assert_eq(w.engine.predict(TEXT), false)
		helpers.assert_eq(#w.chats, 0)
		w.assert_logged("info", NO_TARGET)
	end)
end

World.it("sends nothing on a driver that cannot name the field", { ports = { focus_id = false } }, function(w)
	helpers.assert_eq(w.engine.predict(TEXT), false)
	helpers.assert_eq(#w.chats, 0)
end)

World.it("sends nothing when the field changes between two probes", {}, function(w)
	w.on.focus = function() w.focus = "x11:" .. w.focus_probes end
	helpers.assert_eq(w.engine.predict(TEXT), false)
	helpers.assert_eq(#w.chats, 0)
	w.assert_logged("info", NO_TARGET)
end)

World.it("asks an unknown field once", { world = { focus = "" } }, function(w)
	w.engine.predict(TEXT)
	helpers.assert_eq(w.focus_probes, 1)
end)





-- ============================================
-- ============================================
-- ======= 3/ While A Native Probe Runs =======
-- ============================================
-- ============================================

--- Counts a boundary's calls and runs `change` during call `at`.
local function during(w, boundary, at, change)
	local calls = 0
	w.on[boundary] = function()
		calls = calls + 1
		if calls == at then w.on[boundary] = nil; change(w) end
	end
end

local CHANGES = {
	["the user typed again"] = function(w) w.engine.dismiss() end,
	["the engine closed"] = function(w) w.close() end,
	["a settings transaction began"] = function(w) w.take_scope() end,
	["the daemon was wired again"] = function(w) w.engine.init(w.ports) end,
}
local BARRIERS = { ["the field was probed"] = { "focus", 1 }, ["the field was probed again"] = { "focus", 2 },
	["the backend was resolved"] = { "base_url", 1 } }

for change_name, change in pairs(CHANGES) do
	for barrier_name, barrier in pairs(BARRIERS) do
		World.it("sends nothing when " .. change_name .. " while " .. barrier_name, {}, function(w)
			local hides
			during(w, barrier[1], barrier[2], function() change(w); hides = w.hides end)
			helpers.assert_eq(w.engine.predict(TEXT), false)
			helpers.assert_eq(#w.chats, 0)
			helpers.assert_eq(w.shows, {})
			helpers.assert_eq(w.hides, hides, "the older request cleans nothing up")
			helpers.assert_eq(w.logged("info", NO_TARGET), 0, "it is no longer its place to say so")
		end)
	end
end

for barrier_name, barrier in pairs(BARRIERS) do
	World.it("leaves a newer request alone when it started while " .. barrier_name, {}, function(w)
		during(w, barrier[1], barrier[2], function() w.engine.predict("Une autre phrase ") end)
		helpers.assert_eq(w.engine.predict(TEXT), false)
		helpers.assert_eq(#w.chats, 1)
		w.last().done(ANSWER)
		helpers.assert_eq(w.rows(), { ANSWER })
	end)
end

World.it("stops before the field when the exclusion check cancelled the request", {}, function(w)
	require("ai.engine.settings.trigger_settings").is_app_disabled = function() w.engine.dismiss(); return false end
	helpers.assert_eq(w.engine.predict(TEXT), false)
	helpers.assert_eq(w.focus_probes, 0)
end)

World.it("sends nothing when the request was cancelled while its prompt was built", {}, function(w)
	w.profile_settings.resolve_for_app = function()
		w.engine.dismiss()
		return { id = "raw", system_single = "{context}" }
	end
	helpers.assert_eq(w.engine.predict(TEXT), false)
	helpers.assert_eq(#w.chats, 0)
	helpers.assert_eq(w.shows, {})
end)

World.it("asks the exclusion list for the application, as the trigger did", {}, function(w)
	local asked = {}
	require("ai.engine.settings.trigger_settings").is_app_disabled = function(app, automatic)
		asked[#asked + 1] = { app or "none", automatic == true }
		return false
	end
	w.engine.predict(TEXT, { app_id = "kate" }, nil, true)
	w.engine.dismiss()
	w.engine.predict(TEXT)
	helpers.assert_eq(asked, { { "kate", true }, { "none", false } })
end)

World.it("refuses once the engine is closed or reconfigured, before the gate", {}, function(w)
	w.take_scope()
	helpers.assert_eq(w.engine.predict(TEXT), false)
	w.engine.release_configuration(w.scope)
	w.close()
	helpers.assert_eq(w.engine.predict(TEXT), false)
	helpers.assert_eq(w.secure_probes, 0)
	helpers.assert_eq(w.logs, {}, "a closed engine has nothing to explain")
end)
