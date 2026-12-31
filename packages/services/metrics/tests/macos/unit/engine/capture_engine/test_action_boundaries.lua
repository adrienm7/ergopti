--- tests/unit/metrics/engine/capture_engine/test_action_boundaries.lua

--- ==============================================================================
--- MODULE: Typing Around an Automatic Action
--- DESCRIPTION:
--- Without these, the time an expansion takes is counted as the user's silence,
--- or a typed row the outbox refused is lost with nothing in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

--- Restarts the engine and returns the listener it gives the synthetic input.
local function listen(w)
	local listener
	w.engine.stop()
	local register = w.synthetic.register_action_listener
	w.synthetic.register_action_listener = function(id, callback)
		listener = callback
		return register(id, callback)
	end
	w.engine.start({ is_paused = function() return false end })
	w.synthetic.register_action_listener = register
	w.state.is_secure_field = false
	return listener
end

helpers.describe("capture: automatic actions", function()
	World.it("measures the next key from the action, or from the last key without a clock", function(w)
		w.now = 2000000000
		local listener, clock = listen(w), w.hs.timer.absoluteTime
		local cases = {
			{ "a readable clock", clock, 30 },
			{ "a clock that raises", function() error("no clock") end, 130 },
			{ "a clock that answers nothing", function() return nil end, 130 },
			{ "a clock that answers a text", function() return "1" end, 130 },
		}
		for _, case in ipairs(cases) do
			w.type("a")
			w.wait(100)
			local epoch = {}
			w.synthetic.current_action_epoch = function() return epoch end
			w.hs.timer.absoluteTime = case[2]
			listener(epoch)
			w.hs.timer.absoluteTime = clock
			w.wait(30)
			w.type("b")
			local events = w.state.buffer_events
			helpers.assert_eq(events[#events][2], case[3], case[1])
			w.click()
		end
	end)

	World.it("says the typed row was refused and hands it over with the next key", function(w)
		local warnings = {}
		package.loaded["core.logger.engine.logger"].warn = function(_, message, ...)
			warnings[#warnings + 1] = string.format(message, ...)
		end
		w.type("a")
		local log, epoch = package.loaded["metrics.engine.journal.log_manager"], {}
		local accept = log.defer_flush_buffer
		w.synthetic.current_action_epoch = function() return epoch, w.now end
		log.defer_flush_buffer = function() return false end
		w.type("b")
		helpers.assert_eq({ #warnings, #w.rows }, { 1, 0 })
		helpers.assert_true(warnings[1]:find("keystats action buffer was not accepted for deferred flush", 1, true) ~= nil,
			warnings[1])
		log.defer_flush_buffer = accept
		w.type("c")
		helpers.assert_eq({ #warnings, w.rows[1].text, w.state.buffer_text }, { 1, "a", "c" })
	end)
end)
