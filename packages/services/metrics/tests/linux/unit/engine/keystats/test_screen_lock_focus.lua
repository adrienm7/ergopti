--- tests/unit/metrics/engine/keystats/test_screen_lock_focus.lua

--- ==============================================================================
--- MODULE: A Locked Screen Is Nobody's Application Time
--- DESCRIPTION:
--- The collector credited the focused application through a screen lock while the
--- sampler credited the same span to locked_ms, so the dashboards counted it
--- twice and subtracted it from the time macOS never held. A lock now closes the
--- open interval and the unlock resumes the same application and title
--- (metrics-passive-partition).
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.metrics.keystats_recorder")

--- Runs the real recorder and returns the rows its flush wrote.
--- @param script function Receives the keystats module.
--- @return table switches, table titles Application and window switch rows.
local function recorded(script)
	local rows = Recorder.record(script)
	return rows.app_switches, rows.window_switches
end

helpers.describe("keystats screen lock (metrics-passive-partition)", function()
	helpers.it("credits the application up to the lock and from the unlock only", function()
		local switches = recorded(function(keystats)
			keystats.on_app_focus("org.mozilla.firefox", 1000)
			keystats.on_screen_lock(true, 4000)
			keystats.on_screen_lock(true, 34000)
			keystats.on_screen_lock(false, 3604000)
			keystats.on_app_focus("org.gnome.TextEditor", 3606000)
		end)
		helpers.assert_eq(#switches, 2)
		helpers.assert_eq(switches[1].duration_ms, 3000, "the lock closes the open interval")
		helpers.assert_eq(switches[1].next_app, nil, "a lock is no switch to another application")
		helpers.assert_eq(switches[2].duration_ms, 2000, "the locked hour is locked_ms alone")
		helpers.assert_eq(switches[2].prev_app, switches[1].prev_app, "the unlock resumes the same application")
	end)

	helpers.it("resumes the application that took the focus behind the lock", function()
		local switches = recorded(function(keystats)
			keystats.on_app_focus("org.mozilla.firefox", 1000)
			keystats.on_screen_lock(true, 4000)
			keystats.on_app_focus("org.gnome.TextEditor", 9000)
			keystats.on_screen_lock(false, 60000)
			keystats.on_app_focus("org.mozilla.firefox", 65000)
		end)
		helpers.assert_eq(#switches, 2, "a focus change nobody saw is no switch")
		helpers.assert_eq(switches[2].next_app, switches[1].prev_app)
		helpers.assert_eq(switches[2].duration_ms, 5000)
	end)

	helpers.it("resumes the title, whose next change lasts from the unlock", function()
		local _, titles = recorded(function(keystats)
			keystats.set_window_title("org.mozilla.firefox", "Inbox", 1000)
			keystats.on_app_focus("org.mozilla.firefox", 1000)
			keystats.on_screen_lock(true, 4000)
			keystats.on_screen_lock(false, 3604000)
			keystats.set_window_title("org.mozilla.firefox", "Docs", 3605000)
		end)
		helpers.assert_eq(#titles, 1)
		helpers.assert_eq(titles[1].prev_title, "Inbox")
		helpers.assert_eq(titles[1].duration_ms, 1000)
	end)
end)
