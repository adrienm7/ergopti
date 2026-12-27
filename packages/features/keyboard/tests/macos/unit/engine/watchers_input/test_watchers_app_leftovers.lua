--- tests/unit/keyboard/engine/watchers_input/test_watchers_app_leftovers.lua

--- ==============================================================================
--- MODULE: What the Application Tracker Leaves Behind
--- DESCRIPTION:
--- Between a tracker that ends and the next one, no stopped tracker is stopped
--- again, and an activation delivered before the tracker exists is no history.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.engine.watchers_input.desk_world")

helpers.describe("previous application: between two trackers", function()
	helpers.it("a tracker stopped at last is forgotten, even when no other can be made", function()
		Desk.run(function(w)
			w.on_watcher = function(watcher)
				watcher.refuses = 1
				function watcher.start() return false end
				return watcher
			end
			helpers.assert_nil(w.watchers.start_alt_tab_apps_hotkey())
			w.on_watcher = function() return nil end
			helpers.assert_nil(w.watchers.start_alt_tab_apps_hotkey())
			helpers.assert_eq(w.watchers_made[1].stops, 2)
			helpers.assert_eq(w.watchers.stop_alt_tab_apps_tracker(), true)
			helpers.assert_eq(w.watchers_made[1].stops, 2)
		end)
	end)

	helpers.it("an activation delivered while the tracker is made is not recorded", function()
		Desk.run(function(w)
			w.front = Desk.app("Mail", "com.apple.mail")
			w.on_watcher = function(watcher)
				w.activate("Old", "com.old")
				w.activate("Older", "com.older")
				return watcher
			end
			w.watchers.start_alt_tab_apps_hotkey()
			w.press("alt+f17")
			helpers.assert_eq(w.calls, {})
		end)
	end)
end)
