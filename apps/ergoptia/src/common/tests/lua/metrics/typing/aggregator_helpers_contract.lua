--- common/tests/lua/metrics/typing/aggregator_helpers_contract.lua

--- ==============================================================================
--- MODULE: Aggregator Helpers Contract
--- DESCRIPTION:
--- The figures the statistics window shows are built from these rules: which
--- pause thresholds and burst lengths a keystroke falls under, what a finished
--- burst or session adds to a day, what an n-gram counts and when a wake is a
--- night one. Stored rows carry the thresholds, so their values are a contract.
--- ==============================================================================

local M = {}

local Helpers = require("metrics.engine.aggregator.helpers")

--- The thresholds, caps and the keys a same-finger streak counts.
local function constant_cases(helpers)
	helpers.describe("metrics.engine.aggregator.helpers: the stored thresholds", function()
		helpers.it("keeps the pause, burst and cap values stored rows were built with", function()
			helpers.assert_eq(Helpers.UI_PAUSE_BUCKETS_MS, { 1000, 2000, 3000, 5000, 10000, 20000, 30000, 60000 })
			helpers.assert_eq(Helpers.BURST_LENGTH_BUCKETS, { 1, 5, 10, 20, 50, 100, 200, 500 })
			helpers.assert_eq({ Helpers.MIN_BURST_FOR_CPM, Helpers.SESSION_DURATIONS_CAP,
				Helpers.TITLE_CAP_PER_APP_DAY, Helpers.TRIGGER_LOOKBACK_LEN, Helpers.HIST_CAP,
				Helpers.CASCADE_MIN_BS }, { 10, 100, 100, 50, 8, 3 })
		end)

		helpers.it("counts the character keys, never Return, Tab or Space, in a streak", function()
			local counted = {}
			for _, code in ipairs(Helpers.CONTENT_KCS) do counted[#counted + 1] = code end
			table.sort(counted)
			helpers.assert_eq(counted, { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23,
				24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 50 })
		end)
	end)
end

--- Pause buckets, burst length labels and finished bursts and sessions.
local function cursor_cases(helpers)
	local function burst(count, delays)
		return { char_count = count, sum_delays = delays, sum_delays_sq = delays * delays }
	end

	helpers.describe("metrics.engine.aggregator.helpers: pauses, bursts and sessions", function()
		helpers.it("adds a pause to every threshold at least as long", function()
			local map = {}
			Helpers.bucket_add(map, 5000, 2)
			helpers.assert_eq(map, { ["5000"] = 2, ["10000"] = 2, ["20000"] = 2, ["30000"] = 2, ["60000"] = 2 })
			local own = {}
			Helpers.bucket_add(own, 7, 1, { 6, 7, 8 })
			helpers.assert_eq(own, { ["7"] = 1, ["8"] = 1 })
		end)

		helpers.it("labels a burst by the first length that holds it", function()
			for _, case in ipairs({ { 1, "1" }, { 2, "5" }, { 10, "10" }, { 11, "20" }, { 500, "500" }, { 501, "500+" } }) do
				helpers.assert_eq(Helpers.burst_length_bucket(case[1]), case[2], case[1])
			end
			helpers.assert_eq(Helpers.burst_length_bucket(9, { 2, 4 }), "4+")
			helpers.assert_eq(Helpers.burst_length_bucket(9, {}), "500+")
		end)

		helpers.it("adds a finished burst to its day and application", function()
			local batch = Helpers.new_batch()
			Helpers.finalize_burst(batch, "2026-01-02", "kate", burst(10, 3000))
			Helpers.finalize_burst(batch, "2026-01-02", "kate", burst(9, 100))
			local row = batch.bursts["2026-01-02\1kate"]
			helpers.assert_eq(row, { date = "2026-01-02", app = "kate", count_total = 2, max_cpm = 200, max_chars = 10,
				length_buckets = { ["10"] = 2 }, inter_count = 17, inter_sum = 3100, inter_sumsq = 9010000 })
			Helpers.finalize_burst(batch, "2026-01-02", "kate", burst(20, 3000))
			helpers.assert_eq({ row.max_cpm, row.max_chars }, { 400, 20 })
		end)

		helpers.it("gives no speed record to a burst too short or without a delay", function()
			local batch = Helpers.new_batch()
			Helpers.finalize_burst(batch, "d", "a", burst(12, 0))
			Helpers.finalize_burst(batch, "d", "a", burst(3, 10), 4)
			helpers.assert_eq(batch.bursts["d\1a"].max_cpm, 0)
			Helpers.finalize_burst(batch, "d", "a", burst(4, 1000), 4)
			helpers.assert_eq(batch.bursts["d\1a"].max_cpm, 240)
			Helpers.finalize_burst(batch, "d", "a", burst(1, 0))
			helpers.assert_eq(batch.bursts["d\1a"].inter_count, 16)
		end)

		helpers.it("ignores a burst or session that typed nothing", function()
			local batch = Helpers.new_batch()
			for _, cursor in ipairs({ burst(0, 0), burst(-1, 0) }) do
				Helpers.finalize_burst(batch, "d", "a", cursor)
				Helpers.finalize_session(batch, "d", "a", { char_count = cursor.char_count, total_ms = 9 })
			end
			Helpers.finalize_burst(batch, "d", "a", nil)
			Helpers.finalize_session(batch, "d", "a", nil)
			helpers.assert_eq({ batch.bursts, batch.sessions }, { {}, {} })
		end)

		helpers.it("never reports a longest burst or session longer than those recorded", function()
			local batch = Helpers.new_batch()
			Helpers.finalize_burst(batch, "d", "a", burst(0.5, 0))
			Helpers.finalize_session(batch, "d", "a", { char_count = 0.5, total_ms = 9 })
			helpers.assert_eq({ batch.bursts["d\1a"].max_chars, batch.sessions["d\1a"].longest_chars }, { 0.5, 0.5 })
		end)

		helpers.it("keeps the longest session, the total and the capped durations", function()
			local batch = Helpers.new_batch()
			Helpers.finalize_session(batch, "d", "a", { char_count = 1, total_ms = 500 }, 2)
			Helpers.finalize_session(batch, "d", "a", { char_count = 9, total_ms = 200 }, 2)
			Helpers.finalize_session(batch, "d", "a", { char_count = 2, total_ms = 100 }, 2)
			helpers.assert_eq(batch.sessions["d\1a"], { date = "d", app = "a", count_total = 3, longest_ms = 500,
				longest_chars = 9, total_active_ms = 800, durations = { 500, 200 } })
		end)
	end)
end

--- The live character window.
local function window_cases(helpers)
	local Metrics = require("metrics.engine.metrics")
	helpers.describe("metrics.engine.metrics: the character window", function()
		helpers.it("counts no sequence for a length that is not whole", function()
			for _, size in ipairs({ 1.5, 2.5 }) do
				local window, ngrams = {}, {}
				for _, ch in ipairs({ "a", "b", "c" }) do
					Metrics.record_ngram(window, size, ngrams, ch)
				end
				helpers.assert_eq(ngrams, {}, tostring(size))
			end
		end)
	end)
end

--- N-gram rows, app-day counters, night wakes and per-app contexts.
local function row_cases(helpers)
	local function ngram(synth, delay, is_error)
		local batch = Helpers.new_batch()
		Helpers.push_ngram(batch, "ngram_chars", "d", "a", "t", delay or 100, is_error, synth)
		return batch.ngram.ngram_chars["d\1a\1t"]
	end

	helpers.describe("metrics.engine.aggregator.helpers: stored rows", function()
		helpers.it("times a typed token and only counts a generated one", function()
			helpers.assert_eq(ngram("none"), { c = 1, td = 100, cd = 1, e = 0, esrc = {} })
			helpers.assert_eq(ngram(nil), { c = 1, td = 100, cd = 1, e = 0, esrc = {} })
			helpers.assert_eq(ngram("none", 0), { c = 1, td = 0, cd = 0, e = 0, esrc = {} })
			for _, synth in ipairs({ "hotstring", "llm", "autocorrect" }) do
				helpers.assert_eq(ngram(synth), { c = 1, td = 0, cd = 0, e = 0, esrc = { [synth] = 1 } }, synth)
			end
		end)

		helpers.it("counts an error apart, with its source", function()
			helpers.assert_eq(ngram("none", 100, true), { c = 0, td = 0, cd = 0, e = 1, esrc = {} })
			helpers.assert_eq(ngram(nil, 100, true), { c = 0, td = 0, cd = 0, e = 1, esrc = {} })
			helpers.assert_eq(ngram("llm", 100, true), { c = 0, td = 0, cd = 0, e = 1, esrc = { llm = 1 } })
		end)

		helpers.it("adds nothing to a table that does not exist", function()
			local batch = Helpers.new_batch()
			Helpers.push_ngram(batch, "ngram_nothing", "d", "a\1b", "t", 1, false, "none")
			helpers.assert_nil(batch.ngram.ngram_nothing)
		end)

		helpers.it("keeps an application name holding the separator apart, with its parts", function()
			local batch = Helpers.new_batch()
			Helpers.push_ngram(batch, "ngram_chars", "d", "a\1b", "t", 1, false, "none")
			Helpers.push_ngram(batch, "ngram_chars", "d", "a", "b\1t", 1, false, "none")
			local keys = {}
			for key, row in pairs(batch.ngram.ngram_chars) do
				keys[#keys + 1] = key
				if key:sub(1, 1) == "\2" then
					helpers.assert_eq(row.identity, { date = "d", app = "a\1b", token = "t" })
				else
					helpers.assert_nil(row.identity)
				end
			end
			table.sort(keys)
			helpers.assert_eq(keys, { "\0021:d3:a\1bt", "d\1a\1b\1t" })
		end)

		helpers.it("sums a counter per day and application", function()
			local batch = Helpers.new_batch()
			Helpers.bump_app_day(batch, "d", "a", "keys", 2)
			Helpers.bump_app_day(batch, "d", "a", "keys", 3)
			helpers.assert_eq(batch.app_day, { ["d\1a"] = { date = "d", app = "a", keys = 5 } })
		end)
	end)
end

--- Night wakes and per-application contexts.
local function day_cases(helpers)
	helpers.describe("metrics.engine.aggregator.helpers: wakes and contexts", function()
		helpers.it("calls a wake a night one before the hour the night ends", function()
			local five = 5 * 3600 * 1000
			helpers.assert_eq(Helpers.is_night_wake("2026-01-02 04:59:59.999", five), true)
			helpers.assert_eq(Helpers.is_night_wake("2026-01-02 05:00:00", five), false)
			helpers.assert_eq(Helpers.is_night_wake("2026-01-02T01:02:03", (3600 + 120 + 3) * 1000 + 1), true)
			helpers.assert_eq(Helpers.is_night_wake("2026-01-02T01:02:03", (3600 + 120 + 3) * 1000), false)
			for _, unknown in ipairs({ false, 12, "yesterday", "04:00:00" }) do
				helpers.assert_eq(Helpers.is_night_wake(unknown, five), false, tostring(unknown))
			end
			helpers.assert_eq(Helpers.is_night_wake(nil, five), false)
			helpers.assert_eq(Helpers.is_night_wake("2026-01-02 00:00:00", 1), true)
			for _, bad in ipairs({ 0, -1, "1", false }) do
				local ok, why = pcall(Helpers.is_night_wake, "2026-01-02 00:00:00", bad)
				helpers.assert_true(not ok and tostring(why):find("the night end is a positive duration", 1, true) ~= nil,
					tostring(bad) .. " " .. tostring(why))
			end
		end)

		helpers.it("gives each application its own fresh context", function()
			local contexts = {}
			local first = Helpers.get_app_ctx(contexts, "a")
			helpers.assert_eq(first, { cur_word = "", word_err = false, hist = {}, recent_typing = {}, bs_run_len = 0,
				last_was_bs = false, same_finger_run = 0, same_hand_run = 0 })
			helpers.assert_true(rawequal(Helpers.get_app_ctx(contexts, "a"), first))
			helpers.assert_true(not rawequal(Helpers.get_app_ctx(contexts, "b"), first))
			helpers.assert_eq(Helpers.get_app_ctx(nil, "a"), {})
		end)
	end)
end

--- The smallest figures: one of anything still counts.
local function edge_cases(helpers)
	helpers.describe("metrics.engine.aggregator.helpers: the smallest figures", function()
		helpers.it("counts a one-character burst and labels it past a single boundary", function()
			local batch = Helpers.new_batch()
			Helpers.finalize_burst(batch, "d", "a", { char_count = 1, sum_delays = 1, sum_delays_sq = 1 }, 1)
			helpers.assert_eq({ batch.bursts["d\1a"].count_total, batch.bursts["d\1a"].max_cpm }, { 1, 60000 })
			helpers.assert_eq(Helpers.burst_length_bucket(9, { 2 }), "2+")
		end)

		helpers.it("keeps the fastest burst, not the latest", function()
			local batch = Helpers.new_batch()
			for _, delays in ipairs({ 1000, 4000 }) do
				Helpers.finalize_burst(batch, "d", "a", { char_count = 10, sum_delays = delays, sum_delays_sq = 0 })
			end
			helpers.assert_eq(batch.bursts["d\1a"].max_cpm, 600)
		end)

		helpers.it("records no length for a session that lasted no time", function()
			local batch = Helpers.new_batch()
			Helpers.finalize_session(batch, "d", "a", { char_count = 1, total_ms = 0 })
			helpers.assert_eq(batch.sessions["d\1a"].longest_ms, 0)
		end)

		helpers.it("times a one-millisecond key and keeps an application starting with the separator apart", function()
			local batch = Helpers.new_batch()
			Helpers.push_ngram(batch, "ngram_chars", "d", "a", "t", 1, false, "none")
			helpers.assert_eq(batch.ngram.ngram_chars["d\1a\1t"].cd, 1)
			Helpers.push_ngram(batch, "ngram_chars", "d", "\1a", "t", 1, false, "none")
			helpers.assert_eq(batch.ngram.ngram_chars["\0021:d2:\1at"].identity, { date = "d", app = "\1a", token = "t" })
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	constant_cases(helpers)
	cursor_cases(helpers)
	window_cases(helpers)
	row_cases(helpers)
	day_cases(helpers)
	edge_cases(helpers)
end

return M
