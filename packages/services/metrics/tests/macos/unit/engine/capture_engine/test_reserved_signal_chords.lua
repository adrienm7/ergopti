--- tests/unit/metrics/engine/capture_engine/test_reserved_signal_chords.lua

--- ==============================================================================
--- MODULE: Reserved Signal Chord Tests
--- DESCRIPTION:
--- The remapper's reserved signal keys arrive with modifier flags: the hand's
--- own ones on the hold marker, the Fn flag macOS sets on every function key
--- and the tags on the layer markers. None of them is a shortcut the user
--- struck.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local SIGNALS = {
	{ "the hold marker under a held Cmd", 110, { cmd = true } },
	{ "the layer exit marker with its Fn flag", 80, { fn = true } },
	{ "the layer entry marker with its Fn flag", 90, { fn = true } },
	{ "the tagged command marker", 90, { cmd = true, ctrl = true, alt = true, shift = true, fn = true } },
}

helpers.describe("capture: reserved signal keys carrying modifiers", function()
	for _, signal in ipairs(SIGNALS) do
		World.it("records no shortcut and keeps the run open for " .. signal[1], function(w)
			w.type("a")
			w.key(signal[2], nil, signal[3])
			helpers.assert_eq(w.shortcuts, {})
			helpers.assert_eq(#w.rows, 0)
			helpers.assert_eq(w.tokens(), { "a" })
		end)
	end
end)
