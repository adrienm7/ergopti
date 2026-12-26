--- tests/unit/metrics/engine/storage/test_keystats_flush_retention.lua

--- ==============================================================================
--- MODULE: Keystats Flush Retention (Linux)
--- DESCRIPTION:
--- What happens to the user's statistics when a write is not acknowledged: the
--- writer takes no flush, refuses the COMMIT, is still running it, or raises.
--- Every row and every count must reach the database exactly once, in the order
--- it happened.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local APP = "editor"

--- One event of every raw family the collector buffers, told apart by `tag`.
local function produce(w, tag)
	w.kl.on_keydown(tag, w.advance(100), APP)
	w.kl.record_hotstring(APP, "t" .. tag, "out" .. tag, w.advance(10), "autocorrect", 0)
	w.kl.record_shortcut(APP, "action_" .. tag)
	w.kl.record_llm_event(APP, "suggested", { count = 1 })
	w.kl.record_network_event("vpn_connected", { adapter = tag })
	w.kl.record_topology_event("window_move", { from_x = 1, to_x = 2 })
	w.kl.record_topology_event("screen_recording_start", { exe = tag })
	w.kl.record_clipboard_chord(APP, "copy", w.advance(10))
	assert(w.kl.record_media_press(APP, 164, "64"))
	w.kl.on_app_focus("mail_" .. tag, w.advance(100))
	w.kl.on_app_focus(APP, w.advance(100))
	w.kl.set_window_title(APP, "first " .. tag, w.advance(100))
	w.kl.set_window_title(APP, "second " .. tag, w.advance(100))
end

--- How many rows of each family the committed flushes hold.
local function counts(w)
	local found = {}
	for _, family in ipairs({ "typing", "hotstrings", "shortcuts", "llm", "network", "window_topo", "av",
		"clipboard", "media", "switches", "windows" }) do
		found[family] = #w.raw(family)
	end
	return found
end

--- The order the two rounds were written in, per family.
local function assert_in_order(w)
	local function field(family, name)
		local values = {}
		for _, row in ipairs(w.raw(family)) do
			local value = row[name]
			if name == "meta" then value = value.adapter or value.exe end
			values[#values + 1] = value
		end
		return values
	end
	helpers.assert_eq(field("hotstrings", "trigger"), { "ta", "tb" })
	helpers.assert_eq(field("shortcuts", "key"), { "action_a", "action_b" })
	helpers.assert_eq(field("network", "meta"), { "a", "b" })
	helpers.assert_eq(field("av", "meta"), { "a", "b" })
	local titles = {}
	for _, row in ipairs(w.raw("windows")) do titles[#titles + 1] = row.next_title end
	helpers.assert_eq(titles[#titles], "second b")
	local previous = {}
	for _, row in ipairs(w.raw("switches")) do previous[#previous + 1] = row.prev_app end
	helpers.assert_eq(previous[#previous], "mail_b", "the newest switch is written last")
end

helpers.describe("keystats keeps what a write did not take", function()
	World.it("keeps every family when the writer takes no flush, and writes each once", function(w)
		w.mode = "refuse"
		produce(w, "a")
		helpers.assert_eq(w.kl.flush(), false)
		helpers.assert_eq(w.kl.has_flush_debt(), false, "nothing was handed over")
		helpers.assert_eq(#w.committed, 0)
		produce(w, "b")
		w.mode = "commit"
		helpers.assert_eq(w.kl.flush(), true)
		local found = counts(w)
		helpers.assert_eq(found.hotstrings, 2)
		helpers.assert_eq(found.shortcuts, 2)
		helpers.assert_eq(found.llm, 2)
		helpers.assert_eq(found.network, 2)
		helpers.assert_eq(found.window_topo, 2)
		helpers.assert_eq(found.av, 2)
		helpers.assert_eq(found.clipboard, 2)
		helpers.assert_eq(found.media, 2)
		assert_in_order(w)
		helpers.assert_eq(w.app_day(APP).hs_triggers, 2, "counts are not doubled by the refused attempt")
		helpers.assert_eq(w.app_day(APP).chars, 2)
		local before = counts(w)
		w.kl.flush()
		helpers.assert_eq(counts(w), before, "nothing is replayed")
	end)

	World.it("keeps the keys typed while the writer was refusing behind the older ones", function(w)
		w.type(APP, "ab")
		w.on_start = function()
			w.on_start = nil
			w.type(APP, "cd")
		end
		w.mode = "refuse"
		helpers.assert_eq(w.kl.flush(), false)
		w.mode = "commit"
		w.kl.flush()
		helpers.assert_eq(table.concat(w.texts()), "abcd")
		helpers.assert_eq(w.app_day(APP).chars, 4)
		local tokens = {}
		for _, row in ipairs(w.raw("typing")) do tokens[#tokens + 1] = w.tokens(row) end
		helpers.assert_eq(table.concat(tokens, " "), "a b c d")
	end)

	World.it("keeps a closed row closed when the writer takes no flush", function(w)
		w.type(APP, "a")
		w.kl.on_keydown("\n", w.advance(100), APP)
		w.on_start = function()
			w.on_start = nil
			w.type(APP, "b")
		end
		w.mode = "refuse"
		w.kl.flush()
		w.mode = "commit"
		w.kl.flush()
		helpers.assert_eq(w.texts(), { "a\n", "b" })
	end)
end)

helpers.describe("keystats keeps what a write did not take (2)", function()
	World.it("keeps a refused COMMIT and writes the same snapshot once on the retry", function(w)
		w.mode = "fail"
		w.type(APP, "abc")
		helpers.assert_eq(w.kl.flush(), false)
		helpers.assert_eq(w.kl.has_flush_debt(), true)
		helpers.assert_eq(w.kl.is_flush_pending(), false, "a known rollback can be read")
		local status = w.kl.get_flush_status()
		helpers.assert_eq(status.committed, false)
		helpers.assert_eq(status.has_debt, true)
		helpers.assert_eq(status.retryable, true)
		helpers.assert_eq(status.read_safe, true)
		helpers.assert_eq(status.error, "disk full")
		helpers.assert_eq(status.phase, "done")
		helpers.assert_eq(status.stopping, false)
		w.type(APP, "d")
		w.mode = "commit"
		helpers.assert_eq(w.kl.flush(), true, "the retry is acknowledged")
		helpers.assert_eq(#w.operations, 1, "the retained operation is the one retried")
		helpers.assert_eq(w.operations[1].retries, 1)
		helpers.assert_eq(w.app_day(APP).chars, 3)
		w.kl.flush()
		helpers.assert_eq(w.app_day(APP).chars, 4)
		helpers.assert_eq(table.concat(w.texts()), "abcd")
		status = w.kl.get_flush_status()
		helpers.assert_eq(status.committed, true)
		helpers.assert_eq(status.has_debt, false)
		helpers.assert_eq(status.phase, "idle")
		helpers.assert_eq(status.pending, false)
		helpers.assert_nil(status.error)
	end)

	World.it("defers every merged read and every store edit while a write is running", function(w)
		w.mode = "hold"
		w.type(APP, "ab")
		helpers.assert_eq(w.kl.flush(), false)
		helpers.assert_eq(w.kl.is_flush_pending(), true)
		helpers.assert_eq(w.kl.get_flush_status().phase, "running")
		for _, read in ipairs({ "get_dashboard_payload", "get_range_payload", "get_today_payload" }) do
			local payload, reason = w.kl[read]()
			helpers.assert_nil(payload, read)
			helpers.assert_eq(reason, "SQLite flush pending", read)
		end
		helpers.assert_eq(w.kl.forget_manifest(), false)
		helpers.assert_eq(w.kl.clear_cache(), false)
		helpers.assert_nil(w.kl.capture_app_category_edit())
		helpers.assert_eq(w.kl.set_app_category("x", "Work"), false)
		helpers.assert_eq(w.kl.migrate_stored_text(), false)
		helpers.assert_nil(w.kl.configuration_snapshot())
		helpers.assert_eq(w.kl.apply_configuration({}), false)
		helpers.assert_eq(w.kl.init({}), false, "no second start over an unacknowledged write")
		helpers.assert_eq(w.kl.pump_flush(), false)
		helpers.assert_eq(w.kl.flush(), false, "a second flush starts no second write")
		helpers.assert_eq(#w.operations, 1)
		w.operations[1].mode = "commit"
		helpers.assert_eq(w.kl.pump_flush(), true)
		helpers.assert_eq(w.kl.has_flush_debt(), false)
		helpers.assert_eq(w.app_day(APP).chars, 2)
	end)
end)

helpers.describe("keystats keeps what a write did not take (3)", function()
	World.it("tells each waiting reader once, when the write settles", function(w)
		local told = {}
		helpers.assert_eq(w.kl.when_flush_settled("not a function"), false)
		helpers.assert_eq(w.kl.when_flush_settled(function(status) told[#told + 1] = status.phase end), true)
		helpers.assert_eq(told, { "idle" }, "an idle store answers at once")
		w.mode = "hold"
		w.type(APP, "a")
		w.kl.flush()
		w.kl.when_flush_settled(function() error("a reader that raises") end)
		w.kl.when_flush_settled(function(status) told[#told + 1] = status.phase end)
		w.kl.pump_flush()
		helpers.assert_eq(#told, 1, "nothing is told while the write runs")
		w.operations[1].mode = "commit"
		w.kl.pump_flush()
		helpers.assert_eq(told, { "idle", "idle" })
		w.kl.pump_flush()
		helpers.assert_eq(#told, 2, "a reader is told once")
	end)

	World.it("keeps everything when the writer raises", function(w)
		w.mode = "raise"
		w.type(APP, "a")
		helpers.assert_eq(w.kl.flush(), false)
		helpers.assert_eq(w.kl.has_flush_debt(), true, "who owns the rows is unknown")
		helpers.assert_eq(w.kl.pump_flush(), false)
		helpers.assert_eq(w.kl._pending_buffer_count_for_test(), 1, "the row is still held")
		helpers.assert_eq(w.kl.get_flush_status().phase, "uncertain")
		helpers.assert_eq(w.kl.get_flush_status().retryable, false)
		w.mode = "commit"
		helpers.assert_eq(w.kl.flush(), false, "an uncertain write is never replayed")
		helpers.assert_eq(#w.committed, 0)
	end)

	World.it("keeps everything in memory while the writer has no transport", function(w)
		w.transport = false
		w.type(APP, "ab")
		helpers.assert_eq(w.kl.flush(), false)
		helpers.assert_eq(w.kl.get_flush_status().committed, false)
		helpers.assert_eq(w.kl._pending_buffer_count_for_test(), 2)
		w.transport = true
		helpers.assert_eq(w.kl.flush(), true)
		helpers.assert_eq(w.texts(), { "ab" })
	end)

	World.it("answers that an empty flush saved everything, without a write", function(w)
		helpers.assert_eq(w.kl.flush(), true)
		helpers.assert_eq(#w.operations, 0)
		helpers.assert_eq(w.kl.get_flush_status().committed, true)
	end)

	World.it("counts the rows a running write holds as still waiting", function(w)
		w.mode = "hold"
		w.type(APP, "ab")
		w.kl.record_hotstring(APP, "x", "y", w.advance(10), "autocorrect", 0)
		local waiting = w.kl._pending_buffer_count_for_test()
		helpers.assert_eq(waiting, 4)
		w.kl.flush()
		helpers.assert_eq(w.kl._pending_buffer_count_for_test(), 4)
		w.operations[1].mode = "commit"
		w.kl.pump_flush()
		helpers.assert_eq(w.kl._pending_buffer_count_for_test(), 0)
	end)
end)

helpers.describe("keystats keeps what a write did not take (4)", function()
	World.it("keeps media keys waiting until a media store is open, then writes each once", function(w)
		w.media_store = false
		helpers.assert_eq(w.kl.record_media_press(APP, 164, "64"), true)
		w.type(APP, "a")
		w.kl.flush()
		helpers.assert_eq(#w.raw("typing"), 1)
		helpers.assert_eq(#w.raw("media"), 0)
		w.kl.flush()
		w.media_store = true
		w.kl.flush()
		helpers.assert_eq(#w.raw("media"), 1)
		w.kl.flush()
		helpers.assert_eq(#w.raw("media"), 1)
	end)
end)

helpers.describe("keystats stops without losing or doubling the last rows", function()
	World.it("writes the open row at the stop and refuses everything afterwards", function(w)
		w.type(APP, "ab")
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(w.texts(), { "ab" })
		helpers.assert_eq(w.app_day(APP).chars, 2)
		local kinds = {}
		for _, row in ipairs(w.raw("sessions")) do kinds[#kinds + 1] = row.kind end
		helpers.assert_eq(kinds, { "session_start", "session_end" })
		w.kl.on_keydown("c", w.advance(100), APP)
		helpers.assert_eq(w.kl.flush(), false)
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(#w.committed, 1)
		helpers.assert_eq(w.kl.forget_manifest(), false)
		helpers.assert_nil(w.kl.configuration_snapshot())
		helpers.assert_eq(w.kl.when_flush_settled(function() end), false)
		helpers.assert_eq(w.kl.init({}), false)
		helpers.assert_eq(w.kl.request_metrics_maintenance("export", function() end), false)
		helpers.assert_eq(w.kl.get_flush_status().stopping, true)
		helpers.assert_eq(w.kl.is_collecting(), false)
	end)

	World.it("answers true at the stop when the last write failed for good", function(w)
		w.mode = "fail"
		w.type(APP, "ab")
		w.kl.flush()
		helpers.assert_eq(w.kl.stop(), true, "no native work is left")
		helpers.assert_eq(#w.committed, 0)
		helpers.assert_eq(w.operations[1].cancelled, true)
		helpers.assert_eq(w.operations[1].retries, 0, "a shutdown does not retry")
	end)

	World.it("waits at the stop for a write still running, then writes what came after it", function(w)
		w.mode = "hold"
		w.type(APP, "ab")
		w.kl.flush()
		w.type(APP, "c")
		helpers.assert_eq(w.kl.stop(), false)
		w.mode = "commit"
		w.operations[1].mode = "commit"
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(table.concat(w.texts()), "abc")
		helpers.assert_eq(w.app_day(APP).chars, 3)
	end)

	World.it("does not stop while a private file is still to be removed", function(w)
		w.private_debt = true
		w.type(APP, "a")
		helpers.assert_eq(w.kl.stop(), false)
		w.private_debt = false
		helpers.assert_eq(w.kl.stop(), true)
		helpers.assert_eq(w.texts(), { "a" })
	end)
end)
