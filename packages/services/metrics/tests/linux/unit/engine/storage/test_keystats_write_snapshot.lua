--- tests/unit/metrics/engine/storage/test_keystats_write_snapshot.lua

--- ==============================================================================
--- MODULE: Keystats Write Snapshot (Linux)
--- DESCRIPTION:
--- What one write is made of: a lone row of each family, deltas that write
--- nothing when nothing changed, a day that ends between two writes, and a
--- preparation that fails without losing the source.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local APP = "editor"

helpers.describe("keystats writes a lone row of any family once", function()
	for family, produce in pairs({
		hotstrings = function(w) w.kl.record_hotstring(APP, "a", "bb", w.advance(10), "autocorrect", 0) end,
		shortcuts = function(w) w.kl.record_shortcut(APP, "caps_word") end,
		llm = function(w) w.kl.record_llm_event(APP, "suggested", { count = 1 }) end,
		clipboard = function(w) w.kl.record_clipboard_chord(APP, "copy", w.advance(10)) end,
		network = function(w) w.kl.record_network_event("internet_down") end,
		window_topo = function(w) w.kl.record_topology_event("window_move") end,
		av = function(w) w.kl.record_topology_event("screen_recording_start") end,
		media = function(w) w.kl.record_media_press(APP, 164, "9") end,
		windows = function(w)
			w.kl.set_window_title(APP, "a", w.advance(0))
			w.kl.set_window_title(APP, "b", w.advance(10))
		end,
	}) do
		World.it("writes one " .. family .. " row, then nothing more", function(w)
			produce(w)
			w.kl.flush()
			helpers.assert_eq(#w.raw(family), 1)
			local writes = #w.operations
			helpers.assert_eq(w.kl.flush(), true)
			helpers.assert_eq(#w.operations, writes, "nothing changed, nothing is written")
		end)
	end

	World.it("starts no write when only old counters are unchanged", function(w)
		w.kl.record_hold(APP, 30, 0)
		w.kl.record_physical_key(APP, 30, w.advance(10))
		w.kl.set_window_title(APP, "t", w.advance(10))
		w.type(APP, "a")
		w.kl.flush()
		local writes = #w.operations
		w.kl.flush()
		helpers.assert_eq(#w.operations, writes)
	end)

	World.it("adds only the new part of a hold and of a title", function(w)
		w.kl.record_hold(APP, 30, 0)
		w.kl.set_window_title(APP, "t", w.advance(10))
		w.kl.flush()
		w.kl.record_hold(APP, 30, 0)
		w.type(APP, "a")
		w.kl.flush()
		for _, args in ipairs(w.upserts("kc_hold")) do
			helpers.assert_eq({ args[1].count, args[1].sum_ms, args[1].max_ms }, { 1, 0, 0 })
		end
		local titles = w.upserts("title")
		helpers.assert_eq(#titles, 1)
		helpers.assert_eq({ titles[1][1].c, titles[1][1].ms }, { 1, 0 })
	end)

	World.it("keeps apart two switches whose names run into each other", function(w)
		for _, app in ipairs({ "ab", "c", "a", "bc" }) do w.kl.on_app_focus(app, w.advance(100)) end
		w.kl.flush()
		local found = {}
		for _, args in ipairs(w.upserts("switch_to")) do
			found[#found + 1] = args[1].app_from .. ">" .. args[1].app_to .. " " .. args[1].count
		end
		table.sort(found)
		helpers.assert_eq(found, { "a>bc 1", "ab>c 1", "c>a 1" })
	end)

	World.it("writes media keys once when a write is refused before their store opens", function(w)
		w.media_store = false
		w.kl.record_media_press(APP, 164, "9")
		w.type(APP, "a")
		w.mode = "refuse"
		w.kl.flush()
		w.mode, w.media_store = "commit", true
		w.kl.flush()
		helpers.assert_eq(#w.raw("media"), 1)
	end)
end)

helpers.describe("keystats writes a lone row of any family once (2)", function()
	World.it("ends yesterday's session at the first write of the new day", function(w)
		w.set_wall(os.time({ year = 2026, month = 3, day = 10, hour = 23, min = 59, sec = 58 }))
		w.type(APP, "abcde")
		w.kl.flush()
		helpers.assert_eq(#w.upserts("session"), 0)
		w.advance(3000)
		w.kl.flush()
		local rows = w.upserts("session")
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(rows[1][1].date, "2026-03-10")
	end)

	for _, step in ipairs({ "walk", "settle" }) do
		World.it("keeps the source when the " .. step .. " of its statistics fails", function(w)
			local Walker = require("metrics.engine.aggregate_walker")
			local original = Walker[step]
			w.type(APP, "abc")
			Walker[step] = function() error("refused") end
			local ok, failure = pcall(function()
				helpers.assert_eq(w.kl.flush(), false)
				helpers.assert_eq(#w.operations, 0)
			end)
			Walker[step] = original
			if not ok then error(failure, 0) end
			helpers.assert_eq(w.kl.flush(), true)
			helpers.assert_eq(w.texts(), { "abc" })
			helpers.assert_eq(w.app_day(APP).chars, 3)
		end)
	end

	World.it("keeps the source when the row after an exclusion cannot be settled", function(w)
		local Walker = require("metrics.engine.aggregate_walker")
		local settle = Walker.settle
		w.type(APP, "ab")
		w.kl.set_script_paused(true)
		w.kl.set_script_paused(false)
		w.type(APP, "cd")
		local calls = 0
		Walker.settle = function(...)
			calls = calls + 1
			if calls == 1 then error("refused") end
			return settle(...)
		end
		local ok, failure = pcall(function() helpers.assert_eq(w.kl.flush(), false) end)
		Walker.settle = settle
		if not ok then error(failure, 0) end
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "ab", "cd" })
	end)

	World.it("keeps the recorded open session when it cannot be credited", function(w)
		local Walker = require("metrics.engine.aggregate_walker")
		local settle = Walker.settle
		Walker.settle = function() error("refused") end
		local ok, failure = pcall(function() helpers.assert_eq(w.kl.flush(), false) end)
		Walker.settle = settle
		if not ok then error(failure, 0) end
		w.kl.flush()
		helpers.assert_eq(#w.upserts("session"), 1)
	end, { open_walk = '[{"date":"2026-03-09","app":"mail","session":[40,60000],"burst":null}]' })
end)
