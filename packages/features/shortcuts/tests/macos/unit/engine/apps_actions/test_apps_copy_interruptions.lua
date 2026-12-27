--- tests/unit/shortcuts/engine/apps_actions/test_apps_copy_interruptions.lua

--- ==============================================================================
--- MODULE: Interrupted Copy Actions
--- DESCRIPTION:
--- A pause, a second copy or a stale completion landing inside one native call
--- of a copy in progress: what is still read, written, armed and opened.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local URL = "https://example.invalid"

--- Puts the front application on the selection path: at once elsewhere, after
--- an empty path read in a file manager.
local function front(w, app)
	w.app_id, w.finder_path = app, nil
	if app == "Finder" then w.board = {} end
	w.original_board = w.board
end

--- Runs `inside` once, during the next read of the clock a copy settles by.
local function on_clock_read(inside)
	local real = hs.timer.absoluteTime
	hs.timer.absoluteTime = function()
		hs.timer.absoluteTime = real
		inside()
		return real()
	end
end

--- Fires the capture timer of the selection read, past a file manager's path read.
local function reach_selection_timer(w, app)
	w.apps.copy_or_open_path()
	if app == "Finder" then w.timers[1]:fire() end
end

helpers.describe("a pause while the settle clock is read", function()
	for _, case in ipairs({ { app = "TextEdit", reads = 0 }, { app = "Finder", reads = 1 } }) do
		helpers.it("leaves the selection unread in " .. case.app, function()
			World.run(function(w)
				front(w, case.app)
				reach_selection_timer(w, case.app)
				on_clock_read(function() w.apps.pause_apps_actions() end)
				w.run_timers()
				helpers.assert_eq(w.reads, case.reads)
				helpers.assert_eq(#w.urls, 0)
				helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			end)
		end)
	end

	helpers.it("leaves a file manager's path unread", function()
		World.run(function(w)
			w.app_id = "Finder"
			w.apps.copy_or_open_path()
			on_clock_read(function() w.apps.pause_apps_actions() end)
			w.run_timers()
			helpers.assert_eq(w.reads, 0)
			helpers.assert_eq(#w.txs, 1)
		end)
	end)

	helpers.it("re-arms nothing for a copy dispatched late, and says why", function()
		World.run(function(w)
			w.manual = true
			w.apps.copy_or_open_path()
			w.now_ns = w.now_ns + 1e8
			w.txs[1].dispatch("dispatched")
			on_clock_read(function() w.apps.pause_apps_actions() end)
			local writes = w.writes
			w.txs[1].complete("complete")
			w.timers[1]:fire()
			helpers.assert_eq(w.writes, writes + 1, "the pause restores once")
			helpers.assert_eq(w.running_timers(), 0)
			helpers.assert_eq(w.logged("error", "selection timer refused — "
				.. "no clipboard capture owns this timer (restore=stale copy generation)."), 1)
		end)
	end)
end)

helpers.describe("a pause while the copied selection is read", function()
	for _, case in ipairs({ { app = "TextEdit", read = 1 }, { app = "Finder", read = 2 } }) do
		helpers.it("writes the refused restore only once in " .. case.app, function()
			World.run(function(w)
				front(w, case.app)
				w.board = { ["public.utf8-plain-text"] = "ORIGINAL" }
				if case.app == "Finder" then w.finder_path = "" end
				w.on_get = function(reads)
					if reads ~= case.read then return end
					w.write_modes = { "false" }
					w.apps.pause_apps_actions()
				end
				w.apps.copy_or_open_path()
				w.run_timers()
				helpers.assert_eq(w.writes, 1)
				helpers.assert_true(w.apps.has_pending_apps_action())
				helpers.assert_eq(#w.urls, 0)
			end)
		end)
	end
end)

helpers.describe("a pause and resume while the clipboard is restored", function()
	for _, app in ipairs({ "TextEdit", "Finder" }) do
		helpers.it("opens nothing of the interrupted copy in " .. app, function()
			World.run(function(w)
				front(w, app)
				w.board = { ["public.utf8-plain-text"] = "ORIGINAL" }
				w.manual, w.selection = true, URL
				w.apps.copy_or_open_path()
				if app == "Finder" then
					w.txs[1].dispatch("dispatched")
					w.txs[1].complete("complete")
					w.board = {}
					w.timers[#w.timers]:fire()
				end
				local tx = w.txs[#w.txs]
				tx.dispatch("dispatched")
				w.timers[#w.timers]:fire()
				local resumed
				w.on_write = function()
					w.on_write = nil
					w.apps.pause_apps_actions()
					resumed = w.apps.resume_apps_actions()
				end
				tx.complete("complete")
				helpers.assert_eq(resumed, true)
				helpers.assert_eq(#w.urls, 0)
			end)
		end)
	end
end)

helpers.describe("a copy refused or paused before any keystroke", function()
	for _, app in ipairs({ "TextEdit", "Finder" }) do
		helpers.it("does not touch the pasteboard while another copy owns it, in " .. app, function()
			World.run(function(w)
				w.app_id, w.manual = app, true
				w.apps.copy_or_open_path()
				local reads = w.count_reads
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(w.count_reads, reads)
			end)
		end)

		helpers.it("sends no keystroke after a pause during the clear, in " .. app, function()
			World.run(function(w)
				w.app_id = app
				w.on_clear = function()
					w.on_clear = nil
					w.apps.pause_apps_actions()
				end
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(#w.txs, 0)
				helpers.assert_eq(w.all_errors(), 0)
			end)
		end)
	end

	helpers.it("asks the pasteboard nothing more after a pause during the snapshot", function()
		World.run(function(w)
			w.on_read_all = function() w.apps.pause_apps_actions() end
			helpers.assert_eq(w.apps.copy_or_open_path(), false)
			-- The snapshot's own two reads, before and after the data.
			helpers.assert_eq(w.count_reads, 2)
		end)
	end)
end)

helpers.describe("what each front application copies", function()
	for _, case in ipairs({
		{ app = "Finder", keys = "cmd+alt+c" }, { app = "Path Finder", keys = "cmd+alt+c" },
		{ app = "QSpace Pro", keys = "cmd+alt+c" }, { app = "TextEdit", keys = "cmd+c" },
	}) do
		helpers.it("sends " .. case.keys .. " to " .. case.app, function()
			World.run(function(w)
				w.app_id = case.app
				w.apps.copy_or_open_path()
				helpers.assert_eq(w.emits[1].keys, case.keys)
			end)
		end)
	end

	for _, app in ipairs({ "TextEdit", "Finder" }) do
		for _, word in ipairs({ "x", "mutated" }) do
			helpers.it("searches the one word '" .. word .. "' selected in " .. app, function()
				World.run(function(w)
					front(w, app)
					w.selection = word
					w.apps.copy_or_open_path()
					w.run_timers()
					helpers.assert_eq(#w.urls, 1)
					helpers.assert_contains(w.urls[1], "q:" .. word)
				end)
			end)
		end
	end
end)
