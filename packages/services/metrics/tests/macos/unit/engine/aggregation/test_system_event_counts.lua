--- tests/unit/metrics/engine/aggregation/test_system_event_counts.lua

--- ==============================================================================
--- MODULE: System Event Counts
--- DESCRIPTION:
--- Pins what each system event of the typing ledger adds to the day's counts:
--- the dashboard reads these totals, so a lost or doubled one is visible.
--- ==============================================================================

local helpers = require("tests.helpers")

local DAY = "2026-11-04"
local SEP = "\1"

--- Runs a body against a fresh aggregator holding the real shared timings.
--- @param body function Receives the aggregator and its batch reader.
local function with_aggregator(body)
	helpers.with_fresh_modules({
		"metrics.engine.aggregator.aggregator", "metrics.engine.aggregator.events",
		"metrics.engine.aggregator.core", "metrics.engine.aggregator.state",
		"metrics.engine.aggregator.physical", "metrics.engine.aggregator.sql",
		"core.logger.engine.logger", "core.timing.engine.timings",
		"metrics.engine.reader.export", "metrics.engine.journal.sqlite_writer",
	}, function()
		local errors = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(_, message) errors[#errors + 1] = message end
		logger.warn = logger.error
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["metrics.engine.reader.export"] = { init = function() end,
			get_native_app_category = function() return "Development" end }
		package.loaded["metrics.engine.journal.sqlite_writer"] = { get_db = function() return nil end }
		local aggregator = helpers.load_with_stubs("metrics.engine.aggregator.aggregator")
		local state = require("metrics.engine.aggregator.state")
		body(aggregator, function() return state.agg_batch end, errors)
	end)
end

--- Walks one system event.
--- @param aggregator table
--- @param fields table Event fields.
local function walk(aggregator, fields)
	fields.type = "system_event"
	fields.timestamp = fields.timestamp or (DAY .. " 10:00:00.000")
	aggregator.walk_system_event(fields)
end

--- Walks one event into a ready aggregator and answers the batch.
--- @param events table Events to walk in order.
--- @return table batch
local function batch_of(events)
	local answer
	with_aggregator(function(aggregator, batch)
		aggregator.init({ device_id = "probe" })
		for _, event in ipairs(events) do walk(aggregator, event) end
		answer = batch()
	end)
	return answer
end

helpers.describe("system events: counted once, under their own day and app", function()
	helpers.it("counts a suggestion increment, defaulting to one and to an unknown app", function()
		local batch = batch_of({
			{ action = "manifest_increment", stat = "hs_suggested", app = "Editor" },
			{ action = "manifest_increment", stat = "hs_suggested", app = "Editor", amount = "3" },
			{ action = "manifest_increment", stat = "llm_suggested", amount = 2 },
			{ action = "manifest_increment", stat = "injected_column", app = "Editor", amount = 9 },
		})
		local editor = batch.app_day[DAY .. SEP .. "Editor"]
		helpers.assert_eq(editor.hs_suggested, 4)
		helpers.assert_eq(editor.llm_suggested, nil)
		helpers.assert_eq(editor.injected_column, nil, "an unknown stat names no column")
		helpers.assert_eq(batch.app_day[DAY .. SEP .. "Unknown"].llm_suggested, 2)
		helpers.assert_eq(batch.app_day[DAY .. SEP .. "Editor"].date, DAY)
	end)

	helpers.it("accumulates the focus-to-first-key latency, a bare event counting zero milliseconds", function()
		local batch = batch_of({
			{ action = "focus_first_key", app = "Editor", latency_ms = "120" },
			{ action = "focus_first_key", app = "Editor" },
			{ action = "focus_first_key", latency_ms = 7 },
		})
		local editor = batch.ergo[DAY .. SEP .. "Editor"]
		helpers.assert_eq(editor.focus_to_first_key_sum_ms, 120)
		helpers.assert_eq(editor.focus_to_first_key_count, 2)
		helpers.assert_eq(batch.ergo[DAY .. SEP .. "Unknown"].focus_to_first_key_sum_ms, 7)
		helpers.assert_eq(batch.ergo[DAY .. SEP .. "Unknown"].focus_to_first_key_count, 1)
	end)

	helpers.it("counts a remapped press on the heatmap, only for a numeric key", function()
		local batch = batch_of({
			{ action = "karabiner_press", app = "Editor", keycode = 36 },
			{ action = "karabiner_press", app = "Editor", keycode = 36 },
			{ action = "karabiner_press", keycode = 51 },
			{ action = "karabiner_press", app = "Editor", keycode = "36" },
		})
		local row = batch.kc_ngram[DAY .. SEP .. "Editor" .. SEP .. "36"]
		helpers.assert_eq(row.count, 2)
		helpers.assert_eq(row.keycode, 36)
		helpers.assert_eq(row.app, "Editor")
		helpers.assert_eq(row.date, DAY)
		helpers.assert_eq(batch.kc_ngram[DAY .. SEP .. "Unknown" .. SEP .. "51"].count, 1)
		local rows = 0
		for _ in pairs(batch.kc_ngram) do rows = rows + 1 end
		helpers.assert_eq(rows, 2, "a textual keycode adds no row")
	end)
end)

helpers.describe("system events: holds, passive time and night wakes", function()
	helpers.it("splits holds into taps and holds at the shared threshold, both edges", function()
		local limit
		with_aggregator(function()
			limit = require("core.timing.engine.timings").ms("keystats", "hold_threshold_ms")
		end)
		local batch = batch_of({
			{ action = "modifier_hold", app = "Editor", keycode = 56, hold_ms = limit },
			{ action = "modifier_hold", app = "Editor", keycode = 56, hold_ms = limit + 1 },
			{ action = "karabiner_release", app = "Editor", keycode = 56 },
			{ action = "karabiner_release", keycode = 57, hold_ms = 5 },
			{ action = "modifier_hold", app = "Editor", keycode = "56", hold_ms = 5 },
			{ action = "space_change", keycode = 56, hold_ms = 5 },
		})
		local row = batch.kc_hold[DAY .. SEP .. "Editor" .. SEP .. "56"]
		helpers.assert_eq(row.count, 3)
		helpers.assert_eq(row.sum_ms, limit * 2 + 1)
		helpers.assert_eq(row.max_ms, limit + 1)
		helpers.assert_eq(row.tap_count, 2)
		helpers.assert_eq(row.hold_count, 1)
		helpers.assert_eq(batch.kc_hold[DAY .. SEP .. "Unknown" .. SEP .. "57"].sum_ms, 5)
		local rows = 0
		for _ in pairs(batch.kc_hold) do rows = rows + 1 end
		helpers.assert_eq(rows, 2)
	end)

	helpers.it("counts network and space changes and every passive interval", function()
		local batch = batch_of({
			{ action = "wifi_change" }, { action = "wifi_change" },
			{ action = "space_change" }, { action = "space_change" }, { action = "space_change" },
			{ action = "passive_period", kind = "sleep", duration_ms = "100" },
			{ action = "passive_period", kind = "lock", duration_ms = 20 },
			{ action = "passive_period", kind = "awake", duration_ms = 3 },
			{ action = "passive_period", kind = "awake_focus", duration_ms = 999 },
			{ action = "passive_period" },
		})
		local row = batch.system_day[DAY]
		helpers.assert_eq(row.date, DAY)
		helpers.assert_eq(row.wifi_changes, 2)
		helpers.assert_eq(row.space_switches, 3)
		helpers.assert_eq(row.passive_count, 5)
		helpers.assert_eq(row.sleep_ms, 100)
		helpers.assert_eq(row.locked_ms, 20)
		helpers.assert_eq(row.awake_ms, 3)
		helpers.assert_eq(row.audio_muted_ms, 0)
		helpers.assert_eq(row.night_wake_count, 0)
	end)

	helpers.it("credits the older unlock and wake edges and counts a night wake", function()
		local batch = batch_of({
			{ action = "unlock", duration_ms = 40 },
			{ action = "unlock" },
			{ action = "wake", duration_ms = 50, timestamp = DAY .. " 03:00:00.000" },
			{ action = "wake", timestamp = DAY .. " 15:00:00.000" },
		})
		local row = batch.system_day[DAY]
		helpers.assert_eq(row.locked_ms, 40)
		helpers.assert_eq(row.sleep_ms, 50)
		helpers.assert_eq(row.night_wake_count, 1)
		helpers.assert_eq(row.passive_count, 0)
	end)
end)

helpers.describe("system events: batch and aggregator lifecycle", function()
	helpers.it("answers a batch holds nothing until an event counts", function()
		with_aggregator(function(aggregator)
			helpers.assert_eq(aggregator.has_pending_batch(), false, "no batch yet")
			aggregator.init({ device_id = "probe" })
			helpers.assert_eq(aggregator.has_pending_batch(), false, "an empty batch")
			walk(aggregator, { action = "wifi_change" })
			helpers.assert_eq(aggregator.has_pending_batch(), true)
			aggregator.reset_batch()
			helpers.assert_eq(aggregator.has_pending_batch(), false)
		end)
	end)

	helpers.it("refuses every walk before init and an init without a device", function()
		with_aggregator(function(aggregator, batch, errors)
			aggregator.walk_system_event({ action = "wifi_change", timestamp = DAY .. " 10:00:00" })
			aggregator.walk_typing({ app = "Editor", events = {} })
			aggregator.walk_app_switch({})
			aggregator.walk_window_switch({})
			helpers.assert_eq(aggregator.settle_contexts(), false)
			helpers.assert_eq(batch(), nil, "nothing was counted")
			helpers.assert_eq(#errors, 5)
			aggregator.init(nil)
			aggregator.init({ device_id = 3 })
			helpers.assert_eq(aggregator.settle_contexts(), false)
			aggregator.init({ device_id = "first" })
			helpers.assert_eq(aggregator.get_device_id(), "first")
			aggregator.init({ device_id = "second" })
			helpers.assert_eq(aggregator.get_device_id(), "first", "a second init changes nothing")
			aggregator.set_device_id("")
			aggregator.set_device_id(4)
			helpers.assert_eq(aggregator.get_device_id(), "first")
			aggregator.set_device_id("third")
			helpers.assert_eq(aggregator.get_device_id(), "third")
		end)
	end)

	helpers.it("keeps the word context table and refuses one that is not a table", function()
		with_aggregator(function(aggregator)
			aggregator.init({ device_id = "probe" })
			local kept = { Editor = {} }
			aggregator.set_ngram_ctx(kept)
			helpers.assert_eq(rawequal(aggregator.get_ngram_ctx(), kept), true)
			aggregator.set_ngram_ctx("damaged")
			helpers.assert_eq(next(aggregator.get_ngram_ctx()), nil)
			aggregator.set_ngram_ctx(kept)
			aggregator.reset_ngram_ctx()
			helpers.assert_eq(next(aggregator.get_ngram_ctx()), nil)
		end)
	end)
end)
