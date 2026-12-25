--- tests/unit/ai/engine/prediction/engine_input/test_engine_a_keystroke_withdraws.lua

--- ==============================================================================
--- MODULE: What A Keystroke Withdraws
--- DESCRIPTION:
--- Typing dismisses a request in flight and an offer on screen, ends the screen
--- action and leaves an idle tooltip alone, whether the AI is on or has just
--- been switched off under an offer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.prediction_engine_world")

--- Types one character after the buffer.
local function type_one(w) w.engine.on_char("x", w.buffer .. "x", { app_id = "kate" }) end

local SHOWN = {
	["a request in flight"] = function(w) w.engine.predict(w.buffer) end,
	["an offer on screen"] = function(w) w.engine.predict(w.buffer); w.last().done("et à toutes") end,
}

for name, show in pairs(SHOWN) do
	World.it("withdraws " .. name, {}, function(w)
		show(w)
		local hides = w.hides
		type_one(w)
		helpers.assert_eq({ w.rows(), w.engine.is_predicting() and #w.chats == 0, w.hides }, { {}, false, hides + 1 })
	end)
end

World.it("hides nothing when nothing is shown", {}, function(w)
	local hides = w.hides
	type_one(w)
	w.engine.on_hotstring_expired(w.buffer, { app_id = "kate" })
	helpers.assert_eq(w.hides, hides)
end)

World.it("withdraws an offer when its preview expires", {
	preferences = { ["llm.trigger.after_hotstring"] = true, ["llm.trigger.while_hotstring_tooltip"] = false },
}, function(w)
	w.engine.predict(w.buffer)
	w.last().done("et à toutes")
	w.engine.on_hotstring_expired(w.buffer, { app_id = "kate" })
	helpers.assert_eq(w.rows(), {})
end)

World.it("names typing as what dropped a screen reading", {}, function(w)
	w.ports.capture_screen = function()
		return { path = "/nonexistent/screen.png", cancel = function() end, discard = function() return true end }
	end
	w.engine.init(w.ports)
	w.logs = {}
	w.engine.read_screen("llm_screen_region", "local")
	type_one(w)
	w.assert_logged("info", "Screen reading dropped (typing).")
end)
