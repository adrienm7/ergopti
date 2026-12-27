--- tests/unit/shortcuts/engine/apps_actions/test_apps_reentrant_boundaries.lua

--- ==============================================================================
--- MODULE: Re-entrant Boundaries of the App Actions
--- DESCRIPTION:
--- Questions the module from inside a native call, lets a due timer outlive its
--- cancellation and lets another action leave cleanup debt while a copy waits.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local URL = "https://example.invalid"

helpers.describe("inside the clipboard snapshot", function()
	helpers.it("is pending and admits no other action", function()
		World.run(function(w)
			local seen = {}
			w.on_read_all = function()
				w.on_read_all = nil
				seen = { w.apps.has_pending_apps_action(), w.apps.open_chatgpt(URL), w.apps.resume_apps_actions(),
					w.apps.has_pending_apps_action("gestures") }
			end
			helpers.assert_true(w.apps.copy_or_open_path())
			helpers.assert_eq(seen, { true, false, false, false })
		end)
	end)
end)

helpers.describe("a capture timer due before it could stop", function()
	helpers.it("reads nothing once its copy failed", function()
		World.run(function(w)
			w.manual, w.selection = true, URL
			w.queue_timer({ stop = "false" })
			w.apps.copy_or_open_path()
			w.txs[1].dispatch("dispatched")
			w.timers[1]:deliver()
			w.timers[1].stop_mode = "success"
			w.txs[1].complete("failed")
			helpers.assert_eq({ w.reads, #w.urls }, { 0, 0 })
			helpers.assert_eq(w.board, w.original)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)

	helpers.it("is dropped when it later stops by itself", function()
		World.run(function(w)
			w.manual = true
			w.queue_timer({ stop = "false" })
			w.apps.copy_or_open_path()
			w.txs[1].dispatch("dispatched")
			w.txs[1].complete("failed")
			helpers.assert_true(w.apps.has_pending_apps_action())
			w.timers[1].stop_mode = "success"
			w.timers[1]:deliver()
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)

	helpers.it("opens the folder once it stops", function()
		World.run(function(w)
			w.launchable["qspace"] = true
			w.queue_timer({ stop = "false" })
			w.apps.open_finder()
			w.timers[1]:deliver()
			helpers.assert_eq(#w.shells, 0)
			w.timers[1].stop_mode = "success"
			w.timers[1]:deliver()
			helpers.assert_eq(#w.shells, 1)
		end)
	end)
end)

helpers.describe("debt left by another action while a copy waits", function()
	helpers.it("does not stop the copy from being read", function()
		World.run(function(w)
			w.manual, w.selection = true, URL
			w.apps.copy_or_open_path()
			w.queue_shell({ refused = true })
			w.apps.open_finder()
			w.now_ns = w.now_ns + 1e8
			w.txs[1].dispatch("dispatched")
			w.txs[1].complete("complete")
			w.run_timers()
			helpers.assert_eq(w.urls, { URL })
		end)
	end)
end)

helpers.describe("a single retry after a late cancellation", function()
	for _, case in ipairs({ { name = "a refused emit", field = "emit_refused" },
		{ name = "a refused seal", field = "seal_refused" } }) do
		helpers.it("keeps one retry timer after " .. case.name, function()
			World.run(function(w)
				w.manual, w.cancel_async, w[case.field] = true, true, true
				w.write_modes = { "false" }
				w.apps.copy_or_open_path()
				helpers.assert_eq(w.running_timers(), 1)
				w.txs[1].complete("failed")
				helpers.assert_eq(w.running_timers(), 1)
				w.run_timers()
				helpers.assert_eq(w.board, w.original)
				helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			end)
		end)
	end
end)

helpers.describe("quiet and unusual answers", function()
	helpers.it("reports no error for a copy made while the selection was read", function()
		World.run(function(w)
			w.apps.copy_or_open_path()
			w.on_get = function()
				local seen = w.count_reads
				w.count_hook = function(count)
					if count == seen + 2 then w.generation = w.generation + 1 end
				end
			end
			w.timers[1]:fire()
			helpers.assert_eq(w.writes, 0)
			helpers.assert_eq(w.all_errors(), 0)
		end)
	end)

	for _, app in ipairs({ "TextEdit", "Finder" }) do
		helpers.it("opens nothing when " .. app .. " copied no text", function()
			World.run(function(w)
				w.app_id, w.finder_path, w.selection = app, nil, nil
				w.apps.copy_or_open_path()
				w.run_timers()
				helpers.assert_eq(#w.urls + #w.notices, 0)
				helpers.assert_eq(w.all_errors(), 0)
				helpers.assert_eq(w.board, w.original)
			end)
		end)
	end

	helpers.it("sends no second copy after a pause during an empty path read", function()
		World.run(function(w)
			w.app_id, w.finder_path, w.board = "Finder", nil, {}
			w.on_get = function() w.apps.pause_apps_actions() end
			w.apps.copy_or_open_path()
			w.run_timers()
			helpers.assert_eq(#w.txs, 1)
		end)
	end)

	helpers.it("does not blame another capture when paused", function()
		World.run(function(w)
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.apps.copy_or_open_path(), false)
			helpers.assert_eq(w.logged("debug", "another capture owns the clipboard"), 0)
		end)
	end)

	helpers.it("launches a manager when the system lists no application at all", function()
		World.run(function(w)
			w.running = nil
			w.launchable["finder"] = true
			w.apps.open_finder()
			helpers.assert_eq(w.launches[#w.launches], "finder")
		end)
	end)

	for _, case in ipairs({ { action = "open_downloads", label = "open Downloads" },
		{ action = "open_finder", label = "open home folder" } }) do
		helpers.it("names the deferred " .. case.label .. " process it could not stop", function()
			World.run(function(w)
				w.launchable["qspace"] = true
				w.apps[case.action]()
				if case.action == "open_downloads" then w.shells[1].deliver(true, "none") end
				w.run_timers()
				w.apps.pause_apps_actions()
				helpers.assert_eq(w.logged("error", case.label .. " process cleanup remains pending"), 1)
			end)
		end)
	end
end)
