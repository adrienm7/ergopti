--- tests/unit/metrics/engine/capture_engine/test_writer_rows_when_refused.lua

--- ==============================================================================
--- MODULE: Public Writer Rows and Refusals
--- DESCRIPTION:
--- Without these, an answer accepted in a password field is stored, a row names
--- an empty application, the characters saved are wrong for a text that is not
--- valid, or a word typed around an expansion is suggested as a new trigger.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local LOG_MANAGER = "metrics.engine.journal.log_manager"

--- Builds every deferred entry at once and keeps it.
local function build_entries_now()
	local entries = {}
	package.loaded[LOG_MANAGER].defer_entry_builder = function(builder)
		entries[#entries + 1] = builder()
		return true
	end
	return entries
end

--- Keeps every error message.
local function record_errors()
	local lines = {}
	package.loaded["core.logger.engine.logger"].error = function(_, message, ...)
		lines[#lines + 1] = string.format(message, ...)
	end
	return lines
end

helpers.describe("writers: rows", function()
	World.it("names the session application whenever the caller names none", function(w)
		local entries = build_entries_now()
		w.state.session_app_name = "Term"
		local e = w.engine
		local writers = {
			function(app) e.log_llm("context", {}, app, nil) end,
			function(app) e.log_llm_failed("context", app, nil) end,
			function(app) e.log_hotstring_suggested(app, "t", "r", "g") end,
			function(app) e.log_hotstring_dismissed(app, "t", "r", "g") end,
			function(app) e.log_llm_suggested(app, 1) end,
			function(app) e.log_llm_dismissed(app, {}) end,
			function(app) e.log_llm_accepted("x", app) end,
		}
		for index, write in ipairs(writers) do
			for _, case in ipairs({ { "", "Term" }, { 7, "Term" }, { "Mail", "Mail" } }) do
				write(case[1])
				local entry = table.remove(#entries > 0 and entries or w.entries)
				helpers.assert_eq(entry.app, case[2], index .. " given " .. tostring(case[1]))
			end
		end
	end)

	World.it("counts the characters saved, a text that is not valid counting none", function(w)
		local entries = build_entries_now()
		local cases = { { "ab", "déjà", 2 }, { "\255", "abc", 3 }, { "ab", "\255", -2 } }
		for index, case in ipairs(cases) do
			w.engine.log_hotstring(case[1], case[2], "g")
			helpers.assert_eq(entries[index].net_saved_chars, case[3], tostring(index))
		end
	end)

	World.it("keeps an accepted answer whole, and an empty one as empty", function(w)
		local entries = build_entries_now()
		w.state.session_app_name = "Term"
		w.engine.log_llm_accepted("déjà", "Mail", { "vu", "déjà" }, 2, 3, "dej")
		w.engine.log_llm_accepted(nil, "Mail")
		w.engine.log_llm_accepted("\255", "Mail", nil, 1, 2)
		helpers.assert_eq(entries[1], { type = "llm_accepted", app = "Mail", prediction = "déjà",
			all_predictions = { "vu", "déjà" }, chosen_index = 2, deletes = 3, deleted_text = "dej",
			net_saved_chars = 1 })
		helpers.assert_eq(entries[2], { type = "llm_accepted", app = "Mail", prediction = "",
			all_predictions = {}, chosen_index = 1, deletes = 0, deleted_text = "", net_saved_chars = 0 })
		helpers.assert_eq(entries[3].net_saved_chars, -2)
	end)

	World.it("closes the typed row before a failed answer and restarts the pause from each row", function(w)
		build_entries_now()
		w.now = 2000000000
		w.type("a")
		w.engine.log_llm_failed("context", "Mail", {})
		helpers.assert_eq(#w.rows, 1)
		for name, write in pairs({
			hotstring = function() w.engine.log_hotstring("t", "r", "g") end,
			generated = function() w.engine.log_llm("context", {}, "Mail", {}) end,
			accepted = function() w.engine.log_llm_accepted("x", "Mail") end,
		}) do
			w.wait(5000)
			write()
			helpers.assert_eq(w.state.last_flush_time, w.now, name)
		end
	end)

	World.it("lends the live index of today, not a copy", function(w)
		helpers.assert_true(rawequal(w.engine.get_ngram_index(), w.state.today_idx))
	end)
end)

helpers.describe("writers: refusals", function()
	World.it("stores no accepted answer nor expansion from a password field", function(w)
		local entries = build_entries_now()
		w.state.is_secure_field = true
		w.engine.log_llm_accepted("secret", "Mail", { "secret" }, 1, 0, "")
		w.engine.log_hotstring("t", "secret", "g")
		helpers.assert_eq(entries, {})
	end)

	World.it("names the row the outbox refused", function(w)
		local errors, log = record_errors(), package.loaded[LOG_MANAGER]
		local entries = build_entries_now()
		local accept, flush = log.defer_entry_builder, log.defer_flush_buffer
		log.defer_flush_buffer = function() return false end
		helpers.assert_eq(w.engine.log_hotstring("t", "r", "g"), false)
		helpers.assert_eq(#entries, 0, "no row before the text typed earlier")
		log.defer_flush_buffer, log.defer_entry_builder = flush, function() return false end
		helpers.assert_eq(w.engine.log_hotstring("t", "r", "g"), false)
		helpers.assert_eq(w.engine.log_llm_accepted("x", "Mail"), false)
		log.defer_entry_builder = accept
		helpers.assert_eq(errors, {
			"log_hotstring(): prior typing was not accepted by the outbox.",
			"log_hotstring(): event was not accepted by the outbox.",
			"log_llm_accepted(): event was not accepted by the outbox.",
		})
	end)
end)

helpers.describe("writers: trigger statistics", function()
	World.it("forgets the word in progress even when the expansion itself is refused", function(w)
		for name, expand in pairs({
			public = function() w.engine.log_hotstring("t", "r", "g") end,
			private = function() w.engine.log_private_hotstring("t", "r") end,
		}) do
			w.state.roi_window_id = 42
			w.type("secr")
			helpers.assert_eq(#w.state.trigger_roi.word, 4)
			w.paused = true
			expand()
			w.paused = false
			helpers.assert_eq(#w.state.trigger_roi.word, 0, name)
		end
	end)

	World.it("stores the savings of every tenth expansion at once, under the front application", function(w)
		for index, app in ipairs({ "Editor", false }) do
			for _, expand in ipairs({
				function() return w.engine.log_hotstring("t", "long", "g") end,
				function() return w.engine.log_private_hotstring("t", "long") end,
			}) do
				local entries = build_entries_now()
				w.state.active_app_name = app or nil
				w.state.session_app_name = app or "Unknown"
				for _ = 1, 10 do helpers.assert_eq(expand(), true) end
				local last = entries[#entries]
				helpers.assert_eq({ last.type, last.app }, { "roi_snapshot", app or "Unknown" }, tostring(index))
			end
		end
	end)
end)

helpers.describe("writers: end of a run", function()
	World.it("stores the savings so far under the front application, or under none", function(w)
		for run, app in ipairs({ "Editor", false }) do
			local entries = build_entries_now()
			w.state.active_app_name = app or nil
			w.engine.log_hotstring("t", "long", "g")
			helpers.assert_eq(w.engine.stop(), true)
			helpers.assert_eq({ entries[2].type, entries[2].app, entries[2].session_fired },
				{ "roi_snapshot", app or "Unknown", run }, "the totals go on from run to run")
			w.engine.stop()
			helpers.assert_eq(#entries, 2, "one final row")
			w.engine.start({ is_paused = function() return w.paused end })
			w.state.is_secure_field = false
		end
	end)

	World.it("drops the word in progress and the color of the last expansion", function(w)
		w.state.roi_window_id = 42
		w.type("secr")
		w.engine.notify_synthetic("abc", "hotstring", 0)
		w.type("secr")
		helpers.assert_eq({ #w.state.trigger_roi.word, #w.engine.get_live_stats().source_holds }, { 4, 1 })
		w.paused = true
		w.engine.stop()
		helpers.assert_eq({ #w.state.trigger_roi.word, #w.engine.get_live_stats().source_holds }, { 0, 0 })
	end)
end)

helpers.describe("live speed: limits", function()
	World.it("measures from the first key still in the window, for both speeds", function(w)
		local Metrics = require("metrics.engine.metrics")
		local Timings = require("core.timing.engine.timings")
		local window = Timings.ms("keystats", "wpm_window_ms")
		w.now = 2000000000
		w.type("a")
		local stats = w.engine.get_live_stats()
		helpers.assert_eq({ stats.wpm, stats.wpm_physical }, { 0, 0 }, "one key gives no speed")
		w.wait(window - 1000)
		w.type("b")
		w.wait(1000)
		stats = w.engine.get_live_stats()
		local expected = math.floor(Metrics.compute_wpm_from_events(2, window) + 0.5)
		helpers.assert_true(expected > 0)
		helpers.assert_eq({ stats.wpm, stats.wpm_physical }, { expected, expected }, "a key as old as the window")
		w.wait(1)
		stats = w.engine.get_live_stats()
		helpers.assert_eq({ stats.wpm, stats.wpm_physical }, { 0, 0 }, "one millisecond older")
	end)

	World.it("sleeps right after the idle limit on a Mac that has run for weeks", function(w)
		local idle = require("core.timing.engine.timings").ms("keystats", "wpm_idle_reset_ms")
		w.now = 2000000000
		for _ = 1, 3 do w.wait(100); w.type("a") end
		w.wait(idle + 1)
		helpers.assert_eq(w.engine.get_live_stats().wpm, 0)
	end)
end)
