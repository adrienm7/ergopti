--- tests/unit/onboarding/test_privacy_settings_drag_panel_exit_loop.lua

--- ==============================================================================
--- MODULE: Drag icon exit loop (dock-flicker-2026-12-20)
--- DESCRIPTION:
--- Field report 2026-12-20 (v1.2.1-dev.7, managed Mac): while the permissions
--- assistant showed « Surveillance de l'entrée pour les tap-holds », a blank
--- Dock tile appeared and vanished about twice a second, endlessly. The
--- assistant's 500 ms follow timer and every page redraw call the drag panel's
--- show(); the icon process exited by itself (code 0) right after each start,
--- show() found no running icon and spawned the launcher's role again, and
--- each start of that AppKit role flashed a Dock tile.
---
--- ROOT CAUSE ENCODED:
--- show() relaunched the icon on every call with no memory of how the last one
--- ended. These tests drive the real adapter with a child that always exits at
--- once and assert the launches stop after the configured bound, with one
--- logged error and a state the assistant reads to fall back to the + path.
---
--- Why it exited (drag-icon-stdin-open, launch gate of 2026-12-21): « the
--- standard input closed », 0.1 s after each start, while the driver ran on for
--- 17 s. The adapter spawned the role without a streaming callback, and
--- libtask.m (Hammerspoon 1.1.1, task_launch) closes the standard input of such
--- a task before it launches it: the role read the end of its input and left.
--- The fake child below follows that rule.
--- ==============================================================================

local helpers = require("tests.helpers")

-- Any absolute bundle path: the field report named the remap core's, which the adapter never opens.
local APP = "/Library/Application Support/Example/Runtime/Helper.app"
local MODULES = {
	"onboarding.adapters.privacy_settings_drag_panel", "core.process.adapters.shell_runner",
	"keyboard.adapters.karabiner.lease_helper", "core.logger.engine.logger", "core.events.timer_scheduler",
	"core.process.engine.relaunch_breaker", "updater.engine.release_installer",
}

--- Loads the real adapter over a fake clock, logger and process runner.
--- @param fn function Receives the world record.
local function with_world(fn)
	helpers.with_stub_scope(MODULES, function()
		local w = { now_ms = 0, spawns = 0, errors = {}, pending = {}, inputs = {}, live = nil }
		local logger = helpers.make_logger_stub()
		logger.error = function(_, fmt, ...) w.errors[#w.errors + 1] = string.format(fmt, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.events.timer_scheduler"] = { now_ns = function() return w.now_ms * 1e6 end }
		package.loaded["keyboard.adapters.karabiner.lease_helper"] = {
			resolve = function() return "/Applications/Example.app/Contents/MacOS/Example", nil, {} end,
		}
		package.loaded["updater.engine.release_installer"] = { launcher_pid = function() return "4242" end }
		package.loaded["core.process.adapters.shell_runner"] = {
			spawn = function(_, argv, on_done, on_chunk)
				w.argv = argv
				local child = { on_done = on_done, on_chunk = on_chunk }
				local handle = {}
				function handle.start()
					w.spawns = w.spawns + 1
					w.live = child
					-- An hs.task reports its exit on a later run-loop turn, never inside start().
					if w.always_exit or on_chunk == nil then w.pending[#w.pending + 1] = child end
					return true
				end
				function handle.terminate()
					w.pending[#w.pending + 1] = child
					return true
				end
				function handle.set_input(text)
					w.inputs[#w.inputs + 1] = text
					return on_chunk ~= nil
				end
				return handle
			end,
		}
		--- Delivers every queued exit, as the run loop would between two timer ticks.
		function w.flush()
			local pending = w.pending
			w.pending = {}
			for _, child in ipairs(pending) do child.on_done(0, "", "") end
		end
		w.Panel = require("onboarding.adapters.privacy_settings_drag_panel")
		fn(w)
	end)
end

--- The bound from the timings registry, the single source of the limit.
local function max_attempts()
	return require("core.timing.engine.timings").count("ui", "permissions_assistant_drag_relaunch_attempts")
end

helpers.describe("drag icon exit loop (dock-flicker-2026-12-20)", function()
	helpers.it("an icon left alone keeps its standard input and stays up (drag-icon-stdin-open)", function()
		with_world(function(w)
			for tick = 1, 20 do
				helpers.assert_true(w.Panel.show(APP, 10, 20 + tick), "the icon runs at tick " .. tick)
				w.flush()
				w.now_ms = w.now_ms + 500
			end
			helpers.assert_eq(w.spawns, 1, "one launch: the icon never read the end of its input")
			helpers.assert_eq(table.concat(w.argv, "|", #w.argv - 1), "--launcher|4242",
				"the icon knows the launcher a quit is passed on to (drag-icon-passes-quit-on)")
			helpers.assert_eq(#w.inputs, 19, "each move reaches the running icon")
			helpers.assert_eq(w.errors, {})
		end)
	end)

	helpers.it("an exit names what the role last said on its streamed standard error", function()
		with_world(function(w)
			helpers.assert_true(w.Panel.show(APP, 10, 20))
			helpers.assert_eq(w.live.on_chunk(nil, "", "macOS asked the application to terminate\n"), true,
				"the stream, and with it the input, stays open")
			w.live.on_chunk(nil, "", "")
			w.live.on_done(0, "", "")
			helpers.assert_eq(#w.errors, 1)
			helpers.assert_contains(w.errors[1], "exited by itself with 0: macOS asked the application to terminate.")
		end)
	end)

	helpers.it("an icon that always exits at once is launched a bounded number of times, then never again", function()
		with_world(function(w)
			w.always_exit = true
			-- Two minutes of the assistant's 500 ms follow ticks: 240 calls before the fix were 240 Dock flashes.
			for _ = 1, 240 do
				w.Panel.show(APP, 10, 20)
				w.flush()
				w.now_ms = w.now_ms + 500
			end
			helpers.assert_eq(w.spawns, max_attempts(), "the launches stop at the bound")
			helpers.assert_true(w.Panel.gave_up(), "the adapter reports the state the assistant shows")
			local trips = 0
			for _, line in ipairs(w.errors) do
				if line:find("not relaunched again", 1, true) then trips = trips + 1 end
			end
			helpers.assert_eq(trips, 1, "one error names the trip: " .. table.concat(w.errors, " | "))
			local shown, detail = w.Panel.show(APP, 10, 20)
			helpers.assert_true(shown == false, "a refused launch is not reported as shown")
			helpers.assert_eq(detail, w.Panel.GAVE_UP)
			helpers.assert_eq(w.spawns, max_attempts(), "a call after the trip spawns nothing")
		end)
	end)

	helpers.it("calls during the backoff spawn nothing and log nothing", function()
		with_world(function(w)
			w.always_exit = true
			w.Panel.show(APP, 10, 20)
			w.flush()
			local errors = #w.errors
			local shown, detail = w.Panel.show(APP, 10, 20)
			helpers.assert_true(shown == false)
			helpers.assert_eq(detail, w.Panel.WAITING, "the next launch waits for its backoff")
			helpers.assert_eq(w.spawns, 1)
			helpers.assert_eq(#w.errors, errors, "a timer tick during the backoff adds no log line")
		end)
	end)

	helpers.it("hiding the icon is not a failure, and a reset after the trip allows a fresh try", function()
		with_world(function(w)
			for _ = 1, max_attempts() + 2 do
				helpers.assert_true(w.Panel.show(APP, 10, 20))
				w.Panel.hide()
				w.flush()
			end
			helpers.assert_true(not w.Panel.gave_up(), "requested exits never trip the breaker")
			w.always_exit = true
			for _ = 1, 40 do
				w.Panel.show(APP, 10, 20)
				w.flush()
				w.now_ms = w.now_ms + 500
			end
			helpers.assert_true(w.Panel.gave_up())
			w.Panel.reset()
			w.always_exit = false
			helpers.assert_true(w.Panel.show(APP, 10, 20), "a new window starts afresh")
		end)
	end)

	helpers.it("an icon that ran for a while before exiting does not count toward the bound", function()
		with_world(function(w)
			for _ = 1, max_attempts() * 3 do
				helpers.assert_true(w.Panel.show(APP, 10, 20))
				w.now_ms = w.now_ms + 60000
				w.pending[#w.pending + 1] = w.live
				w.flush()
			end
			helpers.assert_true(not w.Panel.gave_up(), "long runs keep the icon available")
		end)
	end)
end)
