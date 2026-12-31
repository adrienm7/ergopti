--- tests/unit/metrics/engine/context_tracker/test_activation_edges.lua

--- ==============================================================================
--- MODULE: Application Activation Edges (macOS)
--- DESCRIPTION:
--- Without these, half a word typed before a pause joins the next application's
--- text, the speed widget hides while the user stays in the same application, or
--- the log cannot say which detail of an application could not be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.metrics.context_tracker_fixture")
local Log = require("tests.support.metrics.engine.captured_log")
local TriggerRoi = require("metrics.engine.privacy.trigger_roi")
local WPMActivity = require("metrics.engine.wpm.activity")
local with_tracker = fixture.with_tracker

--- Puts one half-typed word and one live typing burst in the state.
local function type_half_a_word(world)
	world.state.trigger_roi = TriggerRoi.new(0, true)
	world.state.trigger_roi.word = { "s", "e" }
	world.state.roi_window_id = 7
	world.state.wpm_activity = WPMActivity.new(1000)
end

helpers.describe("activation: the word and the burst in progress", function()
	helpers.it("end with another application, even during a pause", function()
		with_tracker(function(world)
			world.activate("Notes")
			type_half_a_word(world)
			world.paused = true
			world.activate("Mail")
			helpers.assert_eq({ world.state.trigger_roi.word, world.state.roi_window_id }, { {} })
			helpers.assert_eq(world.state.wpm_activity.last_break_ms, world.now_ms)
			helpers.assert_eq(world.state.active_app_name, "Notes", "a pause records no switch")
		end)
	end)

	helpers.it("go on when the same application comes to the front again", function()
		with_tracker(function(world)
			world.activate("Notes")
			type_half_a_word(world)
			world.paused = true
			world.activate("Notes")
			helpers.assert_eq({ #world.state.trigger_roi.word, world.state.roi_window_id }, { 2, 7 })
			helpers.assert_nil(world.state.wpm_activity.last_break_ms)
		end)
	end)

	helpers.it("end when the application cannot be asked", function()
		with_tracker(function(world, tracker)
			world.activate("Notes")
			type_half_a_word(world)
			local lines = Log.record("warn")
			tracker.app_watcher_cb("Notes", 1, nil)
			helpers.assert_eq(lines, { "app_watcher_cb() received nil app_object for 'Notes'." })
			helpers.assert_eq({ world.state.trigger_roi.word, world.state.roi_window_id }, { {} })
			helpers.assert_eq(world.state.foreground_refresh_pending, true)
		end)
	end)
end)

helpers.describe("activation: the switch it stores", function()
	helpers.it("is told in the log, and is no condition to follow the new application", function()
		with_tracker(function(world)
			world.activate("Notes")
			world.now_ms = world.now_ms + 1500
			local lines = Log.record("debug")
			world.activate("Mail")
			helpers.assert_eq(lines[1], "App switch: 'Notes' → 'Mail' (1500 ms).")
			helpers.assert_eq(#world.switches, 1)
			world.manager.log_app_switch = nil
			world.activate("Notes")
			helpers.assert_eq(world.state.active_app_name, "Notes")
		end)
	end)
end)

helpers.describe("activation: what cannot be read", function()
	helpers.it("names each detail and why, and records nothing until all are read", function()
		for _, detail in ipairs({ "bundleID", "path", "pid" }) do
			for _, case in ipairs({ { nil, detail .. "() is unavailable" },
				{ function() error("application gone", 0) end, "application gone" } }) do
				with_tracker(function(world, tracker)
					local lines = Log.record("warn")
					local app = world.app("Notes")
					app[detail] = case[1]
					tracker.app_watcher_cb("Notes", 1, app)
					helpers.assert_eq(lines[1],
						"Failed to read " .. detail .. "() for active app 'Notes': " .. case[2] .. ".")
					helpers.assert_eq(world.state.foreground_refresh_pending, true)
					world.activate("Notes")
					helpers.assert_eq(world.state.foreground_refresh_pending, false)
				end)
			end
		end
	end)

	helpers.it("trusts an application without a bundle or a path, not one that answers nonsense", function()
		local function answer(value) return function() return value end end
		for _, case in ipairs({ { "bundleID", nil, true }, { "path", nil, true }, { "pid", 1, true },
			{ "bundleID", 5, false }, { "path", 5, false }, { "pid", 0, false }, { "pid", 1.0, false } }) do
			with_tracker(function(world, tracker)
				local app = world.app("Notes")
				app[case[1]] = answer(case[2])
				tracker.app_watcher_cb("Notes", 1, app)
				helpers.assert_eq(world.state.foreground_refresh_pending == true, not case[3],
					case[1] .. " " .. tostring(case[2]))
			end)
		end
	end)

	helpers.it("settles the held keys on the private window found at a resume", function()
		with_tracker(function(world)
			package.loaded["metrics.engine.context_tracker"] = nil
			local fresh = require("metrics.engine.context_tracker")
			local private = {}
			fresh.init(world.state, world.manager, function() return true end, function()
				private[#private + 1] = world.state.is_private_window == true
				return true
			end)
			world.front = world.app("Safari")
			world.window = { title = function() return "Trip — Incognito" end }
			helpers.assert_eq(fresh.resync_context(), true)
			helpers.assert_eq(private, { false, true })
		end)
	end)
end)
