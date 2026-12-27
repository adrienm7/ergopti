--- tests/unit/metrics/engine/keystats/test_keystats_hands_over.lua

--- ==============================================================================
--- MODULE: Keystats Hand-Over (Linux)
--- DESCRIPTION:
--- What a write carries beside the typed text, what the pages read again after
--- it, and what the collector lets go of once it is written: a daemon runs for
--- weeks, so nothing written may stay in memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local APP, OTHER = "editor", "browser"

--- Whether a weak table is empty once memory was collected.
local function freed(weak)
	collectgarbage()
	collectgarbage()
	return next(weak) == nil
end

helpers.describe("keystats hands a write what it holds, and only that", function()
	World.it("with the tap limit of the media keys when there are some", function(w)
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(#w.committed[1].raw.media, 0)
		helpers.assert_nil(w.committed[1].media_threshold_ms)
		w.kl.record_media_press(APP, 164, "1")
		w.kl.flush()
		helpers.assert_eq(#w.committed[2].raw.media, 1)
		helpers.assert_eq(type(w.committed[2].media_threshold_ms), "number")
		w.kl.flush()
		helpers.assert_eq(#w.raw("media"), 1, "a written key is not written again")
	end)

	World.it("counting each switch between two applications", function(w)
		for _ = 1, 2 do
			w.kl.on_app_focus(APP, w.advance(100))
			w.kl.on_app_focus(OTHER, w.advance(100))
		end
		w.kl.on_screen_lock(true, w.advance(100))
		w.kl.flush()
		local found = {}
		for _, args in ipairs(w.upserts("switch_to")) do
			found[args[1].app_from .. ">" .. args[1].app_to] = args[1].count
		end
		helpers.assert_eq(found, { ["editor>browser"] = 2, ["browser>editor"] = 1 }, "a lock is no switch")
	end)

	World.it("with the longest hold and the sum of the new ones", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.kl.record_hold(APP, 30, 100)
		w.kl.record_hold(APP, 30, 400)
		w.kl.flush()
		w.kl.record_hold(APP, 30, 50)
		w.kl.flush()
		w.kl.flush()
		local rows = w.upserts("kc_hold")
		helpers.assert_eq(#rows, 2)
		helpers.assert_eq({ rows[1][1].sum_ms, rows[1][1].count, rows[1][1].max_ms }, { 500, 2, 400 })
		helpers.assert_eq({ rows[2][1].sum_ms, rows[2][1].count, rows[2][1].max_ms }, { 50, 1, 400 })
	end)
end)

helpers.describe("keystats shows what it just wrote", function()
	World.it("even when the store's revision did not move", function(w)
		w.kl.get_dashboard_payload({ include_prefetch = false })
		w.kl.get_today_payload()
		w.kl.get_dashboard_payload({ include_prefetch = false })
		w.kl.get_today_payload()
		helpers.assert_eq({ w.reads.manifest, w.reads.range }, { 1, 1 }, "an unchanged store is read once")
		w.type(APP, "a")
		w.kl.flush()
		w.kl.get_dashboard_payload({ include_prefetch = false })
		w.kl.get_today_payload()
		helpers.assert_eq({ w.reads.manifest, w.reads.range }, { 2, 2 })
	end, { writer = { get_revision = function() return 1 end } })
end)

helpers.describe("keystats shows generated text before it is written", function()
	World.it("whole, when its bytes are not text", function(w)
		w.kl.record_synthetic_output(APP, "\255x", "llm", w.advance(100))
		local today = w.kl.get_today_payload().today[APP]
		helpers.assert_eq(#w.committed, 0)
		local counted = {}
		for _, item in pairs(today.c) do counted[#counted + 1] = { item.c, item.llm } end
		helpers.assert_eq(counted, { { 1, 1 } }, "one piece, typed by the model")
	end)

	World.it("erasing in the hour it was generated", function(w)
		w.kl.record_synthetic_output(APP, "ok", "llm", w.advance(100), 2)
		w.kl.flush()
		local hours = {}
		for _, args in ipairs(w.upserts("hourly")) do hours[#hours + 1] = args[1].hour end
		helpers.assert_eq(hours, { "12" })
	end)
end)

helpers.describe("keystats counts the savings of its hotstrings", function()
	World.it("even when an expansion says no time of its own", function(w)
		for _ = 1, 10 do w.kl.record_hotstring(APP, "brb", "be right back", nil, "autocorrect", 0) end
		w.kl.flush()
		local rows = w.raw("roi")
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(rows[1].meta, { session_fired = 10, session_saved = 100 })
	end)

	World.it("as one row when the expansion ends it and no delimiter is typed again", function(w)
		w.kl.record_hotstring(APP, "hi", "hello\n", 1000, "autocorrect", 0, false, "")
		w.kl.flush()
		helpers.assert_eq(#w.raw("typing"), 1)
	end)
end)

helpers.describe("keystats lets go of what it has written", function()
	World.it("freeing the details of each written key", function(w)
		local Walker = require("metrics.engine.aggregate_walker")
		local walk, details, seen = Walker.walk, setmetatable({}, { __mode = "k" }), 0
		Walker.walk = function(events, ...)
			for _, event in ipairs(events) do
				if type(event[3]) == "table" then details[event[3]], seen = true, seen + 1 end
			end
			return walk(events, ...)
		end
		local ok, failure = pcall(function()
			w.type(APP, "abc")
			w.kl.flush()
		end)
		Walker.walk = walk
		helpers.assert_true(ok, tostring(failure))
		helpers.assert_eq(seen, 3)
		w.kl.flush()
		helpers.assert_true(freed(details), "a written key must not stay in memory")
	end)

	World.it("freeing a category edit the user gave up", function(w)
		local receipts = setmetatable({}, { __mode = "k" })
		receipts[assert(w.kl.capture_app_category_edit())] = true
		helpers.assert_true(freed(receipts), "an abandoned edit must not stay in memory")
	end)
end)
