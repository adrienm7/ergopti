--- tests/unit/metrics/engine/privacy/test_keystats_generated_output.lua

--- ==============================================================================
--- MODULE: Keystats Generated Output (Linux)
--- DESCRIPTION:
--- Text the driver typed for the user: how much an expansion or a prediction
--- saved, what of it is stored, and what of a private expansion never is.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")
local Json = require("core.text.engine.json")

local DAY, APP = "2026-03-10", "editor"
local BULLET = "\226\128\162"

--- The events of the only typing row.
local function events(w) return Json.decode(w.raw("typing")[1].events_json) end

helpers.describe("keystats measures what an expansion saved", function()
	World.it("counts the produced, typed and net characters by character, not byte", function(w)
		w.kl.record_hotstring(APP, "é★", "éléphant", w.advance(100), "autocorrect")
		w.kl.flush()
		local totals = w.app_day(APP, DAY)
		helpers.assert_eq(totals.hs_chars, 8)
		helpers.assert_eq(totals.hs_input_chars, 2)
		helpers.assert_eq(totals.hs_triggers, 1)
		helpers.assert_eq(totals.chars, 0, "generated text is no typing")
		local row = w.raw("hotstrings")[1]
		helpers.assert_eq({ row.app, row.kind, row.trigger, row.replacement, row.date, row.net_saved_chars },
			{ APP, "fired", "é★", "éléphant", DAY, 6 })
		helpers.assert_eq(row.ts, os.date("!%Y-%m-%d %H:%M:%S", World.NOON))
		helpers.assert_eq(w.kl.get_app_stats()[APP].hs_chars, 8)
	end)

	World.it("erases the trigger by default, and only what the engine says when it says so", function(w)
		w.kl.record_hotstring(APP, "btw", "by", w.advance(100), "autocorrect")
		w.kl.record_hotstring(APP, "omw", "on", w.advance(100), "autocorrect", 1)
		w.kl.record_hotstring(APP, "abc", "de", w.advance(100), "autocorrect", 0)
		w.kl.flush()
		local tokens = w.tokens(w.raw("typing")[1])
		helpers.assert_eq(tokens, "[BS] [BS] [BS] b y [BS] o n d e")
		for _, event in ipairs(events(w)) do
			helpers.assert_eq(event[2], 0, "generated keys take no time")
			helpers.assert_eq(event[3], { s = 1, st = "hotstring" })
		end
		helpers.assert_eq(w.raw("typing")[1].text, "", "generated text is not the typed text")
		local chars = w.ngrams(APP, "ngram_chars")
		helpers.assert_eq({ chars["[BS]"].c, chars["[BS]"].hotstring }, { 4, 4 })
		helpers.assert_eq({ chars.b.c, chars.b.hotstring }, { 1, 1 })
	end)

	World.it("shows the erasures and output in the live n-grams before the write", function(w)
		w.kl.record_hotstring(APP, "ab", "cc", w.advance(100), "autocorrect")
		local slice = w.kl.get_range_payload(nil, nil, nil).today[APP]
		helpers.assert_eq({ slice.c.c.c, slice.c.c.hs }, { 2, 2 })
		helpers.assert_eq({ slice.c["[BS]"].c, slice.c["[BS]"].hs }, { 2, 2 })
	end)

	World.it("replays the delimiter after the replacement without counting it as saved text", function(w)
		w.kl.record_hotstring(APP, "btw", "by the way", w.advance(100), "autocorrect", 4, false, " ")
		w.kl.flush()
		helpers.assert_eq(w.tokens(w.raw("typing")[1]), "[BS] [BS] [BS] [BS] b y   t h e   w a y  ")
		helpers.assert_eq(w.app_day(APP).hs_chars, 10)
		helpers.assert_eq(w.raw("hotstrings")[1].replacement, "by the way")
	end)

	World.it("records an emitted line break as the marker of the Enter key and ends the row", function(w)
		w.kl.record_hotstring(APP, "sig", "a\n", w.advance(100), "personal", 0)
		w.type(APP, "z")
		w.kl.flush()
		helpers.assert_eq(w.tokens(w.raw("typing")[1]), "a [ENTER]")
		helpers.assert_eq(w.texts(), { "", "z" })
	end)

	World.it("keeps an expansion of nothing out of every counter and row", function(w)
		w.kl.record_hotstring(APP, "x", "", w.advance(100), "autocorrect")
		w.kl.record_hotstring(APP, "x", nil, w.advance(100), "autocorrect")
		w.kl.record_hotstring("", "x", "yz", w.advance(100), "autocorrect")
		w.kl.record_hotstring(nil, "x", "yz", w.advance(100), "autocorrect")
		w.kl.flush()
		helpers.assert_eq(#w.raw("hotstrings"), 0)
		helpers.assert_eq(#w.raw("typing"), 0)
		helpers.assert_eq(w.app_day(APP).hs_triggers or 0, 0)
	end)

	World.it("counts an expansion that fired without its trigger text", function(w)
		w.kl.record_hotstring(APP, nil, "abc", w.advance(100), "autocorrect")
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).hs_input_chars, 0)
		helpers.assert_eq(w.app_day(APP).hs_chars, 3)
		helpers.assert_eq(w.tokens(w.raw("typing")[1]), "a b c", "nothing is erased")
		helpers.assert_eq({ w.raw("hotstrings")[1].trigger, w.raw("hotstrings")[1].net_saved_chars }, { "", 3 })
	end)
end)

helpers.describe("keystats measures what an expansion saved (2)", function()
	World.it("stores a private expansion's shape and none of its letters", function(w)
		w.kl.record_hotstring(APP, "ibanq", "FR76 3000 ZX", w.advance(100), "personal", nil, true)
		w.kl.flush()
		local tokens = w.tokens(w.raw("typing")[1])
		helpers.assert_eq(tokens, string.rep("[BS] ", 5) .. string.rep(BULLET, 1) .. string.rep(" " .. BULLET, 11))
		helpers.assert_eq(#w.raw("hotstrings"), 0)
		helpers.assert_eq(w.app_day(APP).hs_chars, 12, "the saving is still counted")
		helpers.assert_eq(w.ngrams(APP, "ngram_chars")[BULLET].c, 12)
		local everything = w.everything()
		for _, secret in ipairs({ "ibanq", "FR76", "3000", "ZX" }) do
			helpers.assert_true(everything:find(secret, 1, true) == nil, secret .. " reached the store")
		end
		local live = Json.encode(w.kl.get_range_payload(nil, nil, nil))
		helpers.assert_true(live:find('"F"', 1, true) == nil, "the live view holds no letter of it")
	end)

	World.it("redacts a private expansion that is not valid text as one placeholder", function(w)
		w.kl.record_hotstring(APP, "k", "sec\255ret", w.advance(100), "personal", 0, true)
		w.kl.flush()
		helpers.assert_eq(w.tokens(w.raw("typing")[1]), BULLET)
		helpers.assert_true(w.everything():find("sec", 1, true) == nil, "the secret reached the store")
		helpers.assert_eq(w.app_day(APP).hs_chars, 7, "bytes are counted when characters cannot be")
	end)
end)

helpers.describe("keystats measures other generated output", function()
	World.it("counts a prediction's characters, trigger and typed context", function(w)
		w.kl.record_synthetic_output(APP, "héllo", "llm", w.advance(100), 2, 7)
		w.kl.record_synthetic_output(APP, "a", "llm", w.advance(100), 0, -3)
		w.kl.record_synthetic_output(APP, "b", "llm", w.advance(100))
		w.kl.flush()
		local totals = w.app_day(APP, DAY)
		helpers.assert_eq(totals.llm_chars, 7)
		helpers.assert_eq(totals.llm_triggers, 3)
		helpers.assert_eq(totals.llm_input_chars, 7)
		helpers.assert_eq(totals.hs_chars, 0)
		helpers.assert_eq(totals.chars, 0)
		helpers.assert_eq(w.tokens(w.raw("typing")[1]), "[BS] [BS] h é l l o a b")
		helpers.assert_eq(events(w)[3][3], { s = 1, st = "llm" })
		helpers.assert_eq(w.kl.get_app_stats()[APP].llm_chars, 7)
		helpers.assert_eq(w.kl.get_app_stats()[APP].llm_triggers, 3)
		helpers.assert_eq(w.kl.get_app_stats()[APP].llm_input_chars, 7)
	end)

	World.it("keeps another source's output out of the prediction counters", function(w)
		w.kl.record_synthetic_output(APP, "abc", "clipboard", w.advance(100), 0, 5)
		w.kl.record_synthetic_output(APP, "d", nil, w.advance(100))
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).llm_chars or 0, 0)
		helpers.assert_eq(w.app_day(APP).llm_triggers or 0, 0)
		helpers.assert_eq(events(w)[1][3], { s = 1, st = "clipboard" })
		helpers.assert_eq(events(w)[4][3], { s = 1, st = "other" })
	end)

	World.it("records nothing for no text or no application", function(w)
		w.kl.record_synthetic_output(APP, "", "llm", w.advance(100))
		w.kl.record_synthetic_output(APP, nil, "llm", w.advance(100))
		w.kl.record_synthetic_output("", "a", "llm", w.advance(100))
		w.kl.record_synthetic_output(nil, "a", "llm", w.advance(100))
		w.kl.flush()
		helpers.assert_eq(#w.raw("typing"), 0)
		helpers.assert_eq(#w.upserts("app_day"), 0)
	end)

	World.it("colors the live readout by the generator, and takes erased text out of it", function(w)
		for _ = 1, 30 do w.kl.on_keydown("a", w.advance(200), APP) end
		local typed = w.kl.get_live_stats(w.now).wpm
		w.kl.record_synthetic_output(APP, "x", "llm", w.now, 30)
		helpers.assert_true(w.kl.get_live_stats(w.now).wpm < typed, "the erased text leaves the speed")
		helpers.assert_eq(w.kl.get_live_stats(w.now).source, "llm")
		w.kl.record_hotstring(APP, "q", "expanded", w.advance(100), "autocorrect", 0)
		local stats = w.kl.get_live_stats(w.now)
		helpers.assert_eq(stats.source, "hotstring")
		helpers.assert_eq(stats.source_variant, "autocorrect")
	end)
end)

helpers.describe("keystats counts suggestions and predictions", function()
	World.it("counts offered suggestions per kind and keeps nothing of them", function(w)
		w.kl.record_suggestion(APP, "hotstring", w.advance(100))
		w.kl.record_suggestion(APP, "llm", w.advance(100))
		w.kl.record_suggestion(APP, "llm")
		w.kl.record_suggestion("", "llm")
		w.kl.record_suggestion(nil, "llm")
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP, DAY).hs_suggested, 1)
		helpers.assert_eq(w.app_day(APP, DAY).llm_suggested, 2)
		helpers.assert_eq(w.kl.get_app_stats()[APP].hs_suggested, 1)
		helpers.assert_eq(w.kl.get_app_stats()[APP].llm_suggested, 2)
		helpers.assert_eq(#w.raw("typing"), 0)
	end)

	World.it("writes each prediction event with the fields of its kind only", function(w)
		w.kl.record_llm_event(APP, "generation", { count = 3, prompt_tokens = 10, completion_tokens = 4,
			total_tokens = 14, est_cost_usd = 0.5, prediction = "not mine" })
		w.kl.record_llm_event(APP, "suggested", { count = 2 })
		w.kl.record_llm_event(APP, "dismissed", { all_predictions = { "x" } })
		w.kl.record_llm_event(APP, "accepted", { prediction = "naïve", all_predictions = { "naïve" },
			chosen_index = 1, deletes = 2, deleted_text = "na" })
		w.kl.flush()
		local rows = w.raw("llm")
		helpers.assert_eq(#rows, 4)
		helpers.assert_eq({ rows[1].kind, rows[1].app, rows[1].date, rows[1].count, rows[1].prompt_tokens,
			rows[1].completion_tokens, rows[1].total_tokens, rows[1].est_cost_usd },
			{ "generation", APP, DAY, 3, 10, 4, 14, 0.5 })
		helpers.assert_nil(rows[1].prediction)
		helpers.assert_eq(rows[2].count, 2)
		helpers.assert_eq(rows[3].all_predictions, { "x" })
		helpers.assert_eq({ rows[4].prediction, rows[4].chosen_index, rows[4].deletes, rows[4].deleted_text,
			rows[4].net_saved_chars }, { "naïve", 1, 2, "na", 3 })
	end)

	World.it("computes the net saving of an accepted prediction only when none is given", function(w)
		w.kl.record_llm_event(APP, "accepted", { prediction = "abcd", net_saved_chars = 9, deletes = 1 })
		w.kl.record_llm_event(APP, "accepted", { prediction = "abcd" })
		w.kl.record_llm_event(APP, "accepted", { prediction = "abcd", deletes = -5 })
		w.kl.record_llm_event(APP, "accepted", {})
		w.kl.record_llm_event(APP, "suggested")
		w.kl.flush()
		local saved = {}
		for index, row in ipairs(w.raw("llm")) do saved[index] = tostring(row.net_saved_chars) end
		helpers.assert_eq(saved, { "9", "4", "4", "nil", "nil" })
	end)

	World.it("drops a prediction event of an unknown kind or of no application", function(w)
		w.kl.record_llm_event(APP, "rejected", { count = 1 })
		w.kl.record_llm_event("", "suggested", { count = 1 })
		w.kl.record_llm_event(nil, "suggested", { count = 1 })
		w.kl.flush()
		helpers.assert_eq(#w.raw("llm"), 0)
	end)
end)

helpers.describe("keystats records the actions that type nothing", function()
	World.it("records a shortcut with its application, without counting characters", function(w)
		w.kl.record_shortcut(APP, "caps_word")
		w.kl.record_shortcut(nil, "wrap_selection")
		w.kl.record_shortcut(APP, "")
		w.kl.record_shortcut(APP, nil)
		w.kl.flush()
		local rows = w.raw("shortcuts")
		helpers.assert_eq(#rows, 2)
		helpers.assert_eq({ rows[1].app, rows[1].key, rows[1].date }, { APP, "caps_word", DAY })
		helpers.assert_eq(rows[2].app, "unknown")
		helpers.assert_eq(#w.upserts("app_day"), 0)
	end)

	World.it("records a copy, its paste and a burst, with no clipboard content", function(w)
		w.kl.record_clipboard_chord("vault-free", "copy", w.advance(100))
		w.kl.record_clipboard_chord(APP, "paste", w.advance(250))
		for _ = 1, 4 do w.kl.record_clipboard_chord(APP, "paste", w.advance(100)) end
		w.kl.flush()
		local rows = w.raw("clipboard")
		helpers.assert_eq({ rows[1].kind, rows[1].app, rows[1].meta.content_type, rows[1].date },
			{ "clipboard_copy", "vault-free", "unknown", DAY })
		helpers.assert_eq({ rows[2].kind, rows[2].meta.copy_lag_ms, rows[2].meta.source_app },
			{ "clipboard_paste", 250, "vault-free" })
		helpers.assert_eq(rows[#rows].kind, "paste_burst")
		helpers.assert_eq(rows[#rows].meta.count, 5)
		helpers.assert_eq(#rows, 7)
	end)

	World.it("never names an application whose copy was refused", function(w)
		for _, refuse in ipairs({
			function() w.kl.record_clipboard_chord("secretapp", "copy", w.advance(10), true) end,
			function() w.kl.record_clipboard_chord("keepassxc", "copy", w.advance(10)) end,
		}) do
			w.kl.record_clipboard_chord("older", "copy", w.advance(10))
			refuse()
			w.kl.record_clipboard_chord(APP, "paste", w.advance(10))
		end
		w.kl.record_clipboard_chord("", "copy", w.advance(10))
		w.kl.flush()
		local pastes = {}
		for _, row in ipairs(w.raw("clipboard")) do
			if row.kind == "clipboard_paste" then pastes[#pastes + 1] = { row.meta.source_app, row.meta.copy_lag_ms } end
		end
		helpers.assert_eq(pastes, { { "", -1 }, { "", -1 } })
		helpers.assert_true(w.everything():find("secretapp", 1, true) == nil)
		helpers.assert_true(w.everything():find("keepassxc", 1, true) == nil)
	end)

	World.it("keeps the last copy when a paste is refused", function(w)
		w.kl.record_clipboard_chord("older", "copy", w.advance(10))
		w.kl.record_clipboard_chord(APP, "paste", w.advance(10), true)
		w.kl.record_clipboard_chord(APP, "paste", w.advance(10))
		w.kl.flush()
		local rows = w.raw("clipboard")
		helpers.assert_eq(#rows, 2)
		helpers.assert_eq(rows[2].meta.source_app, "older")
	end)

	World.it("refuses a chord that is neither copy nor paste, or has no time", function(w)
		helpers.assert_eq(pcall(w.kl.record_clipboard_chord, APP, "cut", 1), false)
		helpers.assert_eq(pcall(w.kl.record_clipboard_chord, APP, "copy"), false)
	end)
end)

helpers.describe("keystats records the actions that type nothing (2)", function()
	World.it("files machine events under the focused application, with their own fields only", function(w)
		w.kl.record_network_event("vpn_connected", { adapter = "wg0", address = "10.0.0.1" })
		w.kl.observe_hold_focus(APP)
		helpers.assert_eq(w.kl.last_app(), APP)
		w.kl.record_network_event("internet_down")
		w.kl.record_topology_event("window_move", { from_x = 1, from_y = 2, to_x = 3, to_y = 4, title = "secret" })
		w.kl.record_topology_event("screen_recording_end", { exe = "obs", pid = 7 })
		w.kl.flush()
		local network = w.raw("network")
		helpers.assert_eq({ network[1].app, network[1].kind, network[1].meta }, { "unknown", "vpn_connected", { adapter = "wg0" } })
		helpers.assert_eq({ network[2].app, network[2].kind, network[2].meta, network[2].date },
			{ APP, "internet_down", {}, DAY })
		helpers.assert_eq(w.raw("window_topo")[1].meta, { from_x = 1, from_y = 2, to_x = 3, to_y = 4 })
		helpers.assert_eq(w.raw("window_topo")[1].app, APP)
		helpers.assert_eq({ w.raw("av")[1].meta, w.raw("av")[1].kind }, { { exe = "obs" }, "screen_recording_end" })
		helpers.assert_eq(pcall(w.kl.record_network_event, "carrier_pigeon"), false)
		helpers.assert_eq(pcall(w.kl.record_topology_event, "carrier_pigeon"), false)
	end)

	World.it("names no application kept out of the metrics in a machine event", function(w)
		w.kl.set_disabled_apps({ "bank" })
		w.kl.observe_hold_focus("bank")
		w.kl.record_network_event("internet_down")
		w.kl.record_topology_event("window_move", {})
		w.kl.flush()
		helpers.assert_eq(#w.raw("network"), 0)
		helpers.assert_eq(#w.raw("window_topo"), 0)
	end)
end)
