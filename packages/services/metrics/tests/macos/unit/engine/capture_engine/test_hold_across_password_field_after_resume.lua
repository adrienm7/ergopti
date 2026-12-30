--- tests/unit/metrics/engine/capture_engine/test_hold_across_password_field_after_resume.lua

--- ==============================================================================
--- MODULE: A Modifier Held Across a Password Field After a Resume
--- DESCRIPTION:
--- Without this, the time a modifier was held inside a password field is stored
--- as an ordinary hold until the next change of window that follows a resume.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.metrics.engine.hs274_duplicate_count_fixture")

local COMMAND = 55

helpers.describe("held modifier: after a resume", function()
	helpers.it("is canceled by the password field it crosses, as before the resume", function()
		for _, resumed in ipairs({ false, true }) do
			Fixture.with_private_window_callback(Fixture.private_modifier_vectors[1], function(scenario, controls, engine)
				if resumed then
					helpers.assert_eq(engine.resync_context(), true)
					controls.ax_stops = 0
				end
				scenario.flags_changed(COMMAND, { cmd = true })
				controls.clock_ms = controls.clock_ms + 100
				controls.ax(true)
				controls.clock_ms = controls.clock_ms + 5000
				controls.ax(false)
				scenario.flags_changed(COMMAND, {})
				local holds = {}
				for _, event in ipairs(scenario.system_events) do
					if event.hold_ms then holds[#holds + 1] = event.hold_ms end
				end
				helpers.assert_eq(holds, {}, resumed and "after a resume" or "without a resume")
			end)
		end
	end)
end)
