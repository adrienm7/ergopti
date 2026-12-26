--- tests/unit/metrics/engine/storage/test_keystats_reports.lua

--- ==============================================================================
--- MODULE: Keystats Reports (Linux)
--- DESCRIPTION:
--- What the collector says when statistics are not being saved, once and not at
--- every tick, what it answers of its state around a stop, and the last counts
--- a write or a stop must neither lose nor add.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Home = require("tests.support.metrics.home_fixture")

local APP, DAY = "editor", "2026-03-10"

local NO_SQLITE = { writer = { open_db = function() return false, "sqlite_unavailable" end,
	is_available = function() return false end } }

--- Runs a body and counts the errors and warnings the collector's log received.
local function logged(body)
	local Logger = require("core.logger.engine.shim")
	local seen, error_of, warn_of = { error = 0, warn = 0 }, Logger.error, Logger.warn
	for level, previous in pairs({ error = error_of, warn = warn_of }) do
		Logger[level] = function(tag, ...)
			if tag == "metrics.engine.keystats" then seen[level] = seen[level] + 1 end
			return previous(tag, ...)
		end
	end
	local ok, failure = pcall(body, seen)
	Logger.error, Logger.warn = error_of, warn_of
	if not ok then error(failure, 0) end
end

local function summary_path() return Home.path("logs/keystrokes_" .. os.date("%Y-%m-%d") .. ".json") end

helpers.describe("keystats says once that statistics are not saved", function()
	World.it("reports a failed write once, and a running one not at all", function(w)
		logged(function(seen)
			w.mode = "hold"
			w.type(APP, "a")
			w.kl.flush()
			w.kl.pump_flush()
			helpers.assert_eq(seen.error, 0, "a write still running is no failure")
			w.operations[1].mode = "fail"
			w.kl.pump_flush()
			w.kl.pump_flush()
			helpers.assert_eq(seen.error, 1)
		end)
	end)

	World.it("warns once that nothing can be written", function(w)
		logged(function(seen)
			w.transport = false
			w.type(APP, "a")
			for _ = 1, 3 do w.kl.flush() end
			helpers.assert_eq(seen.warn, 1)
		end)
	end)

	World.it("warns once that media keys are waiting for their store", function(w)
		logged(function(seen)
			w.media_store = false
			w.kl.record_media_press(APP, 164, "9")
			for _ = 1, 3 do
				w.type(APP, "a")
				w.kl.flush()
			end
			helpers.assert_eq(seen.warn, 1)
		end)
	end)

	World.it("reports at the stop that only the summary was saved", function(w)
		w.type(APP, "a")
		os.remove(summary_path())
		logged(function(seen)
			w.kl.stop()
			helpers.assert_eq(seen.error, 1, "the history is not saved")
		end)
	end, NO_SQLITE)

	World.it("reports at the stop that not even the summary could be saved", function(w)
		w.type("bad\255app", "a")
		logged(function(seen)
			w.kl.stop()
			helpers.assert_eq(seen.error, 3, "the encoding, the summary and the history")
		end)
	end, NO_SQLITE)

	World.it("says the media catalogue is refused once, and counts no media key", function(w)
		local FileSystem = require("core.fs.adapters.file_system")
		local read = FileSystem.read_with_status
		FileSystem.read_with_status = function() return nil, "error" end
		local ok, failure = pcall(logged, function(seen)
			helpers.assert_eq(w.kl.load_media_policy(), false)
			helpers.assert_eq(w.kl.record_media_press(APP, 164, "9"), false)
			helpers.assert_nil(w.kl.media_id(164))
			helpers.assert_eq(seen.error, 1)
		end)
		FileSystem.read_with_status = read
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("keystats answers its state exactly", function()
	World.it("calls the last write not committed once a later one was not", function(w)
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(w.kl.pump_flush(), true, "nothing is owed")
		w.mode = "refuse"
		w.type(APP, "b")
		w.kl.flush()
		helpers.assert_eq(w.kl.get_flush_status().committed, false)
		w.mode = "commit"
		w.kl.flush()
		require("metrics.engine.journal.sqlite_writer").is_available = function() return false end
		w.type(APP, "c")
		w.kl.flush()
		helpers.assert_eq(w.kl.get_flush_status().committed, false, "without a database nothing is committed")
	end)

	World.it("moves the write number on at the stop", function(w)
		local before = w.kl.get_flush_status().generation
		w.kl.stop()
		helpers.assert_true(w.kl.get_flush_status().generation > before)
	end)

	World.it("counts every row still waiting, queued or held by a write", function(w)
		w.type(APP, "a")
		w.kl.record_hotstring(APP, "q", "r", w.advance(10), "autocorrect", 0)
		w.kl.record_shortcut(APP, "caps_word")
		w.kl.record_llm_event(APP, "suggested", { count = 1 })
		w.kl.record_network_event("internet_down")
		w.kl.record_clipboard_chord(APP, "copy", w.advance(10))
		w.kl.record_topology_event("window_move")
		w.kl.record_topology_event("screen_recording_start")
		w.kl.record_hotstring(APP, "a", "bb", w.advance(31 * 24 * 3600 * 1000), "autocorrect", 0)
		w.kl.on_app_focus(APP, w.advance(10))
		w.kl.on_app_focus("mail", w.advance(10))
		w.kl.set_window_title("mail", "one", w.advance(10))
		w.kl.set_window_title("mail", "two", w.advance(10))
		for _ = 1, 5 do
			w.kl.record_roi_text("word ", { app_id = APP, native_identity = 1, title = "t" }, function() return false end)
		end
		local waiting = w.kl._pending_buffer_count_for_test()
		-- 4 typed and generated, 2 expansions, 1 shortcut, 1 prediction, 1 network,
		-- 1 copy, 2 window and capture, 1 switch, 1 title change.
		helpers.assert_eq(waiting, 15, "and one repeated word")
		w.mode = "hold"
		w.kl.flush()
		-- The write queues one unused-expansion row of its own.
		helpers.assert_eq(w.kl._pending_buffer_count_for_test(), 4 + 2 + 1 + 1 + 1 + 1 + 2,
			"the running write's typed, expansion, shortcut, prediction, switch, title and suggestion rows")
	end)
end)

helpers.describe("keystats stops without adding what was not to be recorded", function()
	World.it("writes no session end when recording is off at the stop", function(w)
		w.type(APP, "a")
		w.kl.set_script_paused(true)
		w.kl.stop()
		local kinds = {}
		for _, row in ipairs(w.raw("sessions")) do kinds[#kinds + 1] = row.kind end
		helpers.assert_eq(kinds, { "session_start" })
	end)

	World.it("does not try again a final write the writer did not take", function(w)
		w.type(APP, "a")
		w.mode = "refuse"
		helpers.assert_eq(w.kl.stop(), true)
		w.mode = "commit"
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(#w.committed, 0)
	end)
end)

helpers.describe("keystats loses nothing at the edges of a write", function()
	World.it("counts a sequence that spans two writes", function(w)
		w.type(APP, "a")
		w.kl.flush()
		w.type(APP, "b")
		w.kl.flush()
		helpers.assert_eq(w.ngrams(APP, "ngram_bigrams").ab.c, 1)
	end)

	World.it("credits the session typed before an exclusion met between two writes", function(w)
		w.type(APP, "abcde")
		w.kl.flush()
		w.kl.set_script_paused(true)
		w.kl.set_script_paused(false)
		w.type(APP, "f")
		w.kl.flush()
		helpers.assert_eq(#w.upserts("session"), 1)
	end)

	World.it("adds no click to a restored row that had none", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.type(APP, "a")
		w.on_start = function()
			w.on_start = nil
			w.kl.record_pointer("press", 272, 1, "mouse")
		end
		w.mode = "refuse"
		w.kl.flush()
		w.mode = "commit"
		w.kl.flush()
		local row = w.raw("typing")[1]
		helpers.assert_eq({ row.mouse_clicks, row.mouse_scrolls, row.mouse_distance_px }, { 1, 0, 0 })
	end)

	World.it("retires a closed day when there is nothing left to write", function(w)
		w.kl.record_suggestion(APP, "llm", w.advance(10))
		w.kl.flush()
		w.advance(24 * 3600 * 1000)
		local writes = #w.operations
		w.kl.flush()
		helpers.assert_eq(#w.operations, writes)
		helpers.assert_nil(w.kl.get_dashboard_payload({ include_prefetch = false }).metrics_manifest[DAY])
	end)

	World.it("writes a title held for a single millisecond", function(w)
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.kl.set_window_title(APP, "b.lua", w.advance(1))
		w.kl.flush()
		local row = w.upserts("title")[1][1]
		helpers.assert_eq({ row.title, row.ms, row.c }, { "a.lua", 1, 0 })
	end)

	World.it("credits the good records beside one whose figures are zero", function(w)
		w.kl.flush()
		local apps = {}
		for _, args in ipairs(w.upserts("session")) do apps[#apps + 1] = args[1].app end
		helpers.assert_eq(apps, { "mail" })
	end, { open_walk = '[{"date":"2026-03-09","app":"mail","session":[40,60000],"burst":null},'
		.. '{"date":"2026-03-09","app":"zero","session":[0,0],"burst":[0,0,0,0]}]' })
end)
