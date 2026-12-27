--- tests/unit/shortcuts/engine/apps_actions/test_apps_clipboard_give_back.lua

--- ==============================================================================
--- MODULE: Giving the Clipboard Back
--- DESCRIPTION:
--- Refuses the native restore, hides the clipboard generation or refuses the
--- retry timer, and checks that the user's clipboard still comes back, that a
--- newer copy is never overwritten and that no action starts meanwhile.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local URL = "https://chat.invalid"

--- Copies a selection and lets the capture timer read it.
local function capture(w)
	helpers.assert_true(w.apps.copy_or_open_path())
	w.timers[1]:fire()
end

local function assert_back(w)
	helpers.assert_eq(w.board, w.original, "the user's clipboard must come back")
	helpers.assert_eq(w.apps.has_pending_apps_action(), false)
	helpers.assert_true(w.apps.open_chatgpt(URL), "admission reopens once the clipboard is back")
end

helpers.describe("refused restore: retried until it lands", function()
	for _, app in ipairs({ "TextEdit", "Finder" }) do
		helpers.it("retries in " .. app .. " with one timer at a time", function()
			World.run(function(w)
				w.app_id, w.finder_path = app, nil
				w.write_modes = { "false", "false_bumps", "throw" }
				helpers.assert_true(w.apps.copy_or_open_path())
				for _ = 1, app == "Finder" and 2 or 1 do w.timers[#w.timers]:fire() end
				helpers.assert_eq(w.running_timers(), 1)
				helpers.assert_eq(w.timers[#w.timers].delay, 0.2)
				helpers.assert_eq(w.apps.open_chatgpt(URL), false)
				helpers.assert_true(w.apps.open_chatgpt(URL, "gestures"), "a sibling parent stays open")
				w.run_timers()
				assert_back(w)
				helpers.assert_eq(w.logged("error", "clipboard restore retry refused — "), 2)
				helpers.assert_eq(w.logged("error",
					"retry refused — copy clipboard restoration refused."), 2)
				helpers.assert_eq(w.logged("error", "could not be armed"), 0)
			end)
		end)
	end

	helpers.it("lets the next capture be refused nothing", function()
		World.run(function(w)
			w.write_modes = { "false" }
			capture(w)
			w.run_timers()
			helpers.assert_true(w.apps.copy_or_open_path())
			helpers.assert_true(w.apps.open_chatgpt(URL), "no debt survives the recovered capture")
		end)
	end)

	helpers.it("lets other actions run while a capture is merely waiting", function()
		World.run(function(w)
			helpers.assert_true(w.apps.copy_or_open_path())
			helpers.assert_true(w.apps.has_pending_apps_action())
			helpers.assert_true(w.apps.open_chatgpt(URL))
			helpers.assert_eq(w.apps.has_pending_apps_action("gestures"), false)
		end)
	end)

	helpers.it("retries the empty clipboard when the clear is refused", function()
		World.run(function(w)
			w.board = {}
			helpers.assert_true(w.apps.copy_or_open_path())
			w.clear_error = true
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			helpers.assert_eq(w.apps.open_chatgpt(URL), false)
			helpers.assert_eq(w.logged("error", "apps pause clipboard restore remains pending: "), 1)
			helpers.assert_eq(w.logged("error", "clear exploded"), 1)
			w.clear_error = false
			helpers.assert_true(w.apps.pause_apps_actions())
			helpers.assert_eq(w.board, {})
		end)
	end)

	helpers.it("keeps admission closed after a refused restore before the read", function()
		World.run(function(w)
			w.write_modes = { "throw" }
			helpers.assert_true(w.apps.copy_or_open_path())
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			helpers.assert_eq(w.logged("error", "write exploded"), 1)
			helpers.assert_eq(w.apps.resume_apps_actions(), true)
			helpers.assert_eq(w.board, w.original)
		end)
	end)
end)

helpers.describe("refused restore: retried until it lands, part 2", function()
	helpers.it("stays paused when resume cannot give the clipboard back", function()
		World.run(function(w)
			w.write_modes = { "false", "false" }
			helpers.assert_true(w.apps.copy_or_open_path())
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			helpers.assert_eq(w.apps.resume_apps_actions(), false)
			helpers.assert_true(w.apps.is_apps_actions_paused())
			helpers.assert_eq(w.logged("error", "apps resume cleanup clipboard restore remains pending"), 1)
			helpers.assert_true(w.apps.resume_apps_actions())
			helpers.assert_eq(w.apps.is_apps_actions_paused(), false)
			helpers.assert_eq(w.board, w.original)
		end)
	end)

	helpers.it("leaves a sibling parent's capture alone on pause", function()
		World.run(function(w)
			helpers.assert_true(w.apps.copy_or_open_path())
			helpers.assert_true(w.apps.pause_apps_actions("gestures"))
			helpers.assert_eq(w.writes, 0)
			helpers.assert_eq(w.running_timers(), 1)
			w.run_timers()
			helpers.assert_eq(#w.urls, 1)
		end)
	end)
end)

helpers.describe("refused restore: the clipboard generation", function()
	helpers.it("accepts a newer copy made while a retry was pending", function()
		World.run(function(w)
			w.write_modes = { "false" }
			capture(w)
			local later = { ["public.utf8-plain-text"] = "LATER" }
			w.board, w.generation = later, w.generation + 1
			helpers.assert_true(w.apps.pause_apps_actions(), "a revoked snapshot settles the pause")
			helpers.assert_eq(w.board, later)
			helpers.assert_eq(w.logged("info", "clipboard ownership changed"), 1)
			helpers.assert_eq(w.logged("error", ""), 0)
		end)
	end)

	helpers.it("accepts a copy made just before the native write", function()
		World.run(function(w)
			helpers.assert_true(w.apps.copy_or_open_path())
			local later = { ["public.utf8-plain-text"] = "LATER" }
			local restoring = false
			w.on_get = function()
				local seen = w.count_reads
				restoring = true
				w.count_hook = function(count)
					-- One read after the selection, one before the restore, one inside it.
					if restoring and count == seen + 3 then w.board, w.generation = later, w.generation + 1 end
				end
			end
			w.timers[1]:fire()
			helpers.assert_eq(w.board, later)
			helpers.assert_eq(w.writes, 0)
			helpers.assert_eq(w.logged("info", "clipboard ownership changed"), 1)
			helpers.assert_eq(w.logged("error", "restore"), 0)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			helpers.assert_true(w.apps.open_chatgpt(URL))
		end)
	end)

	helpers.it("waits for the generation to be readable again before restoring", function()
		World.run(function(w)
			helpers.assert_true(w.apps.copy_or_open_path())
			w.on_get = function()
				local seen = w.count_reads
				w.count_hook = function(count) w.count_broken = count == seen + 2 end
			end
			w.timers[1]:fire()
			helpers.assert_eq(w.writes, 0)
			helpers.assert_eq(w.apps.open_chatgpt(URL), false)
			w.count_hook, w.count_broken = nil, false
			w.run_timers()
			assert_back(w)
			helpers.assert_eq(w.logged("error", "could not be armed"), 0)
		end)
	end)

	helpers.it("reports an unreadable generation on every retry", function()
		World.run(function(w)
			helpers.assert_true(w.apps.copy_or_open_path())
			w.on_get = function()
				local seen = w.count_reads
				w.count_hook = function(count) w.count_broken = count > seen + 1 end
			end
			w.timers[1]:fire()
			w.timers[#w.timers]:fire()
			helpers.assert_eq(w.logged("error", "native clipboard change count is unavailable"), 1)
			w.count_hook, w.count_broken = nil, false
			w.run_timers()
			helpers.assert_eq(w.board, w.original)
		end)
	end)
end)

helpers.describe("refused restore: the clipboard generation, part 2", function()
	for _, case in ipairs({ { name = "before", offset = 0 }, { name = "after", offset = 1 } }) do
		helpers.it("never restores a selection read with no count " .. case.name .. " it", function()
			World.run(function(w)
				helpers.assert_true(w.apps.copy_or_open_path())
				local first = w.count_reads + 1 + case.offset
				w.count_hook = function(count) w.count_broken = count == first end
				w.timers[1]:fire()
				helpers.assert_eq(w.logged("error",
					"clipboard generation is unavailable; the snapshot is retained."), 1)
				helpers.assert_eq(w.apps.open_chatgpt(URL), false)
				w.timers[#w.timers]:fire()
				helpers.assert_eq(w.writes, 0)
				helpers.assert_eq(w.logged("error",
					"retry refused — copy result ownership count is unavailable."), 1)
				helpers.assert_eq(w.apps.pause_apps_actions(), false)
			end)
		end)
	end

	helpers.it("keeps the last known generation when a failed write hides it", function()
		World.run(function(w)
			w.write_modes = { "false_blind" }
			capture(w)
			w.count_broken = false
			w.run_timers()
			assert_back(w)
		end)
	end)
end)

helpers.describe("refused restore: no retry timer", function()
	for _, case in ipairs({
		{ name = "restores at once", writes = { "false" }, errors = 0 },
		{ name = "keeps the debt and says why", writes = { "false", "false" }, errors = 1 },
	}) do
		helpers.it("when the retry timer is refused it " .. case.name, function()
			World.run(function(w)
				w.write_modes = case.writes
				helpers.assert_true(w.apps.copy_or_open_path())
				w.queue_timer({ start = "false" })
				w.timers[1]:fire()
				helpers.assert_eq(w.writes, 2)
				helpers.assert_eq(w.logged("error",
					"clipboard restore retry could not be armed — timer acquisition refused."), case.errors)
				helpers.assert_eq(w.board == w.original or w.writes == 2, true)
				helpers.assert_eq(w.apps.has_pending_apps_action(), case.errors == 1)
				helpers.assert_eq(w.apps.open_chatgpt(URL), case.errors == 0)
			end)
		end)
	end

	helpers.it("names a restore retry timer that will not stop", function()
		World.run(function(w)
			w.write_modes = { "false" }
			w.queue_timer()
			w.queue_timer({ stop = "false" })
			capture(w)
			w.apps.pause_apps_actions()
			helpers.assert_eq(w.logged("error",
				"copy_or_open_path restore retry timer cleanup remains pending"), 1)
		end)
	end)
end)
