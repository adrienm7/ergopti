--- tests/unit/shortcuts/engine/apps_actions/test_apps_timer_settlement.lua

--- ==============================================================================
--- MODULE: Owned Timers of the App Actions
--- DESCRIPTION:
--- Refuses every part of a native timer's life: its creation, its start, its
--- stop and its settlement observer. A timer not proven stopped keeps its
--- parent busy, and a canceled one never opens anything.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local FOLDER = "deferred home folder open"

--- Opens the home folder behind a launched manager, so that a timer is owned.
local function deferred(body, modes)
	World.run(function(w)
		w.launchable["qspace"] = true
		if modes then w.queue_timer(modes) end
		w.apps.open_finder()
		body(w)
	end)
end

local function assert_idle(w)
	helpers.assert_eq(w.apps.has_pending_apps_action(), false)
	helpers.assert_eq(w.running_timers(), 0)
end

helpers.describe("timer creation refusals", function()
	for _, case in ipairs({
		{ name = "raises", after = function() error("after exploded") end },
		{ name = "returns nothing", after = function() return nil, false end },
		{ name = "returns no native timer", after = function() return { timer = nil }, true end },
	}) do
		helpers.it("owns nothing when the scheduler " .. case.name, function()
			World.run(function(w)
				w.launchable["qspace"] = true
				w.scheduler.after = case.after
				helpers.assert_true(w.apps.open_finder())
				assert_idle(w)
				helpers.assert_true(w.apps.open_settings())
			end)
		end)
	end

	helpers.it("owns a timer that started while refusing and will not stop", function()
		deferred(function(w)
			helpers.assert_true(w.apps.has_pending_apps_action())
			helpers.assert_eq(w.apps.open_settings(), false)
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			w.timers[1].stop_mode = "success"
			w.timers[1]:deliver()
			assert_idle(w)
			helpers.assert_eq(#w.shells, 0)
		end, { start = "false", stop = "false" })
	end)

	helpers.it("stops at once a timer a pause overtook while it was created", function()
		World.run(function(w)
			w.launchable["qspace"] = true
			w.scheduler.after = function(after, delay, callback)
				local handle, committed = after(delay, callback)
				w.apps.pause_apps_actions()
				return handle, committed
			end
			w.apps.open_finder()
			assert_idle(w)
		end)
	end)

	helpers.it("defers nothing while another capture owes the clipboard", function()
		World.run(function(w)
			w.apps.open_downloads()
			w.write_modes = { "false", "false" }
			w.queue_timer()
			w.queue_timer({ start = "false" })
			w.apps.copy_or_open_path()
			w.timers[1]:fire()
			w.launchable["qspace"] = true
			local before = #w.timers
			w.shells[1].deliver(true, "none")
			helpers.assert_eq(#w.timers, before, "a parent with cleanup debt schedules no folder")
		end)
	end)
end)

helpers.describe("timer cancellation", function()
	for _, case in ipairs({
		{ name = "a refused stop", after_start = function(w) w.timers[1].stop_mode = "false" end, detail = ": false." },
		{ name = "a raising cancel", after_start = function(w)
			w.scheduler.cancel = function() error("cancel exploded") end
		end, detail = "cancel exploded" },
	}) do
		helpers.it("keeps and logs the timer after " .. case.name, function()
			deferred(function(w)
				case.after_start(w)
				helpers.assert_eq(w.apps.pause_apps_actions(), false)
				helpers.assert_true(w.apps.has_pending_apps_action())
				helpers.assert_eq(w.logged("error", FOLDER .. " timer cleanup remains pending" ), 1)
				helpers.assert_eq(w.logged("error", case.detail), 1)
			end)
		end)
	end

	helpers.it("drops a timer as soon as it stops on its own", function()
		deferred(function(w)
			w.timers[1].stop_mode = "false"
			w.apps.pause_apps_actions()
			w.timers[1].stop_mode = "success"
			w.timers[1]:deliver()
			assert_idle(w)
			helpers.assert_eq(#w.shells, 0)
		end)
	end)

	helpers.it("settles at once without any settlement observer", function()
		World.run(function(w)
			w.launchable["qspace"] = true
			w.scheduler.onSettled = function() return false end
			w.apps.open_finder()
			helpers.assert_true(w.apps.pause_apps_actions())
			assert_idle(w)
		end)
	end)

	for _, case in ipairs({
		{ name = "refuses", observe = function() return false end },
		{ name = "raises", observe = function() error("observer exploded") end },
	}) do
		helpers.it("logs a settlement observer that " .. case.name .. " and registers again", function()
			World.run(function(w)
				w.launchable["qspace"] = true
				w.scheduler.onSettled = case.observe
				w.apps.open_finder()
				helpers.assert_eq(w.logged("error", FOLDER .. " timer settlement observer was refused: "), 1)
				w.scheduler.onSettled = nil
				w.timers[1].stop_mode = "false"
				w.apps.pause_apps_actions()
				w.timers[1].stop_mode = "success"
				w.timers[1]:deliver()
				assert_idle(w)
			end)
		end)
	end

	helpers.it("logs no refusal for an observer that registers", function()
		deferred(function(w)
			helpers.assert_eq(w.logged("error", "observer was refused"), 0)
		end)
	end)
end)

helpers.describe("timer cancellation, part 2", function()
	helpers.it("names the deferred Downloads timer it could not stop", function()
		World.run(function(w)
			w.apps.open_downloads()
			w.launchable["qspace"] = true
			w.queue_timer({ stop = "false" })
			w.shells[1].deliver(true, "none")
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.logged("error", "deferred Downloads open timer cleanup remains pending"), 1)
		end)
	end)
end)

helpers.describe("timer delivery", function()
	helpers.it("runs no retry restore that was due when a pause closed the parent", function()
		World.run(function(w)
			w.write_modes = { "false", "false" }
			w.queue_timer()
			w.queue_timer({ stop = "false" })
			w.apps.copy_or_open_path()
			w.timers[1]:fire()
			w.timers[2]:deliver()
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			local writes = w.writes
			w.timers[2].stop_mode = "success"
			w.timers[2]:deliver()
			helpers.assert_eq(w.writes, writes, "a paused parent writes nothing on its own")
			helpers.assert_true(w.apps.pause_apps_actions())
			helpers.assert_eq(w.board, w.original)
		end)
	end)

	helpers.it("leaves the folder alone when the launch timer outlives a pause and resume", function()
		deferred(function(w)
			helpers.assert_true(w.apps.pause_apps_actions())
			helpers.assert_true(w.apps.resume_apps_actions())
			w.timers[1]:deliver()
			helpers.assert_eq(#w.shells, 0)
			assert_idle(w)
		end)
	end)
end)
