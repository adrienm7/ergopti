--- tests/support/ai/engine/capture_world.lua

--- ==============================================================================
--- MODULE: Prediction Engine World With A Screen Capture
--- DESCRIPTION:
--- The prediction engine world plus a capture surface the case settles, for the
--- cases that drive a screen action.
--- ==============================================================================

local M = {}

local World = require("tests.support.prediction_engine_world")

--- Registers one case whose `w.captures` hold each capture the engine started.
--- A case's `on.capture` hook replaces what the surface answers.
--- @param name string The case.
--- @param opts table World.it() options.
--- @param body function Receives the world.
function M.it(name, opts, body)
	World.it(name, opts, function(w)
		w.captures = {}
		w.ports.capture_screen = function(_, _, on_done)
			local capture = { done = on_done, cancels = 0 }
			capture.handle = { path = "/nonexistent/screen.png",
				cancel = function() capture.cancels = capture.cancels + 1 end, discard = function() return true end }
			w.captures[#w.captures + 1] = capture
			if w.on.capture then return w.on.capture(capture) end
			return capture.handle
		end
		w.engine.init(w.ports)
		w.logs = {}
		body(w)
	end)
end

return M
