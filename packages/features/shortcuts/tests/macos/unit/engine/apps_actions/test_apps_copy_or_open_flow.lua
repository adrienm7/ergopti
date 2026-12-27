--- tests/unit/shortcuts/engine/apps_actions/test_apps_copy_or_open_flow.lua

--- ==============================================================================
--- MODULE: Copy the Path, or Open the Selection
--- DESCRIPTION:
--- Drives the smart path shortcut from the key press to the notice or the
--- opened address: which application counts as a file manager, what is read
--- from the clipboard, and that the user's clipboard comes back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local function keys(w)
	local out = {}
	for index, emit in ipairs(w.emits) do out[index] = emit.keys end
	return out
end

local function assert_restored(w)
	helpers.assert_eq(w.board, w.original, "the user's clipboard must come back")
	helpers.assert_eq(w.apps.has_pending_apps_action(), false)
end

helpers.describe("copy or open: which application is a file manager", function()
	for _, name in ipairs({ "QSpace Pro", "Path Finder", "ForkLift", "Commander One",
		"TotalFinder", "XtraFinder", "Finder" }) do
		helpers.it("asks " .. name .. " for the path", function()
			World.run(function(w)
				w.app_id = name
				helpers.assert_true(w.apps.copy_or_open_path())
				helpers.assert_eq(keys(w), { "cmd+alt+c" })
				helpers.assert_eq(w.emits[1].delay, 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "an unknown identifier", app_id = false, expected = "cmd+c" },
		{ name = "another application", app_id = "TextEdit", front = "Finder", expected = "cmd+c" },
		{ name = "no identifier and Finder in front", app_id = "", front = "Finder", expected = "cmd+alt+c" },
		{ name = "no identifier and nothing in front", app_id = "", expected = "cmd+c" },
		{ name = "no identifier and a failing front lookup", app_id = "", raise = true, expected = "cmd+c" },
	}) do
		helpers.it("copies with " .. case.expected .. " for " .. case.name, function()
			World.run(function(w)
				w.app_id = case.app_id or nil
				w.front_error = case.raise
				if case.front then w.front = { name = function() return case.front end } end
				helpers.assert_true(w.apps.copy_or_open_path())
				helpers.assert_eq(keys(w), { case.expected })
			end)
		end)
	end
end)

helpers.describe("copy or open: the selection outside a file manager", function()
	helpers.it("opens the selected address and gives the clipboard back", function()
		World.run(function(w)
			w.selection = "https://example.invalid"
			helpers.assert_true(w.apps.copy_or_open_path())
			helpers.assert_eq(w.timers[1].delay, 0.2)
			w.run_timers()
			helpers.assert_eq(w.urls, { "https://example.invalid" })
			assert_restored(w)
			helpers.assert_eq(w.logged("info", "ownership changed"), 0)
			helpers.assert_eq(w.logged("error", ""), 0)
		end)
	end)

	helpers.it("opens nothing for an empty selection", function()
		World.run(function(w)
			w.selection = ""
			w.apps.copy_or_open_path()
			w.run_timers()
			helpers.assert_eq(#w.urls + #w.notices, 0)
			assert_restored(w)
		end)
	end)

	helpers.it("logs a selection that cannot be read and opens nothing", function()
		World.run(function(w)
			w.on_get = function() error("read exploded") end
			w.apps.copy_or_open_path()
			w.run_timers()
			helpers.assert_eq(w.logged("error", "selection read failed"), 1)
			helpers.assert_eq(#w.urls, 0)
			assert_restored(w)
		end)
	end)

	helpers.it("leaves a later copy of the user alone", function()
		World.run(function(w)
			w.apps.copy_or_open_path()
			local later = { ["public.utf8-plain-text"] = "LATER" }
			w.on_get = function() w.board, w.generation = later, w.generation + 1 end
			w.run_timers()
			helpers.assert_eq(w.board, later)
			helpers.assert_eq(w.writes, 0)
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			helpers.assert_eq(w.logged("info", "clipboard ownership changed"), 1)
			helpers.assert_eq(w.logged("error", ""), 0)
		end)
	end)
end)

helpers.describe("copy or open: the path in a file manager", function()
	helpers.it("announces the copied path and keeps it on the clipboard", function()
		World.run(function(w)
			w.app_id = "Finder"
			w.apps.copy_or_open_path()
			helpers.assert_eq(w.timers[1].delay, 0.15)
			w.run_timers()
			helpers.assert_eq(w.notices,
				{ { message = "shortcuts.copy_path_notif /Users/user/report.txt", kind = "success" } })
			helpers.assert_eq(w.board["public.utf8-plain-text"], "/Users/user/report.txt")
			helpers.assert_eq(w.apps.has_pending_apps_action(), false)
		end)
	end)

	for _, path in ipairs({ false, "" }) do
		helpers.it("copies the selection when the path is " .. (path or "missing"), function()
			World.run(function(w)
				w.app_id = "Finder"
				w.finder_path = path or nil
				if path == "" then w.finder_path = "" end
				w.selection = "https://example.invalid"
				w.apps.copy_or_open_path()
				w.run_timers()
				helpers.assert_eq(keys(w), { "cmd+alt+c", "cmd+c" })
				helpers.assert_eq(w.urls, { "https://example.invalid" })
				helpers.assert_eq(#w.notices, 0)
				helpers.assert_eq(w.logged("debug", "Finder did not write a path"), 1)
				assert_restored(w)
			end)
		end)
	end

	helpers.it("restores and logs when the path cannot be read", function()
		World.run(function(w)
			w.app_id = "Finder"
			w.on_get = function() error("read exploded") end
			w.apps.copy_or_open_path()
			w.run_timers()
			helpers.assert_eq(w.logged("error", "copy_or_open_path Finder path read failed — "), 1)
			helpers.assert_eq(keys(w), { "cmd+alt+c" })
			assert_restored(w)
		end)
	end)

	helpers.it("logs a fallback selection that cannot be read", function()
		World.run(function(w)
			w.app_id, w.finder_path = "Finder", nil
			w.on_get = function(count) if count == 2 then error("read exploded") end end
			w.apps.copy_or_open_path()
			w.run_timers()
			helpers.assert_eq(w.logged("error", "selection read failed"), 1)
			helpers.assert_eq(#w.urls, 0)
			assert_restored(w)
		end)
	end)

	helpers.it("sends no second copy after a pause during the path read", function()
		World.run(function(w)
			w.app_id, w.finder_path = "Finder", nil
			w.on_get = function() w.apps.pause_apps_actions() end
			w.apps.copy_or_open_path()
			w.run_timers()
			helpers.assert_eq(#w.txs, 1)
			helpers.assert_eq(w.board, w.original)
		end)
	end)
end)

helpers.describe("copy or open: the path in a file manager, part 2", function()
	helpers.it("opens nothing after a pause during the fallback restore", function()
		World.run(function(w)
			w.app_id, w.finder_path = "Finder", nil
			w.selection = "https://example.invalid"
			w.on_write = function() w.on_write = nil; w.apps.pause_apps_actions() end
			w.apps.copy_or_open_path()
			w.run_timers()
			helpers.assert_eq(#w.urls, 0)
		end)
	end)

	helpers.it("opens nothing after a pause during the selection restore", function()
		World.run(function(w)
			w.selection = "https://example.invalid"
			w.on_write = function() w.on_write = nil; w.apps.pause_apps_actions() end
			w.apps.copy_or_open_path()
			w.run_timers()
			helpers.assert_eq(#w.urls, 0)
		end)
	end)
end)

helpers.describe("copy or open: refusals before the copy", function()
	for _, app in ipairs({ "TextEdit", "Finder" }) do
		helpers.it("keeps a copy made between the snapshot and the clear in " .. app, function()
			World.run(function(w)
				w.app_id = app
				local later = { ["public.utf8-plain-text"] = "LATER" }
				w.count_hook = function(count)
					if count == 3 then w.board, w.generation = later, w.generation + 1 end
				end
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(w.board, later)
				helpers.assert_eq(w.clears + #w.txs, 0)
				helpers.assert_eq(w.apps.has_pending_apps_action(), false)
			end)
		end)

		helpers.it("restores and logs a refused clipboard clear in " .. app, function()
			World.run(function(w)
				w.app_id, w.clear_error = app, true
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(w.logged("error", "copy_or_open_path clipboard clear failed — "), 1)
				helpers.assert_eq(#w.txs, 0)
				assert_restored(w)
			end)
		end)

		helpers.it("sends no copy after a pause during the clear in " .. app, function()
			World.run(function(w)
				w.app_id = app
				w.on_clear = function() w.apps.pause_apps_actions() end
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(#w.txs, 0)
				helpers.assert_eq(w.board, w.original)
			end)
		end)

		helpers.it("touches no clipboard it cannot preserve in " .. app, function()
			World.run(function(w)
				w.app_id, w.multi_item = app, true
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(w.clears + w.writes + #w.txs, 0)
				helpers.assert_eq(w.logged("error", "copy_or_open_path: clipboard snapshot failed."), 1)
			end)
		end)
	end

	helpers.it("refuses a second capture until the first one ends", function()
		World.run(function(w)
			helpers.assert_true(w.apps.copy_or_open_path())
			helpers.assert_eq(w.apps.copy_or_open_path(), false)
			w.app_id = "Finder"
			helpers.assert_eq(w.apps.copy_or_open_path(), false)
			helpers.assert_eq(w.logged("debug", "ignored while another capture owns the clipboard"), 2)
			w.run_timers()
			helpers.assert_true(w.apps.copy_or_open_path())
		end)
	end)

	helpers.it("stays out while another feature borrows the clipboard", function()
		World.run(function(w)
			require("clipboard.borrowers").register("search", function() return true end)
			helpers.assert_eq(w.apps.copy_or_open_path(), false)
			helpers.assert_eq(w.clears, 0)
			helpers.assert_eq(w.logged("info", "ignored while search borrows the clipboard"), 1)
		end)
	end)
end)

helpers.describe("copy or open: refusals before the copy, part 2", function()
	helpers.it("restores an empty clipboard by clearing it", function()
		World.run(function(w)
			w.board = {}
			w.apps.copy_or_open_path()
			helpers.assert_true(w.apps.pause_apps_actions())
			helpers.assert_eq(w.board, {})
			helpers.assert_eq(w.writes, 0)
		end)
	end)
end)
