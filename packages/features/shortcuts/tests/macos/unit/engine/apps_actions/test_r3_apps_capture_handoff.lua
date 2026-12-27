--- tests/unit/shortcuts/engine/apps_actions/test_r3_apps_capture_handoff.lua

--- ==============================================================================
--- MODULE: App Actions Accepted While a Copy Timer Delivers
--- DESCRIPTION:
--- A copy timer whose delivery is running is handed off, not cleanup debt: a
--- sibling action of the same parent is still accepted while that delivery
--- gives the clipboard back after a failed read.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

helpers.describe("an action during a failing copy delivery", function()
	helpers.it("opens System Settings while the clipboard is given back", function()
		World.run(function(w)
			local accepted
			w.app_id = "Finder"
			w.on_get = function() error("read exploded") end
			w.on_write = function() accepted = w.apps.open_settings() end
			helpers.assert_eq(w.apps.copy_or_open_path(), true)
			w.run_timers()
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(w.logged("error", "Finder path read failed"), 1)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)
end)
