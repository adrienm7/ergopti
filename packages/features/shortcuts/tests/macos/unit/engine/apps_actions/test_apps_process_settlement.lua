--- tests/unit/shortcuts/engine/apps_actions/test_apps_process_settlement.lua

--- ==============================================================================
--- MODULE: Owned Processes of the App Actions
--- DESCRIPTION:
--- Refuses or delays every part of a process's life: its spawn, its result, its
--- settlement and its termination. A process not proven ended keeps its parent
--- busy, and no result is acted on twice or after a pause.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

helpers.describe("process results", function()
	helpers.it("keeps a reported process until it has ended", function()
		World.run(function(w)
			w.apps.open_finder()
			local shell = w.shells[1]
			shell.report(true)
			helpers.assert_true(w.apps.has_pending_apps_action())
			shell.settle()
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)

	helpers.it("releases an ended process even without a settlement observer", function()
		World.run(function(w)
			w.queue_shell({ observer_refusals = 9 })
			w.apps.open_finder()
			w.shells[1].isSettled = function() return true end
			w.shells[1].report(true)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)

	helpers.it("acts once on a result delivered twice", function()
		World.run(function(w)
			w.apps.open_downloads()
			w.shells[1].report(true, "none")
			w.shells[1].report(true, "none")
			helpers.assert_eq(#w.shells, 2)
		end)
	end)

	for _, case in ipairs({ { name = "found", result = "ok", opens = 0 }, { name = "none", result = "none", opens = 1 } }) do
		helpers.it("acts on a result returned during the spawn: " .. case.name, function()
			World.run(function(w)
				w.queue_shell({ sync = { true, case.result }, unsettled = true })
				w.apps.open_downloads()
				helpers.assert_eq(#w.shells, 1 + case.opens)
				if case.opens == 1 then w.shells[2].deliver(true) end
				helpers.assert_true(w.apps.has_pending_apps_action())
				w.shells[1].settle()
				helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			end)
		end)
	end

	helpers.it("releases a process already ended when its spawn returns", function()
		World.run(function(w)
			w.queue_shell({ sync = { true, "ok" } })
			w.apps.open_downloads()
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)
end)

helpers.describe("process results, part 2", function()
	for _, case in ipairs({ { name = "during the spawn", sync = true }, { name = "later", sync = false } }) do
		helpers.it("does not terminate the process whose result is being handled, " .. case.name, function()
			World.run(function(w)
				local pause_result
				w.on_launch = function()
					w.on_launch = nil
					pause_result = w.apps.pause_apps_actions()
				end
				if case.sync then w.queue_shell({ sync = { true, "none" }, unsettled = true }) end
				w.apps.open_downloads()
				if not case.sync then w.shells[1].report(true, "none") end
				helpers.assert_eq(pause_result, false)
				helpers.assert_eq(w.shells[1].terminate_calls, 0)
				helpers.assert_eq(w.apps.pause_apps_actions(), false)
				helpers.assert_eq(w.shells[1].terminate_calls, 1)
				w.shells[1].settle()
				helpers.assert_true(w.apps.pause_apps_actions())
			end)
		end)
	end

	helpers.it("logs a continuation that raises and stays usable", function()
		World.run(function(w)
			w.apps.open_downloads()
			w.on_launch = function() error("launcher exploded") end
			w.shells[1].deliver(true, "none")
			helpers.assert_eq(w.logged("error", "Finder window probe callback failed — "), 1)
			helpers.assert_eq(w.logged("error", "launcher exploded"), 1)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)
end)

helpers.describe("process spawn refusals", function()
	for _, case in ipairs({
		{ name = "raises", options = { throws = true } },
		{ name = "gives no handle", options = { no_handle = true } },
		{ name = "refuses without ending", options = { refused = true, terminate = "done" }, pending = true },
		{ name = "has no settled probe", options = { missing = "isSettled" }, pending = true },
		{ name = "has no settlement observer", options = { missing = "onSettled" }, pending = true },
		{ name = "cannot be terminated", options = { missing = "terminate" }, pending = true },
	}) do
		helpers.it("answers false when the process " .. case.name, function()
			World.run(function(w)
				w.files["/srv/data"] = true
				w.queue_shell(case.options)
				helpers.assert_eq(w.apps._open_or_search("/srv/data"), false)
				helpers.assert_eq(w.apps.has_pending_apps_action(), case.pending == true)
				helpers.assert_eq(w.apps.open_chatgpt("https://chat.invalid"), case.pending ~= true)
				helpers.assert_true(w.apps.open_chatgpt("https://chat.invalid", "gestures"))
			end)
		end)
	end

	helpers.it("waits for the refused process to end before the next action", function()
		World.run(function(w)
			w.queue_shell({ refused = true })
			w.apps.open_finder()
			helpers.assert_eq(w.apps.open_settings(), false)
			w.shells[1].settle()
			helpers.assert_true(w.apps.open_settings())
		end)
	end)

	helpers.it("answers false when a pause arrives during the spawn", function()
		World.run(function(w)
			w.files["/srv/data"] = true
			w.on_shell = function() w.apps.pause_apps_actions() end
			helpers.assert_eq(w.apps._open_or_search("/srv/data"), false)
			w.shells[1].deliver(true)
			helpers.assert_eq(w.logged("success", "Opened"), 0)
		end)
	end)
end)

helpers.describe("process termination on pause", function()
	for _, case in ipairs({
		{ mode = "refused", detail = "false (refused)." },
		{ mode = "throw", detail = "terminate exploded" },
		{ mode = "pending", detail = "true (pending)." },
		{ mode = "lying", detail = "false (settled)." },
	}) do
		helpers.it("keeps and logs a process whose termination is " .. case.mode, function()
			World.run(function(w)
				w.queue_shell({ terminate = case.mode })
				w.apps.open_finder()
				helpers.assert_eq(w.apps.pause_apps_actions(), false)
				helpers.assert_eq(w.logged("error", "open home folder process cleanup remains pending: "), 1)
				helpers.assert_eq(w.logged("error", case.detail), 1)
				w.shells[1].settle()
				helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			end)
		end)
	end

	helpers.it("logs nothing for a termination already proven", function()
		World.run(function(w)
			w.queue_shell({ terminate = "done" })
			w.apps.open_finder()
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			helpers.assert_eq(w.logged("error", "cleanup remains pending"), 0)
		end)
	end)

	helpers.it("names the Downloads process it could not stop", function()
		World.run(function(w)
			w.apps.open_downloads()
			w.shells[1].deliver(true, "none")
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.logged("error", "open Downloads process cleanup remains pending"), 1)
		end)
	end)

	helpers.it("names the selected path process it could not stop", function()
		World.run(function(w)
			w.files["/srv/data"] = true
			w.apps._open_or_search("/srv/data")
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.logged("error", "open selected path process cleanup remains pending"), 1)
		end)
	end)

	helpers.it("leaves a sibling parent's process running", function()
		World.run(function(w)
			w.apps.open_finder()
			helpers.assert_true(w.apps.pause_apps_actions("gestures"))
			helpers.assert_eq(w.shells[1].terminate_calls, 0)
			helpers.assert_eq(w.apps.has_pending_apps_action("gestures"), false)
			helpers.assert_true(w.apps.open_chatgpt("https://chat.invalid"), "a running process blocks nothing")
		end)
	end)

	for _, case in ipairs({ { name = "refuses", throws = false }, { name = "raises", throws = true } }) do
		helpers.it("logs a settlement observer that " .. case.name .. " and registers again on pause", function()
			World.run(function(w)
				w.queue_shell({ observer_refusals = 1, observer_throws = case.throws })
				w.apps.open_finder()
				helpers.assert_eq(w.logged("error",
					"open home folder process settlement observer was refused: "), 1)
				helpers.assert_eq(w.apps.pause_apps_actions(), false)
				w.shells[1].settle()
				helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			end)
		end)
	end
end)

helpers.describe("process termination on pause, part 2", function()
	helpers.it("logs no refusal for an observer that registers", function()
		World.run(function(w)
			w.apps.open_finder()
			helpers.assert_eq(w.logged("error", "observer was refused"), 0)
		end)
	end)
end)
