--- tests/unit/metrics/engine/context_tracker/test_field_of_former_run.lua

--- ==============================================================================
--- MODULE: The Field of a Former Run
--- DESCRIPTION:
--- Without this, once the metrics were turned off and on, the first focus change
--- releases a field of the former run on the new observer: macOS refuses, an
--- error is logged at every focus change and no autocorrect is seen any more.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.metrics.engine.hs274_duplicate_count_fixture")

helpers.describe("observer: after the metrics were turned off and on", function()
	helpers.it("releases no field it never watched", function()
		Fixture.with_private_window_callback(Fixture.private_modifier_vectors[1], function(_, controls, engine)
			local control = { is_paused = function() return false end }
			local AX = hs.axuielement
			local released = 0
			helpers.assert_eq(engine.stop(), true)
			local observer
			local function chain(self) return self end
			observer = { addWatcher = chain, start = chain, stop = chain,
				removeWatcher = function(self) released = released + 1; return self end,
				callback = function(self, callback) controls.ax_callback = callback; return self end }
			AX.observer.new = function() return observer end
			AX.applicationElement = function() return { attributeValue = function() return nil end } end
			helpers.assert_eq(engine.start(control), true)
			controls.activation_callback("Firefox", hs.application.frontmostApplication())
			local field = { attributeValue = function(_, name) return name == "AXRole" and "AXTextField" or nil end }
			controls.ax_callback(observer, field, "AXFocusedUIElementChanged", {})
			local seen = released
			controls.ax_stops, controls.unsubscribes = 0, 0
			observer.stop = function(self) controls.ax_stops = 1; return self end
			helpers.assert_eq(seen, 0)
		end)
	end)
end)
