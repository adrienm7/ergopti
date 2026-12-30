--- tests/unit/metrics/engine/context_tracker/test_window_and_day_edges.lua

--- ==============================================================================
--- MODULE: Window, Day and Early Call Edges (macOS)
--- DESCRIPTION:
--- Without these, a day of application time lands on the wrong date, an error
--- text becomes the name of the application in front, or the log cannot say why
--- the context was not read.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.context_tracker_fixture")
local Log = require("tests.support.metrics.engine.captured_log")
local text_field, with_tracker = fixture.text_field, fixture.with_tracker

--- Splits the open interval on a day that began this long ago.
local function split(tracker, seconds_today, date)
	local real = os.difftime
	os.difftime = function() return seconds_today end
	local ok, answer = pcall(tracker.split_active_app_at_midnight, date)
	os.difftime = real
	assert(ok, answer)
	return answer
end

--- A focused window with a title and an identity.
local function window(title, id)
	return { title = function() return title end, id = function() return id end,
		isFullScreen = function() return false end, application = function() end }
end

helpers.describe("tracker: before it is initialized", function()
	helpers.it("answers no and names the call that came too early", function()
		with_tracker(function()
			package.loaded["metrics.engine.context_tracker"] = nil
			local fresh = require("metrics.engine.context_tracker")
			local lines = Log.record("error")
			local calls = { "update_ax_observer", "get_active_app_snapshot", "close_active_app",
				"split_active_app_at_midnight", "capture_frontmost_app", "update_private_status", "resync_context" }
			for index, name in ipairs(calls) do
				local answer = fresh[name]("2026-10-19")
				helpers.assert_true(not answer, name)
				helpers.assert_eq(lines[index],
					"'" .. name .. "' called before M.init() — dependencies not initialized.")
			end
			local function noop() end
			helpers.assert_eq({ fresh.bind_physical_context_observer({}, 8, noop, noop, noop) },
				{ false, "Context tracker is not initialized" })
			helpers.assert_true(lines[#calls + 1]:find("'bind_physical_context_observer'", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("tracker: midnight", function()
	helpers.it("credits a single millisecond of yesterday, and none for a day that just began", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name = "Notes"
			world.state.active_app_start = world.now_ms
			helpers.assert_eq(split(tracker, 0, "2026-10-19"), false)
			helpers.assert_eq(#world.switches, 0)
			world.state.active_app_start = world.now_ms - 5001
			helpers.assert_eq(split(tracker, 5, "2026-10-19"), true)
			helpers.assert_eq(world.switches[1][3], 1)
		end)
	end)

	helpers.it("credits nothing to a date that is none, nor without an application", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name, world.state.active_app_start = "Notes", 1
			for _, date in ipairs({ false, 20261019, "2026-1-19", "x2026-10-19", "2026-10-19x", "" }) do
				helpers.assert_eq(split(tracker, 5, date), false, tostring(date))
			end
			for _, open in ipairs({ { "", 1 }, { nil, 1 }, { 7, 1 }, { "Notes", nil }, { "Notes", "1" } }) do
				world.state.active_app_name, world.state.active_app_start = open[1], open[2]
				helpers.assert_eq(split(tracker, 5, "2026-10-19"), false)
				helpers.assert_eq({ world.state.active_app_name, world.state.active_app_start }, { open[1], open[2] })
			end
			helpers.assert_eq(#world.switches, 0)
		end)
	end)
end)

helpers.describe("tracker: application in front", function()
	helpers.it("says whether there was none or one without a name", function()
		with_tracker(function(world, tracker)
			local lines = Log.record("debug")
			local none = "capture_frontmost_app(): no foreground application available."
			local nameless = "capture_frontmost_app(): foreground application has no usable name."
			local front = hs.application.frontmostApplication
			helpers.assert_eq(tracker.capture_frontmost_app(), false)
			hs.application.frontmostApplication = function() error("server gone", 0) end
			helpers.assert_eq(tracker.capture_frontmost_app(), false)
			hs.application.frontmostApplication = front
			for _, name in ipairs({ function() error("application gone", 0) end, function() return "" end,
				function() return nil end, function() return 7 end }) do
				world.front = world.app("Notes")
				world.front.name = name
				helpers.assert_eq(tracker.capture_frontmost_app(), false)
			end
			helpers.assert_eq(lines, { none, none, nameless, nameless, nameless, nameless })
			helpers.assert_nil(world.state.active_app_name)
		end)
	end)

	helpers.it("says that its focus is observed", function()
		with_tracker(function(world)
			local lines = Log.record("trace", "done")
			world.attach(text_field(""))
			world.attach(text_field(""))
			local attached = "Accessibility observer attached to PID 42."
			local attaching = "Attaching accessibility observer to PID 42…"
			helpers.assert_eq(lines, { attaching, attached, "Stopping previous accessibility observer…",
				"Previous accessibility observer stopped.", attaching, attached })
		end)
	end)

	helpers.it("takes only a value change for one", function()
		with_tracker(function(world)
			local field = text_field("abc")
			world.attach(field)
			field.attributes.AXValue = "abcdefgh"
			world.notify(field, "AXWindowMoved")
			helpers.assert_eq(#world.rows, 0)
			world.notify(field, "AXValueChanged")
			helpers.assert_eq(#world.rows, 1)
		end)
	end)
end)

helpers.describe("tracker: focused window", function()
	helpers.it("keeps the first window of the Mac and a window without a title", function()
		with_tracker(function(world, tracker)
			world.window = window(nil, 1)
			tracker.update_private_status()
			helpers.assert_eq({ world.state.roi_window_id, world.state.active_win_title }, { 1, "" })
		end)
	end)

	helpers.it("says which switch it stored and which window is private", function()
		with_tracker(function(world, tracker)
			world.state.active_app_name = "Safari"
			world.window = window("One", 7)
			tracker.update_private_status()
			local lines = Log.record("debug")
			world.now_ms = world.now_ms + 1500
			world.window = window("Two — Incognito", 7)
			tracker.update_private_status()
			world.state.active_app_name = nil
			tracker.update_private_status()
			world.window = window("Three", 7)
			tracker.update_private_status()
			helpers.assert_eq(lines, { "Window switch logged in 'Safari' (1500 ms).",
				"Private browsing window detected in 'Safari'.", "Private browsing window detected in '?'." })
		end)
	end)
end)
