--- tests/unit/metrics/engine/context_tracker/test_window_context.lua

--- ==============================================================================
--- MODULE: What The Focused Window Contributes (macOS)
--- DESCRIPTION:
--- Pins the context read from the focused window and published for the next
--- keys: the private-window verdict, the title, the document path, the
--- fullscreen flag and the window switches recorded, and what a resume revokes.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.context_tracker_fixture")
local element = fixture.element
local text_field = fixture.text_field
local with_tracker = fixture.with_tracker

--- A focused window with a title.
local function window(title, id, fullscreen)
	return {
		title = function() return title end, id = function() return id or 7 end,
		isFullScreen = function() return fullscreen end,
		application = function() return { pid = function() return 42 end } end,
	}
end

helpers.describe("the focused window", function()
	helpers.it("is private when its title says so, in any language", function()
		with_tracker(function(world, tracker)
			world.window = window("Bank — Private Browsing")
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_private_window, true)
			helpers.assert_eq(world.settled, 1)
			world.window = window("Bank")
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_private_window, false)
			world.private_label = "Fenêtre secrète"
			world.window = window("Bank — fenêtre secrète")
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_private_window, true, "the menu's own wording counts")
		end)
	end)

	helpers.it("publishes title, fullscreen flag and document path", function()
		with_tracker(function(world, tracker)
			world.window = window("Report", 7, true)
			world.ax_window = element({ AXDocument = "file:///Users/a/My%20Notes+1.txt" })
			tracker.update_private_status()
			helpers.assert_eq(world.state.active_win_title, "Report")
			helpers.assert_eq(world.state.is_fullscreen, true)
			helpers.assert_eq(world.state.session_document_path, "/Users/a/My Notes+1.txt")
			helpers.assert_eq(world.state.roi_window_id, 7)
			world.window = window("Page", 0, nil)
			world.ax_window = element({ AXDocument = "https://example.org/a" })
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_fullscreen, false)
			helpers.assert_nil(world.state.session_document_path)
			helpers.assert_nil(world.state.roi_window_id, "zero is no window identity")
		end)
	end)

	helpers.it("forgets the former window's details when there is none", function()
		with_tracker(function(world, tracker)
			world.window = window("Secret — Incognito", 7, true)
			world.ax_window = element({ AXDocument = "file:///a" })
			tracker.update_private_status()
			world.window = nil
			tracker.update_private_status()
			helpers.assert_eq(world.state.is_private_window, false)
			helpers.assert_eq(world.state.is_fullscreen, false)
			helpers.assert_nil(world.state.session_document_path)
			helpers.assert_eq(world.settled, 2)
		end)
	end)
end)

helpers.describe("a window that is not read", function()
	helpers.it("is not read from an application that does not answer", function()
		with_tracker(function(world, tracker)
			world.window = window("Report")
			world.askable = false
			tracker.update_private_status()
			helpers.assert_nil(world.window_reads)
			helpers.assert_nil(world.state.active_win_title)
			world.askable, world.slow = true, true
			tracker.update_private_status()
			helpers.assert_eq(world.window_reads, 1)
			helpers.assert_nil(world.state.active_win_title, "details of a slow read are skipped")
		end)
	end)

	helpers.it("measures the window read in seconds", function()
		with_tracker(function(world, tracker)
			local original = hs.window.focusedWindow
			hs.window.focusedWindow = function() world.now_ms = world.now_ms + 1500 return original() end
			tracker.update_private_status()
			helpers.assert_eq(world.read_seconds, 1.5)
		end)
	end)

	helpers.it("is not read while the script is paused", function()
		with_tracker(function(world, tracker)
			world.window = window("Secret — Incognito")
			world.state.roi_window_id, world.state.is_private_window = 3, false
			world.paused = true
			tracker.update_private_status()
			helpers.assert_nil(world.window_reads)
			helpers.assert_eq(world.state.is_private_window, false)
			helpers.assert_nil(world.state.roi_window_id)
		end)
	end)
end)

--- Puts a window in front some time after the former one.
local function show(world, tracker, title, after_ms)
	world.now_ms = world.now_ms + after_ms
	world.window = window(title)
	tracker.update_private_status()
end

helpers.describe("window switches inside one application", function()
	helpers.it("records how long the former window was in front", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name = "Safari"
			show(world, tracker, "One", 0)
			show(world, tracker, "Two", 1500.8)
			helpers.assert_eq(#world.rows, 1)
			local row = world.rows[1]
			helpers.assert_eq(row.type, "window_switch")
			helpers.assert_eq(row.app, "Safari")
			helpers.assert_eq(row.prev_title, "One")
			helpers.assert_eq(row.next_title, "Two")
			helpers.assert_eq(row.duration_ms, 1500)
			show(world, tracker, "Two", 5000)
			helpers.assert_eq(#world.rows, 1, "the same title is no switch")
			show(world, tracker, "Three", 1000)
			helpers.assert_eq(#world.rows, 1, "a one second glance is not recorded")
			show(world, tracker, "Four", 1001)
			helpers.assert_eq(world.rows[2].duration_ms, 1001)
			helpers.assert_eq(world.rows[2].prev_title, "Three")
		end)
	end)

	helpers.it("records none without a known application", function()
		with_tracker(function(world, tracker)
			show(world, tracker, "One", 0)
			show(world, tracker, "Two", 5000)
			helpers.assert_eq(#world.rows, 0)
		end)
	end)

	helpers.it("never carries a title across an application switch", function()
		with_tracker(function(world, tracker)
			world.window = window("Mail draft")
			world.activate("Mail")
			world.now_ms = world.now_ms + 5000
			world.window = window("Channel")
			world.activate("Chat")
			helpers.assert_eq(#world.rows, 0)
		end)
	end)
end)

helpers.describe("window titles nothing may be kept of", function()
	helpers.it("keeps no title of a private window, coming or going", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name, world.state.private_filter_enabled = "Safari", true
			show(world, tracker, "News", 0)
			show(world, tracker, "My bank — Private Browsing", 2000)
			show(world, tracker, "Weather", 3000)
			helpers.assert_eq(#world.rows, 1, "the private window's time is nobody's")
			helpers.assert_eq(world.rows[1].prev_title, "News")
			helpers.assert_nil(world.rows[1].next_title)
			show(world, tracker, "News", 2000)
			helpers.assert_eq(world.rows[2].prev_title, "Weather", "ordinary windows are recorded again")
			helpers.assert_eq(world.rows[2].next_title, "News")
		end)
	end)

	helpers.it("keeps the title of a private window once the user removes the filter", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name, world.state.private_filter_enabled = "Safari", false
			show(world, tracker, "My bank — Private Browsing", 0)
			show(world, tracker, "News", 2000)
			helpers.assert_eq(world.rows[1].prev_title, "My bank — Private Browsing")
		end)
	end)

	helpers.it("keeps no title of an excluded application nor of a password field", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name, world.state.active_app_bundle = "Diary", "id.Diary"
			world.state.disabled_apps = { { bundleID = "id.Diary" } }
			show(world, tracker, "Monday", 0)
			show(world, tracker, "Tuesday", 2000)
			world.state.disabled_apps = {}
			world.state.secure_field_filter_enabled, world.state.is_secure_field = true, true
			show(world, tracker, "Wednesday", 2000)
			helpers.assert_eq(#world.rows, 0)
		end)
	end)
end)

helpers.describe("an excluded application", function()
	local function spend(world, tracker, name, after_ms)
		world.now_ms = world.now_ms + after_ms
		world.window = window(name)
		tracker.app_watcher_cb(name, 1, world.app(name))
	end

	helpers.it("keeps neither its time nor its name", function()
		with_tracker(function(world, tracker)
			world.state.disabled_apps = { { bundleID = "id.Diary" }, { appPath = "/Applications/Vault.app" } }
			spend(world, tracker, "Mail", 0)
			spend(world, tracker, "Diary", 2000)
			spend(world, tracker, "Vault", 3000)
			spend(world, tracker, "Mail", 4000)
			spend(world, tracker, "Chat", 1000)
			helpers.assert_eq(#world.switches, 2)
			helpers.assert_eq(world.switches[1][1], "Mail")
			helpers.assert_nil(world.switches[1][2], "the application entered is not named")
			helpers.assert_eq(world.switches[1][3], 2000, "the time before it is kept")
			helpers.assert_eq(world.switches[2][2], "Chat")
			helpers.assert_eq(world.switches[2][3], 1000)
		end)
	end)

	helpers.it("is neither shown while open nor stored at midnight or at the stop", function()
		with_tracker(function(world, tracker)
			world.state.disabled_apps = { { bundleID = "id.Diary" } }
			spend(world, tracker, "Diary", 0)
			world.now_ms = world.now_ms + 48 * 3600 * 1000
			helpers.assert_nil(tracker.get_active_app_snapshot())
			helpers.assert_eq(tracker.split_active_app_at_midnight("2026-01-01"), false)
			helpers.assert_eq(tracker.close_active_app(), false)
			helpers.assert_eq(#world.switches, 0)
		end)
	end)

	helpers.it("counts the system's password dialogs among them", function()
		with_tracker(function(world, tracker)
			world.state.system_auth_filter_enabled = true
			world.window = window("Sign in")
			tracker.app_watcher_cb("SecurityAgent", 1, world.app("SecurityAgent", 42, "com.apple.SecurityAgent"))
			spend(world, tracker, "Mail", 2000)
			helpers.assert_eq(#world.switches, 0)
		end)
	end)
end)

helpers.describe("a resume", function()
	local function paused_context(world)
		world.paused = true
		world.state.active_win_title, world.state.session_document_path = "Old", "/old"
		world.state.is_fullscreen, world.state.is_secure_field = true, false
		world.state.foreground_refresh_pending = true
	end

	helpers.it("revokes the former labels and adopts the frontmost application", function()
		with_tracker(function(world, tracker)
			paused_context(world)
			world.front = world.app("Notes", 77)
			world.window = window("Trip — Incognito")
			world.app_element.attributes.AXFocusedUIElement = text_field("")
			helpers.assert_eq(tracker.resync_context(), true)
			helpers.assert_nil(world.state.active_win_title)
			helpers.assert_nil(world.state.session_document_path)
			helpers.assert_eq(world.state.is_fullscreen, false)
			helpers.assert_eq(world.state.is_private_window, true)
			helpers.assert_eq(world.state.active_app_name, "Notes")
			helpers.assert_eq(world.state.active_app_start, 100000)
			helpers.assert_eq(world.state.active_app_bundle, "id.Notes")
			helpers.assert_eq(world.state.active_app_pid, 77)
			helpers.assert_eq(world.state.foreground_refresh_pending, false)
			helpers.assert_eq(#world.order, 0, "nothing is stored by a resume")
		end)
	end)

	helpers.it("reads the whole window once the script runs again", function()
		with_tracker(function(world, tracker)
			world.front = world.app("Notes")
			world.window = window("Plan")
			helpers.assert_eq(tracker.resync_context(), true)
			helpers.assert_eq(world.state.active_win_title, "Plan")
		end)
	end)

	helpers.it("guards a vault it lands on", function()
		with_tracker(function(world, tracker)
			paused_context(world)
			world.front = world.app("1Password")
			tracker.resync_context()
			helpers.assert_eq(world.state.is_secure_field, true)
		end)
	end)

	helpers.it("keeps recording refused until the context can be read", function()
		with_tracker(function(world, tracker)
			paused_context(world)
			helpers.assert_eq(tracker.resync_context(), false)
			world.front = world.app("")
			helpers.assert_eq(tracker.resync_context(), false)
			world.front = world.app("Notes")
			world.window = window(nil)
			helpers.assert_eq(tracker.resync_context(), false, "an unreadable title is not public")
			helpers.assert_eq(world.state.foreground_refresh_pending, true)
			world.window = window("Plan")
			world.front = world.app("Notes", 0)
			tracker.resync_context()
			helpers.assert_eq(world.state.foreground_refresh_pending, true, "no process identity")
		end)
	end)
end)
