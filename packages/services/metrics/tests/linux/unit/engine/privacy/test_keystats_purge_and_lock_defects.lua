--- tests/unit/metrics/engine/privacy/test_keystats_purge_and_lock_defects.lua

--- ==============================================================================
--- MODULE: Keystats Purge and Lock Defects (Linux)
--- DESCRIPTION:
--- Behaviors the collector does not give yet. A purge must forget what was
--- typed before it, the repeated-word and unused-trigger memories included. A
--- window in front at the unlock must keep its title, even when the lock screen
--- was reported as a window of its own meanwhile. A row closed by Enter must
--- stay closed when the write holding its start is handed back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Json = require("core.text.engine.json")

local CONTEXT = { app_id = "editor", native_identity = 7, title = "notes" }
local DAY_MS = 24 * 3600 * 1000

--- Types one whole word as the daemon reports it to the word counter.
local function word(w, text)
	w.kl.record_roi_text(text .. " ", CONTEXT, function() return false end)
end

--- Purges as the dashboard does and checks the purge was answered.
local function purge(w)
	local answered = nil
	assert(w.kl.request_metrics_maintenance("purge", function(success) answered = success end))
	World.await(w, function() return answered ~= nil end)
	helpers.assert_eq(answered, true, "the purge is done")
end

--- Every committed suggestion row of one kind, encoded.
local function roi_rows(w, kind)
	local found = {}
	for _, operation_payload in ipairs(w.committed) do
		for _, row in ipairs(operation_payload.raw.roi or {}) do
			if row.kind == kind then found[#found + 1] = Json.encode(row.meta) end
		end
	end
	return found
end

helpers.describe("keystats forgets at a purge what it remembered of the typed text", function()
	World.it("writes no word counted from typings that were purged (purge-forgets-word-counts)", function(w)
		for _ = 1, 4 do word(w, "zorglub") end
		purge(w)
		word(w, "zorglub")
		w.kl.flush()
		helpers.assert_eq(roi_rows(w, "new_trigger_candidate"), {},
			"one typing since the purge is no repeated word: the four purged ones were still counted")
	end)

	World.it("writes no row queued from purged words while the purge is written (purge-forgets-queued)", function(w)
		for _ = 1, 4 do word(w, "zorglub") end
		w.mode = "hold"
		local answered
		assert(w.kl.request_metrics_maintenance("purge", function(success) answered = success end))
		word(w, "zorglub")
		w.mode = "commit"
		w.operations[#w.operations].mode = "commit"
		w.kl.pump_flush()
		World.await(w, function() return answered ~= nil end)
		helpers.assert_eq(answered, true, "the purge is done")
		w.kl.flush()
		helpers.assert_eq(roi_rows(w, "new_trigger_candidate"), {}, "a row counted from the purged typings is written")
	end)

	World.it("never names later a trigger used only before the purge (purge-forgets-triggers)", function(w)
		w.kl.record_hotstring("editor", "zzsecret", "expanded", w.advance(100), "personal")
		purge(w)
		w.advance(31 * DAY_MS)
		w.kl.flush()
		helpers.assert_eq(roi_rows(w, "trigger_halflife"), {}, "the purged trigger is written again a month later")
	end)
end)

helpers.describe("keystats resumes the window the user returns to after a lock", function()
	World.it("keeps the window title when the lock screen took the front meanwhile (lock-title)", function(w)
		w.kl.set_window_title("editor", "notes.txt", w.advance(0))
		w.kl.on_app_focus("editor", w.now)
		w.kl.on_screen_lock(true, w.advance(1000))
		-- The daemon reports the title, then the focus, for each window it admits.
		w.kl.set_window_title("locker", "Locked", w.advance(10))
		w.kl.on_app_focus("locker", w.now)
		w.kl.set_window_title("editor", "notes.txt", w.advance(60000))
		w.kl.on_app_focus("editor", w.now)
		w.kl.on_screen_lock(false, w.advance(500))
		w.type("editor", "abc")
		w.advance(1000)
		w.kl.flush()
		local keys = 0
		for _, args in ipairs(w.upserts("title")) do
			if args[1].title == "notes.txt" then keys = keys + args[1].c end
		end
		helpers.assert_eq(keys, 3, "the keys typed after the unlock belong to the window in front")
	end)
end)

helpers.describe("keystats keeps a closed row closed", function()
	World.it("starts a new row after an Enter typed while a write was handed back (restore-closed)", function(w)
		w.type("editor", "a")
		w.on_start = function()
			w.on_start = nil
			w.type("editor", "b")
			w.kl.on_keydown("\n", w.advance(100), "editor")
		end
		w.mode = "refuse"
		w.kl.flush()
		w.mode = "commit"
		w.type("editor", "c")
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "ab\n", "c" }, "Enter ends its row")
	end)
end)
