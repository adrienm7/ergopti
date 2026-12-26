--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_quiet_snapshot.lua

--- ==============================================================================
--- MODULE: What Keeps A Configuration Snapshot Back
--- DESCRIPTION:
--- A settings transaction may copy the engine's state only once nothing of the
--- AI is left running: an armed keystroke, a request in flight or a screen
--- capture each hold the snapshot back on their own.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

--- @return table|nil The snapshot a transaction takes right now.
local function snapshot(w)
	w.take_scope()
	return w.engine.configuration_snapshot(w.scope)
end

World.it("copies an idle engine's state", {}, function(w)
	helpers.assert_eq(snapshot(w), { enabled = true })
end)

local BUSY = {
	["an armed keystroke"] = function(w) w.engine.on_char(" ", w.buffer, { app_id = "kate" }) end,
	["a request in flight"] = function(w) w.engine.predict(w.buffer) end,
	["a screen capture"] = function(w)
		w.ports.capture_screen = function()
			return { path = "/nonexistent/screen.png", cancel = function() end, discard = function() return true end }
		end
		w.engine.init(w.ports)
		helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	end,
}

for name, start in pairs(BUSY) do
	World.it("copies nothing over " .. name, {}, function(w)
		start(w)
		helpers.assert_nil(snapshot(w))
		helpers.assert_eq(w.engine.quiesce_configuration(w.scope), true)
		helpers.assert_eq(w.engine.configuration_snapshot(w.scope), { enabled = true })
	end)
end

World.it("says which backend it switched to, how many triggers it holds and that it was switched off", {},
	function(w)
		helpers.assert_eq(w.engine.set_backend("api"), true)
		w.assert_logged("info", "Prediction backend set to 'api'.")
		w.engine.set_triggers({ ";;", "??" })
		w.assert_logged("info", "Triggers: 2 configured.")
		w.engine.disable()
		w.assert_logged("info", "Prediction engine disabled.")
	end)
