--- tests/unit/metrics/engine/aggregation/test_typing_day_and_context.lua

--- ==============================================================================
--- MODULE: Typing Day, Hour Slot and Open Context
--- DESCRIPTION:
--- Pins which day, hour and application a typed stream is counted under, how a
--- stream left open at a durable boundary is closed, and how a physical press
--- and release reach the heatmap without being joined to logical text.
--- ==============================================================================

local helpers = require("tests.helpers")

local DAY = "2026-11-04"
local SEP = "\1"

--- Runs a body against a fresh, initialized aggregator.
--- @param body function Receives the aggregator, its state and the errors.
local function with_aggregator(body)
	helpers.with_fresh_modules({
		"metrics.engine.aggregator.aggregator", "metrics.engine.aggregator.events",
		"metrics.engine.aggregator.core", "metrics.engine.aggregator.state",
		"metrics.engine.aggregator.physical", "metrics.engine.aggregator.sql",
		"core.logger.engine.logger", "core.timing.engine.timings",
		"metrics.engine.reader.export", "metrics.engine.journal.sqlite_writer",
	}, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["metrics.engine.reader.export"] = { init = function() end,
			get_native_app_category = function() return "Development" end }
		package.loaded["metrics.engine.journal.sqlite_writer"] = { get_db = function() return nil end }
		local aggregator = helpers.load_with_stubs("metrics.engine.aggregator.aggregator")
		aggregator.init({ device_id = "probe" })
		body(aggregator, require("metrics.engine.aggregator.state"))
	end)
end

--- One typed character.
--- @param char string
--- @param delay number Milliseconds since the previous one.
--- @return table event
local function key(char, delay)
	return { char, delay, { kc = 4 } }
end

--- @param map table
--- @return number count
local function size(map)
	local count = 0
	for _ in pairs(map) do count = count + 1 end
	return count
end

--- One physical press.
--- @param keycode number
--- @param extra table|nil Fields replaced.
--- @return table entry
local function press(keycode, extra)
	local entry = { type = "system_event", action = "physical_press", capture = "c1", device = "7",
		keycode = keycode, app = "Editor", timestamp = DAY .. " 09:00:00.000" }
	for name, value in pairs(extra or {}) do entry[name] = value end
	return entry
end

helpers.describe("typed stream: its day, hour and open context", function()
	helpers.it("counts a stream under its own day and five-minute slot", function()
		with_aggregator(function(aggregator, state)
			aggregator.walk_typing({ app = "Editor", timestamp = DAY .. " 09:14:59.000",
				events = { key("a", 0) } })
			helpers.assert_eq(state.agg_batch.hourly[DAY .. SEP .. "Editor" .. SEP .. "09"].c, 1)
			helpers.assert_eq(state.agg_batch.hourly_min5[DAY .. SEP .. "Editor" .. SEP .. "09:10"].c, 1)
			helpers.assert_eq(size(state.agg_batch.hourly), 1)
		end)
	end)

	helpers.it("counts a stream without a timestamp under today's clock slot", function()
		local real_date = os.date
		os.date = function(format)
			local at = { ["%H"] = "17", ["%M"] = "43", ["%Y-%m-%d"] = "2026-12-25" }
			return at[format] or real_date(format)
		end
		local ok, err = pcall(with_aggregator, function(aggregator, state)
			aggregator.walk_typing({ events = { key("a", 0) } })
			helpers.assert_eq(state.agg_batch.hourly["2026-12-25" .. SEP .. "Unknown" .. SEP .. "17"].c, 1)
			helpers.assert_eq(state.agg_batch.hourly_min5["2026-12-25" .. SEP .. "Unknown" .. SEP .. "17:40"].c, 1)
		end)
		os.date = real_date
		assert(ok, err)
	end)

	helpers.it("ignores a stream without an event list", function()
		with_aggregator(function(aggregator, state)
			aggregator.walk_typing({ app = "Editor", timestamp = DAY .. " 09:00:00" })
			helpers.assert_eq(next(state.ngram_ctx or {}), nil)
			helpers.assert_eq(aggregator.has_pending_batch(), false)
		end)
	end)

	helpers.it("settles an open word on the day of its last key, an empty stream changing no day", function()
		with_aggregator(function(aggregator, state)
			aggregator.walk_typing({ app = "Editor", timestamp = DAY .. " 23:59:00.000",
				events = { key("o", 0), key("k", 40) } })
			aggregator.walk_typing({ app = "Editor", timestamp = "2026-11-05 00:00:01.000", events = {} })
			helpers.assert_eq(aggregator.settle_contexts(), true)
			local words = state.agg_batch.ngram.ngram_words
			helpers.assert_eq(words[DAY .. SEP .. "Editor" .. SEP .. "ok"].c, 1)
			helpers.assert_eq(size(words), 1)
			local sessions = state.agg_batch.sessions
			helpers.assert_eq(sessions[DAY .. SEP .. "Editor"].count_total, 1)
			helpers.assert_eq(size(sessions), 1)
		end)
	end)

	helpers.it("refuses a context holding open text but no day, and one that is not a table", function()
		for _, open in ipairs({ { cur_word = "ab" }, { current_burst = {} }, { current_session = {} },
			{ last_was_bs = true }, "damaged" }) do
			with_aggregator(function(aggregator)
				aggregator.set_ngram_ctx({ Editor = open })
				local settled, problem = pcall(aggregator.settle_contexts)
				helpers.assert_eq(settled, false)
				helpers.assert_true(problem:find("context", 1, true) ~= nil)
			end)
		end
		with_aggregator(function(aggregator)
			aggregator.set_ngram_ctx({ Editor = { cur_word = "" }, Other = {} })
			helpers.assert_eq(aggregator.settle_contexts(), true)
			helpers.assert_eq(aggregator.has_pending_batch(), false)
		end)
	end)

	helpers.it("settles before anything was typed", function()
		with_aggregator(function(aggregator)
			helpers.assert_eq(aggregator.settle_contexts(), true)
			helpers.assert_eq(aggregator.has_pending_batch(), false)
		end)
	end)
end)

helpers.describe("physical keys: heatmap, finger streaks and holds", function()
	helpers.it("counts each press and restarts the finger streak on a new capture, device or day", function()
		with_aggregator(function(aggregator, state)
			local function streak()
				return state.agg_batch.ergo[DAY .. SEP .. "Editor"].same_finger_streak_max
			end
			aggregator.walk_system_event(press(4))
			aggregator.walk_system_event(press(4))
			helpers.assert_eq(streak(), 2)
			aggregator.walk_system_event(press(4, { capture = "c2" }))
			aggregator.walk_system_event(press(4, { capture = "c2", device = "8" }))
			aggregator.walk_system_event(press(4, { capture = "c2", device = "8" }))
			helpers.assert_eq(streak(), 2, "each change of ownership restarted the streak")
			aggregator.walk_system_event(press(4, { capture = "c2", device = "8" }))
			helpers.assert_eq(streak(), 3)
			aggregator.walk_system_event(press(4, { capture = "c2", device = "8",
				timestamp = "2026-11-05 00:00:00.000" }))
			helpers.assert_eq(state.agg_batch.ergo["2026-11-05" .. SEP .. "Editor"].same_finger_streak_max, 1)
			local row = state.agg_batch.kc_ngram[DAY .. SEP .. "Editor" .. SEP .. "4"]
			helpers.assert_eq(row.count, 6)
			helpers.assert_eq(row.keycode, 4)
			helpers.assert_eq(row.date, DAY)
			helpers.assert_eq(row.app, "Editor")
		end)
	end)

	helpers.it("refuses a press with no exact ownership instead of counting it", function()
		local broken = {
			{ capture = "" }, { capture = 3 }, { device = "0" }, { device = "07" }, { device = 7 },
			{ keycode = -1 }, { keycode = 1.5 }, { keycode = "4" }, { app = "" }, { app = false },
			{ timestamp = "09:00" }, { timestamp = 5 },
		}
		for _, change in ipairs(broken) do
			with_aggregator(function(aggregator, state)
				helpers.assert_eq(pcall(aggregator.walk_system_event, press(4, change)), false)
				helpers.assert_eq(next(state.agg_batch.kc_ngram), nil, "nothing was counted")
			end)
		end
		with_aggregator(function(aggregator, state)
			aggregator.walk_system_event(press(0))
			helpers.assert_eq(state.agg_batch.kc_ngram[DAY .. SEP .. "Editor" .. SEP .. "0"].count, 1)
		end)
	end)

	helpers.it("files a release under its key and splits taps from holds", function()
		with_aggregator(function(aggregator, state)
			local limit = require("core.timing.engine.timings").ms("keystats", "hold_threshold_ms")
			local function release(hold) return press(4, { action = "physical_release", hold_ms = hold }) end
			aggregator.walk_system_event(release(limit))
			aggregator.walk_system_event(release(limit + 1))
			local row = state.agg_batch.kc_hold[DAY .. SEP .. "Editor" .. SEP .. "4"]
			helpers.assert_eq(row.count, 2)
			helpers.assert_eq(row.tap_count, 1)
			helpers.assert_eq(row.hold_count, 1)
			helpers.assert_eq(row.sum_ms, limit * 2 + 1)
			helpers.assert_eq(row.max_ms, limit + 1)
			helpers.assert_eq(row.date, DAY)
			helpers.assert_eq(row.app, "Editor")
			helpers.assert_eq(row.keycode, 4)
			helpers.assert_eq(state.agg_batch.kc_ngram[DAY .. SEP .. "Editor" .. SEP .. "4"], nil,
				"a release is not a second press")
		end)
	end)
end)
