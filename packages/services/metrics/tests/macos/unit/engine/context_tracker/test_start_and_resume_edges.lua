--- tests/unit/metrics/engine/context_tracker/test_start_and_resume_edges.lua

--- ==============================================================================
--- MODULE: Tracker Start, Resume and Receipts (macOS)
--- DESCRIPTION:
--- Without these, a resume over an application that cannot be read records under
--- the former one, a slow window title is stored as a window switch nobody made,
--- or a tracker that refused to start leaves no reason in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.context_tracker_fixture")
local Log = require("tests.support.metrics.engine.captured_log")
local with_tracker = fixture.with_tracker

local CLOCK = "shortcuts.adapters.physical_observation_clock"

--- A tracker that nobody initialized yet.
local function fresh_tracker()
	package.loaded["metrics.engine.context_tracker"] = nil
	return require("metrics.engine.context_tracker")
end

--- A window whose title takes this long to read.
local function slow_window(world, title, ms)
	return { id = function() return 7 end, isFullScreen = function() return false end,
		application = function() end,
		title = function() world.now_ms = world.now_ms + ms; return title end }
end

helpers.describe("tracker start", function()
	helpers.it("says what it was given wrong, and what it took", function()
		with_tracker(function(world)
			local fresh, lines = fresh_tracker(), Log.record_levels("start", "success", "error")
			local function paused() return false end
			local start = "start: Initializing context tracker…"
			for _, case in ipairs({
				{ { nil, world.manager, paused }, "M.init(): core_state must be a table — context tracker non-functional." },
				{ { world.state, nil, paused }, "M.init(): log_manager_mod must be a table — context tracker non-functional." },
				{ { world.state, world.manager }, "M.init(): is_paused_fn must be a function — context tracker non-functional." },
				{ { world.state, world.manager, paused, 5 }, "M.init(): modifier settlement must be a function when supplied." },
			}) do
				helpers.assert_eq(fresh.init(case[1][1], case[1][2], case[1][3], case[1][4]), false)
				helpers.assert_eq({ lines[#lines - 1], lines[#lines] }, { start, "error: " .. case[2] })
			end
			helpers.assert_eq(fresh.init(world.state, world.manager, paused), true)
			helpers.assert_eq({ lines[#lines - 1], lines[#lines] }, { start, "success: Context tracker initialized." })
			helpers.assert_eq(fresh.init({}, world.manager, paused), false)
			helpers.assert_eq(lines[#lines], "error: M.init() dependency mismatch — refusing split context state.")
		end)
	end)

	helpers.it("settles the held keys of an application it knows as those of a trusted one", function()
		with_tracker(function(world)
			local fresh, trusted = fresh_tracker(), {}
			fresh.init(world.state, world.manager, function() return false end, function()
				trusted[#trusted + 1] = not world.state.foreground_refresh_pending
				return true
			end)
			fresh.app_watcher_cb("Notes", 1, world.app("Notes"))
			helpers.assert_true(#trusted >= 2)
			for index, value in ipairs(trusted) do helpers.assert_eq(value, true, tostring(index)) end
		end)
	end)
end)

helpers.describe("tracker resume", function()
	helpers.it("refuses an application it cannot name and says so", function()
		with_tracker(function(world, tracker)
			local lines = Log.record("debug")
			helpers.assert_eq(tracker.resync_context(), false)
			helpers.assert_eq(lines, {}, "no application is no failure")
			for _, name in ipairs({ function() error("application gone", 0) end, function() return "" end,
				function() return 7 end }) do
				world.state.foreground_refresh_pending, world.state.roi_window_id = false, 7
				world.front = world.app("Notes")
				world.front.name = name
				helpers.assert_eq(tracker.resync_context(), false)
				helpers.assert_eq(lines[#lines], "resync_context(): foreground application has no usable name.")
				helpers.assert_nil(world.state.active_app_name)
				helpers.assert_eq({ world.state.foreground_refresh_pending, world.state.roi_window_id }, { true })
			end
		end)
	end)

	helpers.it("observes nothing and trusts nothing when the process cannot be read", function()
		with_tracker(function(world, tracker)
			world.state.active_app_pid = 5
			world.front = world.app("Notes")
			world.front.pid = function() error("application gone", 0) end
			tracker.resync_context()
			helpers.assert_eq({ world.state.active_app_pid, world.state.foreground_refresh_pending }, { 5, true })
			helpers.assert_nil(world.built)
		end)
	end)

	helpers.it("records nothing after a wake that finds no application", function()
		with_tracker(function(world, tracker)
			world.state.foreground_refresh_pending = false
			world.state.trigger_roi = require("metrics.engine.privacy.trigger_roi").new(0, true)
			world.state.trigger_roi.word = { "s", "e" }
			helpers.assert_eq(tracker.capture_frontmost_app(), false)
			helpers.assert_eq(world.state.foreground_refresh_pending, true)
			helpers.assert_eq(world.state.trigger_roi.word, {}, "half a word joins nothing typed later")
		end)
	end)

	helpers.it("takes a slow title for no window switch, on an activation or a resume", function()
		with_tracker(function(world, tracker)
			world.window = slow_window(world, "Draft", 0)
			world.activate("Mail")
			world.window = slow_window(world, "Channel", 1500)
			world.activate("Chat")
			world.front = world.app("Notes")
			world.window = slow_window(world, "Plan", 1500)
			helpers.assert_eq(tracker.resync_context(), true)
			helpers.assert_eq(world.rows, {})
		end)
	end)
end)

helpers.describe("tracker receipts", function()
	helpers.it("name the writer behind each one, and no writer for any other event", function()
		helpers.with_stub_scope({ CLOCK }, function()
			local at = 0
			package.loaded[CLOCK] = { now = function() at = at + 1; return at end }
			with_tracker(function(world, tracker)
				local sources = {}
				local bound = tracker.bind_physical_context_observer({}, 64, function(record)
					if sources[#sources] ~= record.source then sources[#sources + 1] = record.source end
					return true
				end, function() end, function() return true end)
				helpers.assert_eq(bound, true)
				sources = {}
				tracker.app_watcher_cb("Notes", 2, world.app("Notes"))
				helpers.assert_eq(sources, {})
				world.front = world.app("Notes")
				world.activate("Notes")
				tracker.update_ax_observer(42)
				tracker.update_private_status()
				tracker.capture_frontmost_app()
				tracker.close_active_app()
				tracker.resync_context()
				helpers.assert_eq(sources, { "activation", "secure_setup", "private", "capture", "closure", "resync" })
			end)
		end)
	end)
end)
