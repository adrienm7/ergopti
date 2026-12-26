--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_quiescence.lua

--- ==============================================================================
--- MODULE: What Keeps The Engine From Being Quiet
--- DESCRIPTION:
--- A settings transaction may snapshot the engine only once nothing of it is
--- left in flight.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

local WORD = "Bonjour à tous "
local ANSWER = "encore une fois"
local EDITOR = { app_id = "kate" }
local BASE = { ["llm.trigger.debounce_ms"] = 300, ["llm.trigger.instant_on_word_end"] = false }

--- Takes the gate and asks for the snapshot a transaction would keep.
local function snapshot(w)
	w.take_scope()
	return w.engine.configuration_snapshot(w.scope)
end





-- ===============================
-- ===============================
-- ======= 1/ The Snapshot =======
-- ===============================
-- ===============================

World.it("snapshots an idle engine", {}, function(w)
	helpers.assert_eq(snapshot(w), { enabled = true })
end)

for name, busy in pairs({
	["a pause is armed"] = function(w) w.engine.on_char(" ", WORD, EDITOR) end,
	["a request is in flight"] = function(w) w.engine.predict(WORD, EDITOR) end,
	["a timer refused to stop"] = function(w)
		w.scheduler.cancel = function() return false end
		w.engine.on_char(" ", WORD, EDITOR)
		w.engine.withdraw()
	end,
	["a screen capture runs"] = function(w)
		w.ports.capture_screen = function()
			return { path = "/nonexistent/screen.png", cancel = function() end, discard = function() return true end }
		end
		w.engine.init(w.ports)
		helpers.assert_eq(w.engine.read_screen("llm_screen_region", "local"), true)
	end,
}) do
	World.it("refuses a snapshot while " .. name, { preferences = BASE }, function(w)
		busy(w)
		helpers.assert_nil(snapshot(w))
	end)
end
