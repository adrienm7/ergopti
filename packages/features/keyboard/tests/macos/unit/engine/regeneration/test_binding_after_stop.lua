--- tests/unit/keyboard/engine/regeneration/test_binding_after_stop.lua

--- ==============================================================================
--- MODULE: A Binding Begun After The Lifecycle Ended
--- DESCRIPTION:
--- A recovery attempt reads the virtual keyboard choice before it takes a token.
--- A shutdown finished inside that read leaves the attempt running over an ended
--- lifecycle, whose epoch no longer moves: the running flag alone refuses the
--- shortcuts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")

helpers.describe("a recovery attempt that outlives its lifecycle", function()
	helpers.it("binds no shortcut once the bridge is stopped", function()
		Fixture.with_remap(nil, function(remap, calls)
			local shut_down, stopped = nil, nil
			remap.set_virtual_keyboard_source(function()
				if shut_down then
					shut_down = nil
					stopped = remap.shutdown("quit")
				end
				return "auto"
			end)
			Fixture.activate(remap, calls)
			calls.fail_generation()
			shut_down = true
			for _, timer in ipairs(calls.adapter_timers) do
				if timer.running then timer:fire() end
			end
			helpers.assert_eq(stopped, true, "the shutdown completed inside the attempt")
			helpers.assert_eq(remap.is_running(), false)
			local refreshes = calls.classifier_refreshes

			helpers.assert_true(calls.deliver_all_ready(calls.current_token))
			helpers.assert_eq(calls.log_count("error", "lease ownership changed during F17 binding"), 1)
			helpers.assert_eq(calls.log_count("error", "pre-RESUME commit failed"), 0)
			helpers.assert_eq(calls.classifier_refreshes, refreshes, "the classifier is left alone")
		end)
	end)
end)
