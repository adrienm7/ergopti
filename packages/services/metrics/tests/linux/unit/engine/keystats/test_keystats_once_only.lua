--- tests/unit/metrics/engine/keystats/test_keystats_once_only.lua

--- ==============================================================================
--- MODULE: Keystats Exact Totals (Linux)
--- DESCRIPTION:
--- Situations in which a count could be written twice, lost or invented: a
--- title left behind, a clock set back, a second read of the same keys, an
--- event without its details and a category file that cannot be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local DAY, NEXT_DAY, APP = "2026-03-10", "2026-03-11", "editor"

local function title_ms(w, text)
	local ms = 0
	for _, args in ipairs(w.upserts("title")) do
		if args[1].title == text then ms = ms + args[1].ms end
	end
	return ms
end

helpers.describe("keystats never credits a window twice", function()
	World.it("forgets the title of the application left, so a return starts none", function(w)
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.kl.on_app_focus(APP, w.now)
		w.kl.on_app_focus("mail", w.advance(2000))
		w.kl.on_app_focus(APP, w.advance(5000))
		w.type(APP, "xy")
		w.kl.set_window_title(APP, "b.lua", w.advance(1000))
		w.kl.flush()
		helpers.assert_eq(title_ms(w, "a.lua"), 2000)
		for _, args in ipairs(w.upserts("title")) do
			helpers.assert_eq(args[1].c, 0, "no key is counted under a window no longer named")
		end
		helpers.assert_eq(#w.raw("windows"), 0)
	end)

	World.it("forgets the title at a report without an application", function(w)
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.kl.set_window_title(nil, "x", w.advance(1000))
		w.kl.set_window_title("", "x", w.advance(1000))
		w.type(APP, "q")
		w.kl.set_window_title(APP, "b.lua", w.advance(1000))
		w.kl.flush()
		helpers.assert_eq(title_ms(w, "a.lua"), 0)
		helpers.assert_eq(#w.raw("windows"), 0)
		helpers.assert_eq(#w.upserts("title"), 0)
	end)

	World.it("forgets the title at an exclusion, so a later change credits nothing", function(w)
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.kl.set_script_paused(true)
		w.kl.set_script_paused(false)
		w.kl.set_window_title(APP, "b.lua", w.advance(60000))
		w.kl.flush()
		helpers.assert_eq(title_ms(w, "a.lua"), 0)
		helpers.assert_eq(#w.raw("windows"), 0)
	end)

	World.it("gives a change at the same instant no duration", function(w)
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.kl.set_window_title(APP, "b.lua", w.now)
		w.kl.on_app_focus(APP, w.now)
		w.kl.on_app_focus("mail", w.now)
		w.kl.flush()
		helpers.assert_eq(w.raw("windows")[1].duration_ms, 0)
		helpers.assert_eq(w.raw("switches")[1].duration_ms, 0)
		helpers.assert_eq(title_ms(w, "a.lua"), 0)
		helpers.assert_nil(w.app_day(APP).app_time_ms)
	end)

	World.it("times a report that carries no instant from the clock", function(w)
		w.kl.set_window_title(APP, "a.lua")
		w.kl.on_app_focus(APP)
		w.advance(1500)
		w.kl.set_window_title(APP, "b.lua")
		w.advance(500)
		w.kl.on_app_focus("mail")
		w.kl.flush()
		helpers.assert_eq(title_ms(w, "a.lua"), 1500)
		helpers.assert_eq(w.raw("windows")[1].duration_ms, 1500)
		helpers.assert_eq(w.app_day(APP).app_time_ms, 2000)
	end)

	World.it("shows the open interval on the application in front only", function(w)
		w.kl.on_app_focus(APP, w.advance(0))
		w.kl.on_app_focus("mail", w.advance(1000))
		w.advance(4000)
		local stats = w.kl.get_app_stats()
		helpers.assert_eq(stats[APP].focus_time_ms, 1000)
		helpers.assert_eq(stats.mail.focus_time_ms, 4000)
	end)
end)

helpers.describe("keystats keeps counting when the clock is set back", function()
	World.it("writes what is typed on a day already closed", function(w)
		w.type(APP, "ab")
		w.kl.record_physical_key(APP, 30, w.advance(10))
		w.kl.record_hold(APP, 30, 100)
		w.kl.set_window_title(APP, "a.lua", w.advance(10))
		w.type(APP, "c")
		w.kl.flush()
		w.kl.set_window_title(APP, "", w.advance(10))
		w.advance(24 * 3600 * 1000)
		w.type(APP, "d")
		w.kl.flush()
		w.kl.flush()
		w.set_wall(World.NOON + 60)
		w.kl.set_window_title(APP, "a.lua", w.advance(0))
		w.type(APP, "ab")
		w.kl.record_physical_key(APP, 30, w.advance(10))
		w.kl.record_hold(APP, 30, 100)
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP, DAY).chars, 5)
		helpers.assert_eq(w.app_day(APP, NEXT_DAY).chars, 1)
		helpers.assert_eq(w.ngrams(APP, "ngram_chars", DAY).a.c, 2)
		local presses, holds, titled = 0, 0, 0
		for _, args in ipairs(w.upserts("scancodes")) do presses = presses + args[3][30] end
		for _, args in ipairs(w.upserts("kc_hold")) do holds = holds + args[1].count end
		for _, args in ipairs(w.upserts("title")) do titled = titled + args[1].c end
		helpers.assert_eq({ presses, holds, titled }, { 2, 2, 3 })
	end)
end)

helpers.describe("keystats live n-grams are exact", function()
	World.it("starts every field of a live row at zero", function(w)
		w.type(APP, "a")
		w.kl.record_physical_key(APP, 30, w.advance(10))
		local slice = w.kl.get_range_payload(nil, nil, nil).today[APP]
		helpers.assert_eq(slice.c.a, { c = 1, t = 0, e = 0, hs = 0, llm = 0, o = 0 })
		helpers.assert_eq(slice.sc_kb["30"], { c = 1, t = 0, e = 0, hs = 0, llm = 0, o = 0 })
	end)

	World.it("adds after a write only the generated share that came after it", function(w)
		for _, source in ipairs({ "llm", "clipboard" }) do
			w.kl.record_synthetic_output(APP, "a", source, w.advance(10))
		end
		w.kl.record_hotstring(APP, "q", "a", w.advance(10), "autocorrect", 0)
		w.kl.flush()
		helpers.assert_nil(w.kl.get_range_payload(nil, nil, nil).today[APP].c.a, "nothing is left to add")
		w.type(APP, "a")
		local row = w.kl.get_range_payload(nil, nil, nil).today[APP].c.a
		helpers.assert_eq(row, { c = 1, t = 0, e = 0, hs = 0, llm = 0, o = 0 })
		w.kl.record_synthetic_output(APP, "a", "llm", w.advance(10))
		w.kl.record_synthetic_output(APP, "a", "clipboard", w.advance(10))
		w.kl.record_hotstring(APP, "q", "a", w.advance(10), "autocorrect", 0)
		row = w.kl.get_range_payload(nil, nil, nil).today[APP].c.a
		helpers.assert_eq(row, { c = 4, t = 0, e = 0, hs = 1, llm = 1, o = 1 })
	end)

	World.it("reads the manifest every time from a store that gives no revision", function(w)
		w.kl.get_dashboard_payload({ include_prefetch = false })
		w.kl.get_dashboard_payload({ include_prefetch = false })
		w.kl.get_today_payload()
		w.kl.get_today_payload()
		helpers.assert_eq(w.reads.manifest, 2)
		helpers.assert_eq(w.reads.range, 2)
	end, { writer = { get_revision = false } })

	World.it("opens the hotstring count on the store, for the asked range", function(w)
		local read = w.kl.open_hotstring_usage("2026-01-01", DAY, { APP })
		helpers.assert_eq({ read[1], read[2], read[3], read[4] }, { w.db_path, "2026-01-01", DAY, { APP } })
	end, { reader = { open_hotstring_usage = function(...) return { ... } end } })

	World.it("says the caches are not purged while the saved Studio read remains", function(w)
		local Snapshot = require("metrics.engine.studio_snapshot")
		local retire = Snapshot.retire
		Snapshot.retire = function() return false end
		local ok, answer = pcall(w.kl.clear_cache)
		Snapshot.retire = retire
		helpers.assert_eq({ ok, answer }, { true, false })
		helpers.assert_eq(w.kl.clear_cache(), true)
	end)
end)

helpers.describe("keystats events without their details", function()
	World.it("records a machine event that carries none", function(w)
		w.kl.record_network_event("vpn_connected")
		w.kl.record_topology_event("window_move")
		w.kl.flush()
		helpers.assert_eq(w.raw("network")[1].meta, {})
		helpers.assert_eq({ w.raw("window_topo")[1].meta, w.raw("window_topo")[1].app }, { {}, "unknown" })
	end)

	World.it("keeps every field of an accepted prediction", function(w)
		w.kl.record_llm_event(APP, "accepted", { all_predictions = { "p", "q" }, prediction = "p" })
		w.kl.flush()
		helpers.assert_eq(w.raw("llm")[1].all_predictions, { "p", "q" })
	end)

	World.it("adds generated text to the live speed, with or without an instant", function(w)
		for _ = 1, 30 do w.kl.on_keydown("a", w.advance(200), APP) end
		local typed = w.kl.get_live_stats(w.now).wpm
		w.kl.record_synthetic_output(APP, string.rep("b", 30), "llm", w.now, 0)
		helpers.assert_true(w.kl.get_live_stats(w.now).wpm > typed)
		w.kl.record_synthetic_output(APP, "c", "llm")
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).llm_triggers, 2)
	end)

	World.it("drops the word being typed when generated text comes, and at an exclusion", function(w)
		local context = { app_id = APP, native_identity = 7, title = "t" }
		local function unknown() return false end
		for _, interrupt in ipairs({
			function() w.kl.record_synthetic_output(APP, "x", "llm", w.advance(10)) end,
			function() w.kl.set_script_paused(true); w.kl.set_script_paused(false) end,
		}) do
			for _ = 1, 5 do
				w.kl.record_roi_text("word", context, unknown)
				interrupt()
				w.kl.record_roi_text(" ", context, unknown)
			end
		end
		w.kl.flush()
		helpers.assert_eq(#w.raw("roi"), 0)
	end)

	World.it("joins two keys across a report of the focused application", function(w)
		w.type(APP, "a")
		w.kl.observe_hold_focus(APP)
		w.kl.on_app_focus(APP, w.advance(10))
		w.type(APP, "b")
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "ab" })
		helpers.assert_eq(w.ngrams(APP, "ngram_bigrams").ab.c, 1)
	end)

	World.it("retires a hold measurement at every exclusion and cancellation", function(w)
		local first = w.kl.hold_accounting_token()
		w.kl.cancel_hold_intervals()
		local second = w.kl.hold_accounting_token()
		helpers.assert_true(second ~= first)
		w.kl.set_script_paused(true)
		helpers.assert_nil(w.kl.hold_accounting_token())
		w.kl.set_script_paused(false)
		helpers.assert_true(w.kl.hold_accounting_token() ~= second)
	end)

	World.it("keeps a hold of no duration and one of the Escape key", function(w)
		w.kl.record_hold(APP, 1, 0)
		w.kl.flush()
		local row = w.upserts("kc_hold")[1][1]
		helpers.assert_eq({ row.keycode, row.count, row.sum_ms, row.max_ms }, { 1, 1, 0, 0 })
	end)
end)

helpers.describe("keystats with a category file it cannot read", function()
	World.it("refuses the edit and the dashboard, and leaves the file as it is", function(w)
		local path = require("metrics.engine.apps.category_file").path()
		local file = assert(io.open(path, "wb"))
		file:write("not a category file")
		file:close()
		local ok, failure = pcall(function()
			helpers.assert_nil(w.kl.capture_app_category_edit())
			helpers.assert_eq(w.kl.set_app_category("editor", "Work", 1), false)
			local payload, reason = w.kl.get_dashboard_payload()
			helpers.assert_nil(payload)
			helpers.assert_eq(reason, "app category file unavailable")
			local read = assert(io.open(path, "rb"))
			helpers.assert_eq(read:read("*a"), "not a category file")
			read:close()
		end)
		os.remove(path)
		if not ok then error(failure, 0) end
	end)

	World.it("spends an edit receipt even on an edit it refuses", function(w)
		local receipt = assert(w.kl.capture_app_category_edit())
		helpers.assert_eq(w.kl.set_app_category("editor", "", 1, receipt), false)
		helpers.assert_eq(w.kl.set_app_category("editor", "Work", 1, receipt), false)
	end)
end)
