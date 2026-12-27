--- tests/unit/shortcuts/engine/apps_actions/test_apps_copy_handoff.lua

--- ==============================================================================
--- MODULE: The Copy Keystroke Handoff
--- DESCRIPTION:
--- Holds the synthetic copy open and reports its dispatch and end in every
--- order: the clipboard is read only after both and after the settle delay, a
--- failed or interrupted copy restores it, and a revoked copy types nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.apps_actions.apps_world")

local URL = "https://example.invalid"

local function manual(body, options)
	World.run(function(w)
		w.manual, w.selection = true, URL
		for key, value in pairs(options or {}) do w[key] = value end
		body(w)
	end)
end

local function assert_back(w)
	helpers.assert_eq(w.board, w.original, "the user's clipboard must come back")
	helpers.assert_eq(w.apps.has_pending_apps_action(), false)
end

helpers.describe("copy handoff: when the selection is read", function()
	helpers.it("waits for the copy to end after its delay ran out", function()
		manual(function(w)
			helpers.assert_true(w.apps.copy_or_open_path())
			w.txs[1].dispatch("dispatched")
			w.timers[1]:fire()
			helpers.assert_eq(w.reads, 0)
			w.txs[1].complete("complete")
			helpers.assert_eq(w.urls, { URL })
			assert_back(w)
		end)
	end)

	helpers.it("waits for the delay after the copy ended, without a second timer", function()
		manual(function(w)
			w.apps.copy_or_open_path()
			w.txs[1].dispatch("dispatched")
			w.txs[1].complete("complete")
			helpers.assert_eq({ #w.timers, w.reads }, { 1, 0 })
			w.timers[1]:fire()
			helpers.assert_eq(w.urls, { URL })
		end)
	end)

	helpers.it("measures the delay from the dispatch, not from the key press", function()
		manual(function(w)
			w.apps.copy_or_open_path()
			w.now_ns = w.now_ns + 1e8
			w.txs[1].dispatch("dispatched")
			w.timers[1]:fire()
			helpers.assert_eq(w.reads, 0)
			helpers.assert_eq(#w.timers, 2)
			helpers.assert_true(math.abs(w.timers[2].delay - 0.1) < 1e-13, "the remaining delay is re-armed")
			w.txs[1].complete("complete")
			helpers.assert_eq(#w.timers, 2)
			w.timers[2]:fire()
			helpers.assert_eq(w.urls, { URL })
		end)
	end)

	helpers.it("still waits when one nanosecond is left", function()
		manual(function(w)
			w.apps.copy_or_open_path()
			w.now_ns = w.now_ns + 1
			w.txs[1].dispatch("dispatched")
			w.txs[1].complete("complete")
			w.timers[1]:fire()
			helpers.assert_eq({ #w.timers, w.reads }, { 2, 0 })
		end)
	end)

	helpers.it("re-arms a full delay when the timer ran out before the dispatch", function()
		manual(function(w)
			w.apps.copy_or_open_path()
			w.timers[1]:fire()
			w.txs[1].dispatch("dispatched")
			helpers.assert_eq({ #w.timers, w.timers[2].delay, w.reads }, { 2, 0.2, 0 })
			w.txs[1].complete("complete")
			helpers.assert_eq({ #w.timers, w.reads }, { 2, 0 })
			w.timers[2]:fire()
			helpers.assert_eq(w.urls, { URL })
		end)
	end)

	helpers.it("never reads for a dispatch that was not confirmed", function()
		manual(function(w)
			w.apps.copy_or_open_path()
			w.txs[1].dispatch("dropped")
			w.txs[1].complete("complete")
			w.timers[1]:fire()
			helpers.assert_eq({ #w.timers, w.reads, #w.urls }, { 1, 0, 0 })
		end)
	end)
end)

helpers.describe("copy handoff: failures", function()
	helpers.it("restores and logs a copy that ended incomplete", function()
		manual(function(w)
			w.apps.copy_or_open_path()
			w.txs[1].dispatch("dispatched")
			w.txs[1].complete("failed")
			helpers.assert_eq(w.logged("error", "copy_or_open_path copy transaction failed — failed (restore=nil)."), 1)
			helpers.assert_eq(w.running_timers(), 0, "the capture timer is stopped")
			assert_back(w)
		end)
	end)

	helpers.it("retries the restore of a failed copy and reads nothing later", function()
		manual(function(w)
			w.write_modes = { "false" }
			w.queue_timer({ stop = "false" })
			w.apps.copy_or_open_path()
			w.txs[1].dispatch("dispatched")
			w.txs[1].complete("failed")
			helpers.assert_eq(w.logged("error",
				"copy_or_open_path selection timer cleanup remains pending: false."), 1)
			w.timers[1]:deliver()
			helpers.assert_eq(w.reads, 0, "a canceled capture timer reads nothing")
			w.run_timers()
			helpers.assert_eq(#w.urls, 0)
			helpers.assert_eq(w.board, w.original)
		end)
	end)

	for _, case in ipairs({
		{ name = "an emit refusal", field = "emit_refused", detail = "copy shortcut admission refused", cancels = 1 },
		{ name = "a seal refusal", field = "seal_refused", detail = "copy transaction seal refused", cancels = 1 },
		{ name = "no transaction", field = "begin_error", detail = "begin exploded", cancels = 0 },
	}) do
		helpers.it("answers false and restores after " .. case.name, function()
			manual(function(w)
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(w.logged("error", "copy_or_open_path copy dispatch failed — "), 1)
				helpers.assert_eq(w.logged("error", case.detail), 1)
				helpers.assert_eq(w.cancels, case.cancels)
				assert_back(w)
			end, { [case.field] = true })
		end)
	end
end)

helpers.describe("copy handoff: failures, part 2", function()
	for _, app in ipairs({ "TextEdit", "Finder" }) do
		helpers.it("answers false in " .. app .. " while the restore is still refused", function()
			manual(function(w)
				w.app_id, w.write_modes = app, { "false", "false" }
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_true(w.apps.has_pending_apps_action())
				w.run_timers()
				helpers.assert_eq(w.board, w.original)
			end, { emit_refused = true })
		end)

		helpers.it("answers false in " .. app .. " when its timer and restore are refused", function()
			manual(function(w)
				w.app_id, w.write_modes = app, { "false", "false" }
				w.queue_timer({ start = "false" })
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(#w.emits, 0)
				w.run_timers()
				helpers.assert_eq(w.board, w.original)
			end)
		end)

		helpers.it("answers false in " .. app .. " when a pause arrives as the copy is sent", function()
			World.run(function(w)
				w.app_id = app
				w.on_seal = function() w.apps.pause_apps_actions() end
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(w.board, w.original)
			end)
		end)
	end

	helpers.it("names a refused capture timer", function()
		manual(function(w)
			w.queue_timer({ start = "false" })
			helpers.assert_eq(w.apps.copy_or_open_path(), false)
			helpers.assert_eq(w.logged("error",
				"copy_or_open_path selection timer refused — timer acquisition refused (restore=nil)."), 1)
			assert_back(w)
		end)
	end)

	for _, case in ipairs({
		{ app = "Finder", path = true, label = "Finder path" },
		{ app = "Finder", path = false, label = "fallback selection" },
	}) do
		helpers.it("names the " .. case.label .. " timer it could not start", function()
			World.run(function(w)
				w.app_id = case.app
				if not case.path then
					w.finder_path = nil
					w.queue_timer()
				end
				w.queue_timer({ start = "false" })
				w.apps.copy_or_open_path()
				w.run_timers()
				helpers.assert_eq(w.logged("error", "copy_or_open_path " .. case.label .. " timer refused"), 1)
				assert_back(w)
			end)
		end)
	end
end)

helpers.describe("copy handoff: failures, part 3", function()
	helpers.it("restores and logs an error raised while waiting", function()
		manual(function(w)
			w.apps.copy_or_open_path()
			w.txs[1].dispatch("dispatched")
			local hs_timer = hs.timer
			local clock = hs_timer.absoluteTime
			hs_timer.absoluteTime = function() error("clock exploded") end
			w.timers[1]:fire()
			hs_timer.absoluteTime = clock
			helpers.assert_eq(w.logged("error", "copy_or_open_path selection callback failed — "), 2,
				"the raise and the aborted capture are both reported")
			helpers.assert_eq(w.logged("error", "clock exploded"), 2)
			w.txs[1].complete("cancelled")
			helpers.assert_eq(w.board, w.original)
		end)
	end)
end)

local function permits(tx)
	return tx.options.current(), tx.options.cached()
end

helpers.describe("copy handoff: revocation", function()
	helpers.it("lets the transaction type only while its capture is live", function()
		manual(function(w)
			w.apps.copy_or_open_path()
			helpers.assert_eq({ permits(w.txs[1]) }, { true, true })
			w.cancel_async = true
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			helpers.assert_eq({ permits(w.txs[1]) }, { false, false })
			helpers.assert_eq(w.logged("error",
				"apps pause clipboard restore remains pending: copy transaction retirement pending."), 1)
			w.txs[1].complete("cancelled")
			helpers.assert_eq(w.logged("error", "copy transaction failed"), 0)
			helpers.assert_true(w.apps.pause_apps_actions())
			assert_back(w)
		end)
	end)

	helpers.it("revokes the path transaction once the selection is copied", function()
		manual(function(w)
			w.app_id, w.finder_path = "Finder", nil
			w.apps.copy_or_open_path()
			w.txs[1].dispatch("dispatched")
			w.txs[1].complete("complete")
			w.timers[1]:fire()
			helpers.assert_eq(#w.txs, 2)
			helpers.assert_eq({ permits(w.txs[1]) }, { false, false })
			helpers.assert_eq({ permits(w.txs[2]) }, { true, true })
		end)
	end)

	helpers.it("settles a pause at once when the cancel reports synchronously", function()
		manual(function(w)
			w.apps.copy_or_open_path()
			helpers.assert_true(w.apps.pause_apps_actions())
			helpers.assert_eq(w.writes, 1)
			helpers.assert_eq(w.logged("error", ""), 0)
			assert_back(w)
		end)
	end)

	helpers.it("retries a refused restore after a canceled copy only while active", function()
		manual(function(w)
			w.write_modes = { "false", "false" }
			w.apps.copy_or_open_path()
			helpers.assert_eq(w.apps.pause_apps_actions(), false)
			helpers.assert_eq(w.writes, 2)
			helpers.assert_eq(w.logged("error", "could not be armed"), 0)
			helpers.assert_true(w.apps.pause_apps_actions())
			assert_back(w)
		end)
	end)

	for _, moment in ipairs({ "on_begin", "on_read_all" }) do
		helpers.it("types nothing after a pause " .. moment:gsub("_", " "), function()
			manual(function(w)
				w[moment] = function() w[moment] = nil; w.apps.pause_apps_actions() end
				helpers.assert_eq(w.apps.copy_or_open_path(), false)
				helpers.assert_eq(#w.emits, 0)
				helpers.assert_eq(w.board, w.original)
			end)
		end)
	end
end)

helpers.describe("copy handoff: revocation, part 2", function()
	helpers.it("restores the second snapshot, not the generation of the first", function()
		World.run(function(w)
			w.apps.copy_or_open_path()
			w.run_timers()
			helpers.assert_true(w.apps.copy_or_open_path())
			helpers.assert_true(w.apps.pause_apps_actions())
			assert_back(w)
			helpers.assert_eq(w.logged("info", "ownership changed"), 0)
		end)
	end)
end)
