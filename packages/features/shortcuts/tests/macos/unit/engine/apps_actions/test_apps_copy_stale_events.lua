--- tests/unit/shortcuts/engine/apps_actions/test_apps_copy_stale_events.lua

--- ==============================================================================
--- MODULE: Late Events of a Copy
--- DESCRIPTION:
--- Completions, timers and continuations that arrive after their copy moved on
--- or while its cleanup is owed: the current copy and the clipboard stay.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local URL = "https://example.invalid"

--- Starts a second copy from inside the first one, pausing and resuming in between.
local function replace_copy(w)
	w.apps.pause_apps_actions()
	helpers.assert_true(w.apps.resume_apps_actions())
	helpers.assert_true(w.apps.copy_or_open_path())
end

helpers.describe("events of a copy that was replaced", function()
	helpers.it("keeps the new copy's timer when the old transaction reports again", function()
		World.run(function(w)
			w.manual, w.selection = true, URL
			w.apps.copy_or_open_path()
			w.txs[1].dispatch("dispatched")
			w.txs[1].complete("complete")
			w.run_timers()
			w.apps.copy_or_open_path()
			w.txs[1].completed[1](w.txs[1], "failed")
			helpers.assert_eq(w.running_timers(), 1)
			helpers.assert_eq(w.all_errors(), 0)
		end)
	end)

	helpers.it("leaves the newer copy alone when the older one's keystroke then fails", function()
		World.run(function(w)
			w.manual = true
			local synthetic = require("platform.input.synthetic_input")
			local emit = synthetic.emit_key_stroke
			synthetic.emit_key_stroke = function()
				synthetic.emit_key_stroke = emit
				replace_copy(w)
				return false
			end
			w.apps.copy_or_open_path()
			helpers.assert_eq(w.cancels, 1, "only the pause cancels a transaction")
			helpers.assert_eq(w.writes, 1, "only the pause restores")
			helpers.assert_true(w.apps.has_pending_apps_action())
		end)
	end)

	helpers.it("keeps the newer copy started while the older one checked the pasteboard", function()
		World.run(function(w)
			local clipboard = require("clipboard.adapters.clipboard")
			local count, calls = clipboard._change_count, 0
			clipboard._change_count = function()
				calls = calls + 1
				-- The snapshot reads twice; the third read is the action's own check.
				if calls == 3 then replace_copy(w) end
				return count()
			end
			w.selection = URL
			helpers.assert_eq(w.apps.copy_or_open_path(), false)
			w.run_timers()
			helpers.assert_eq(w.urls, { URL })
		end)
	end)
end)

helpers.describe("retries of a refused restore", function()
	--- Fails the keystroke while the transaction only retires later.
	local function fail_keystroke(w, capture_timer)
		w.manual, w.cancel_async, w.emit_refused = true, true, true
		w.queue_timer(capture_timer)
	end

	helpers.it("arms a retry when the late terminal's restore is refused", function()
		World.run(function(w)
			fail_keystroke(w)
			w.queue_timer({ start = "false" })
			w.write_modes = { "false" }
			w.apps.copy_or_open_path()
			helpers.assert_eq(w.running_timers(), 0)
			w.txs[1].complete("cancelled")
			helpers.assert_eq(w.running_timers(), 1)
			w.run_timers()
			helpers.assert_eq(w.board, w.original)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)

	for _, case in ipairs({ { name = "a copy", timer = { stop = "false" } },
		{ name = "a refused copy", timer = { start = "false", stop = "false" } } }) do
		helpers.it("keeps one retry when the unstopped timer of " .. case.name .. " ends first", function()
			World.run(function(w)
				fail_keystroke(w, case.timer)
				w.apps.copy_or_open_path()
				w.timers[1].stop_mode = "success"
				w.timers[1]:deliver()
				w.write_modes = { "false" }
				w.txs[1].complete("cancelled")
				helpers.assert_eq(w.running_timers(), 1)
			end)
		end)
	end

	helpers.it("reports nothing for a retry a pause completed during its write", function()
		World.run(function(w)
			w.write_modes = { "false" }
			w.apps.copy_or_open_path()
			w.timers[1]:fire()
			local write = hs.pasteboard.writeAllData
			hs.pasteboard.writeAllData = function()
				hs.pasteboard.writeAllData = write
				w.apps.pause_apps_actions()
				return false
			end
			w.timers[2]:fire()
			helpers.assert_eq(w.board, w.original)
			helpers.assert_eq(w.logged("error", "restore retry refused"), 0)
		end)
	end)

	helpers.it("stays unsettled for a pause that met a timer ending during the restore", function()
		World.run(function(w)
			w.manual = true
			w.queue_timer({ stop = "false" })
			w.apps.copy_or_open_path()
			w.on_write = function()
				w.on_write = nil
				w.timers[1].stop_mode = "success"
				w.timers[1]:deliver()
			end
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			helpers.assert_eq(w.apps.pause_apps_actions(), true)
		end)
	end)
end)

helpers.describe("a pause whose cleanup finishes while it runs", function()
	helpers.it("stays unsettled after a process that ends during the restore", function()
		World.run(function(w)
			w.manual = true
			w.queue_shell({ terminate = "refused" })
			w.apps.open_finder()
			w.apps.copy_or_open_path()
			w.on_write = function()
				w.on_write = nil
				w.shells[1].settle()
			end
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)

	helpers.it("stays unsettled after a refused restore that a nested pause completed", function()
		World.run(function(w)
			w.apps.copy_or_open_path()
			w.write_modes = { "false" }
			local logger = require("core.logger.engine.logger")
			local report = logger.error
			logger.error = function(...)
				logger.error = report
				w.apps.pause_apps_actions()
			end
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			helpers.assert_eq(w.board, w.original)
		end)
	end)
end)
