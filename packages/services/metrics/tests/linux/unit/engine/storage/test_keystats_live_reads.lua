--- tests/unit/metrics/engine/storage/test_keystats_live_reads.lua

--- ==============================================================================
--- MODULE: Keystats Live Reads (Linux)
--- DESCRIPTION:
--- What the dashboard is shown between two writes: the rows the database holds
--- plus what was typed since, each counted once, in the day, the application and
--- the range the reader asked for, and said to be partial when the database
--- could not be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local DAY, APP = "2026-03-10", "editor"

--- Persisted n-grams holding one character already typed today.
local function stored_today(app, count)
	local slice = { c = { a = { c = count, t = 0, e = 0, hs = 0, llm = 0, o = 0 } }, sc_kb = {} }
	return { historical = { c = {}, sc_kb = {} }, today = { [app] = slice } }
end

helpers.describe("keystats merges the live counts into the dashboard", function()
	World.it("adds what was typed since the last write to the stored day, once", function(w)
		w.stored_manifest = { [DAY] = { [APP] = { chars = 100, time = 5000, category = "Work" } },
			["2026-03-09"] = { [APP] = { chars = 7 } } }
		w.type(APP, "abc")
		w.kl.record_hotstring(APP, "x", "yz", w.advance(10), "autocorrect", 0)
		for _ = 1, 2 do
			local payload = w.kl.get_dashboard_payload({ include_prefetch = false })
			local entry = payload.metrics_manifest[DAY][APP]
			helpers.assert_eq(entry.chars, 103, "the stored rows are never changed by the merge")
			helpers.assert_eq(entry.time, 5200)
			helpers.assert_eq(entry.hs_chars, 2)
			helpers.assert_eq(entry.hs_triggers, 1)
			helpers.assert_eq(entry.hs_input_chars, 1)
			helpers.assert_eq(entry.category, "Work")
			helpers.assert_eq(payload.metrics_manifest["2026-03-09"][APP].chars, 7)
			helpers.assert_nil(payload.metrics_manifest_incomplete)
			helpers.assert_nil(payload._prefetch_data)
		end
		helpers.assert_eq(w.reads.manifest, 1, "an unchanged store is read once")
	end)

	World.it("shows a new application as Unknown category until the store says otherwise", function(w)
		w.type(APP, "ab")
		local entry = w.kl.get_dashboard_payload({ include_prefetch = false }).metrics_manifest[DAY][APP]
		helpers.assert_eq(entry.category, "Unknown")
		helpers.assert_eq(entry.chars, 2)
		helpers.assert_eq(entry.time, 100)
		helpers.assert_nil(entry.time_ms, "the manifest field is named time")
	end)

	World.it("keeps an application named like a system row apart from it", function(w)
		w.type("_system", "a")
		local day = w.kl.get_dashboard_payload({ include_prefetch = false }).metrics_manifest[DAY]
		helpers.assert_eq(day["~_system"].chars, 1)
		helpers.assert_nil(day["_system"])
	end)

	World.it("adds nothing once the keys are written, and reads the store again", function(w)
		w.type(APP, "ab")
		w.kl.get_dashboard_payload({ include_prefetch = false })
		w.kl.flush()
		w.stored_manifest = { [DAY] = { [APP] = { chars = 2 } } }
		local entry = w.kl.get_dashboard_payload({ include_prefetch = false }).metrics_manifest[DAY][APP]
		helpers.assert_eq(entry.chars, 2, "committed keys are not added a second time")
		helpers.assert_eq(w.reads.manifest, 2, "a write retires the cached manifest")
	end)

	World.it("shows a partial manifest as partial and reads it again", function(w)
		w.read_complete = false
		w.stored_manifest = { [DAY] = { [APP] = { chars = 5 } } }
		w.type(APP, "a")
		local payload = w.kl.get_dashboard_payload({ include_prefetch = false })
		helpers.assert_eq(payload.metrics_manifest_incomplete, true)
		helpers.assert_eq(payload.metrics_manifest[DAY][APP].chars, 6)
		w.kl.get_dashboard_payload({ include_prefetch = false })
		helpers.assert_eq(w.reads.manifest, 2, "a partial read is never cached")
	end)

	World.it("rebuilds the manifest after the reader asks to forget it", function(w)
		w.kl.get_dashboard_payload({ include_prefetch = false })
		helpers.assert_eq(w.kl.forget_manifest(), true)
		w.kl.get_dashboard_payload({ include_prefetch = false })
		helpers.assert_eq(w.reads.manifest, 2)
		helpers.assert_eq(w.kl.clear_cache(), true)
		w.kl.get_dashboard_payload({ include_prefetch = false })
		helpers.assert_eq(w.reads.manifest, 3)
	end)
end)

helpers.describe("keystats merges the live counts into the dashboard (2)", function()
	World.it("sends the n-grams with the manifest unless the page declines them", function(w)
		w.type(APP, "a")
		local payload = w.kl.get_dashboard_payload()
		helpers.assert_eq(payload._prefetch_data.today[APP].c.a.c, 1)
		helpers.assert_eq(payload.driver_meta.os, "linux")
		helpers.assert_eq(payload.driver_meta.heatmap_id, "sc_kb")
		helpers.assert_eq(payload.user_categories, {})
		helpers.assert_eq(payload.app_icons, {})
		helpers.assert_eq(w.reads.range, 1)
		helpers.assert_nil(w.kl.get_dashboard_payload({ include_prefetch = false })._prefetch_data)
		helpers.assert_eq(w.reads.range, 1)
	end)
end)

helpers.describe("keystats layers unwritten n-grams on the asked range", function()
	World.it("counts today's characters per application, with the source of generated ones", function(w)
		w.stored_ngrams = stored_today(APP, 10)
		w.type(APP, "aa")
		w.kl.record_synthetic_output(APP, "a", "llm", w.advance(10))
		w.kl.record_synthetic_output(APP, "a", "clipboard", w.advance(10))
		w.kl.record_hotstring(APP, "q", "a", w.advance(10), "autocorrect", 0)
		w.kl.record_physical_key(APP, 30, w.advance(10))
		w.kl.record_physical_key(APP, 30, w.advance(10))
		for _ = 1, 2 do
			local slice = w.kl.get_range_payload(nil, nil, nil).today[APP]
			helpers.assert_eq(slice.c.a.c, 15)
			helpers.assert_eq(slice.c.a.hs, 1)
			helpers.assert_eq(slice.c.a.llm, 1)
			helpers.assert_eq(slice.c.a.o, 1, "another generated source is counted apart")
			helpers.assert_eq(slice.sc_kb["30"].c, 2)
		end
		w.kl.flush()
		local after = w.kl.get_range_payload(nil, nil, nil).today[APP]
		helpers.assert_eq(after.c.a.c, 10, "written keys come from the store only")
		helpers.assert_nil(after.sc_kb["30"])
	end)

	World.it("adds only what came after the last write", function(w)
		w.type(APP, "a")
		w.kl.record_physical_key(APP, 30, w.advance(10))
		w.kl.flush()
		w.type(APP, "a")
		w.kl.record_hotstring(APP, "q", "a", w.advance(10), "autocorrect", 0)
		local slice = w.kl.get_range_payload(nil, nil, nil).today[APP]
		helpers.assert_eq(slice.c.a.c, 2)
		helpers.assert_eq(slice.c.a.hs, 1)
		helpers.assert_nil(slice.sc_kb["30"])
	end)

	World.it("leaves out an application that was not asked for, but never the unnamed keys", function(w)
		w.type(APP, "a")
		w.type("mail", "b")
		w.type("Unknown", "c")
		local today = w.kl.get_range_payload(nil, nil, { APP }).today
		helpers.assert_eq(today[APP].c.a.c, 1)
		helpers.assert_nil(today.mail)
		helpers.assert_eq(today.Unknown.c.c.c, 1)
		helpers.assert_eq(w.last_range.apps, { APP })
		today = w.kl.get_range_payload(nil, nil, {}).today
		helpers.assert_eq(today.mail.c.b.c, 1, "no selection is every application")
	end)

	World.it("adds today's keys to today only when the range holds today", function(w)
		w.type(APP, "a")
		local past = w.kl.get_range_payload("2026-03-01", "2026-03-09", nil)
		helpers.assert_nil(past.today[APP])
		helpers.assert_nil(past.historical.c.a)
		helpers.assert_eq(w.last_range.start_date, "2026-03-01")
		helpers.assert_eq(w.last_range.end_date, "2026-03-09")
		helpers.assert_eq(w.last_range.today, DAY)
		helpers.assert_eq(w.kl.get_range_payload(DAY, DAY, nil).today[APP].c.a.c, 1)
		helpers.assert_nil(w.kl.get_range_payload("2026-03-11", nil, nil).today[APP])
	end)

	World.it("says a range is partial when the database read was refused", function(w)
		helpers.assert_nil(w.kl.get_range_payload(nil, nil, nil).incomplete)
		w.read_complete = false
		w.type(APP, "a")
		local payload = w.kl.get_range_payload(nil, nil, nil)
		helpers.assert_eq(payload.incomplete, true)
		helpers.assert_eq(payload.today[APP].c.a.c, 1)
	end)
end)

helpers.describe("keystats answers the live refresh of today", function()
	World.it("reads today once per written revision and never counts a key twice", function(w)
		w.stored_ngrams = stored_today(APP, 10)
		w.type(APP, "a")
		for _ = 1, 2 do
			local payload = w.kl.get_today_payload()
			helpers.assert_eq(payload.today[APP].c.a.c, 11)
			helpers.assert_eq(payload.today_date, DAY)
			helpers.assert_nil(payload.incomplete)
		end
		helpers.assert_eq(w.reads.range, 1)
		helpers.assert_eq(w.last_range.start_date, DAY)
		helpers.assert_eq(w.last_range.end_date, DAY)
		helpers.assert_eq(w.last_range.today, DAY)
		w.kl.flush()
		w.stored_ngrams = stored_today(APP, 11)
		helpers.assert_eq(w.kl.get_today_payload().today[APP].c.a.c, 11)
		helpers.assert_eq(w.reads.range, 2)
	end)

	World.it("reads again after another writer moved the revision", function(w)
		w.kl.get_today_payload()
		w.revision = w.revision + 1
		w.kl.get_today_payload()
		helpers.assert_eq(w.reads.range, 2)
	end)

	World.it("reads again on a new day", function(w)
		w.stored_ngrams = stored_today(APP, 10)
		w.kl.get_today_payload()
		w.stored_ngrams = stored_today(APP, 3)
		w.advance(24 * 3600 * 1000)
		local payload = w.kl.get_today_payload()
		helpers.assert_eq(payload.today_date, "2026-03-11")
		helpers.assert_eq(payload.today[APP].c.a.c, 3, "yesterday's rows are not today's")
	end)

	World.it("shows a refused read as partial and tries again", function(w)
		w.read_complete = false
		w.type(APP, "a")
		local payload = w.kl.get_today_payload()
		helpers.assert_eq(payload.incomplete, true)
		helpers.assert_eq(payload.today[APP].c.a.c, 1)
		w.read_complete = true
		w.stored_ngrams = stored_today(APP, 4)
		payload = w.kl.get_today_payload()
		helpers.assert_eq(payload.today[APP].c.a.c, 5)
		helpers.assert_nil(payload.incomplete)
		helpers.assert_eq(w.reads.range, 2)
	end)
end)
