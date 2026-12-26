--- _shared/tests/lua/metrics/typing/walker_correction_contract.lua

--- ==============================================================================
--- MODULE: Keystats Walker Corrections Contract
--- DESCRIPTION:
--- What a backspace, typed or generated, adds and takes back; what is credited
--- once a context has ended; and the time spent in applications and windows.
--- ==============================================================================

local M = {}

local World = require("tests.lua.metrics.typing.walker_world")

-- Set by register().
local helpers

local BS = "[BS]"
local ERRORS = { date = World.DATE, app = World.APP, bs_total = 0, cascade_count = 0, cascade_max_len = 0,
	recovery_sum_ms = 0, recovery_count = 0 }

--- The errors row with the fields a case changes.
local function errors_row(fields)
	local row = {}
	for name, value in pairs(ERRORS) do row[name] = fields[name] or value end
	return row
end

local function manual_cases()
	helpers.it("(metrics-walker) flags what a backspace erased and records the correction", function()
		local world = World.new()
		world.walk(World.typed("abc"))
		world.walk({ { BS, 200 } })
		for family, token in pairs({ ngram_chars = "c", ngram_bigrams = "bc", ngram_trigrams = "abc" }) do
			helpers.assert_eq(world.gram(family, token), { c = 1, td = 100, cd = 1, e = 1, esrc = {} }, family)
		end
		helpers.assert_eq(world.gram("ngram_chars", "b").e, 0)
		helpers.assert_eq(world.gram("ngram_chars", BS), { c = 1, td = 200, cd = 1, e = 0, esrc = {} })
		helpers.assert_eq(world.gram("ngram_bigrams", "c" .. BS), { c = 1, td = 200, cd = 1, e = 0, esrc = {} })
		helpers.assert_eq(world.gram("ngram_trigrams", "bc" .. BS), { c = 1, td = 200, cd = 1, e = 0, esrc = {} })
		helpers.assert_eq(world.tokens("ngram_quadgrams"), {})
		helpers.assert_eq({ world.ctx.cur_word, world.ctx.word_err, world.ctx.p1, world.ctx.p2 }, { "ab", true, BS, "c" })
		helpers.assert_eq(world.row("errors"), errors_row({ bs_total = 1 }))
		helpers.assert_eq(world.row("hourly", "14"), { date = World.DATE, app = World.APP, hour = "14", c = 3, e = 1, em = 1,
			es = 0, e_buckets = { ["1000"] = 1, ["2000"] = 1, ["3000"] = 1, ["5000"] = 1, ["10000"] = 1, ["20000"] = 1,
				["30000"] = 1, ["60000"] = 1 } })
		helpers.assert_eq(world.row("hourly_min5", "14:25").e, 1)
		helpers.assert_eq(world.row("hourly_min5", "14:25").e_buckets["1000"], 1)
		local day = world.day()
		helpers.assert_eq({ day.chars, day.time_ms, #world.ctx.recent_typing }, { 4, 500, 2 })
	end)

	helpers.it("(metrics-walker) splits the delay of a backspace like any keystroke's", function()
		local world = World.new()
		world.walk({ { BS, 300 }, { BS, 301 } })
		local day = world.day()
		helpers.assert_eq({ day.time_ms, day.think_time_ms, day.pauses }, { 300, 301, 1 })
		helpers.assert_eq(world.gram("ngram_chars", BS).c, 2)
	end)

	helpers.it("(metrics-walker) erasing a correction flags nothing", function()
		local world = World.new()
		world.walk({ { "a", 100 }, { BS, 100 }, { BS, 100 } })
		helpers.assert_eq(world.gram("ngram_chars", "a").e, 1)
		helpers.assert_eq(world.gram("ngram_chars", BS).e, 0)
		helpers.assert_eq(world.gram("ngram_bigrams", "a" .. BS).e, 0)
	end)

	helpers.it("(metrics-walker) keeps the newest eight keystrokes a correction could erase", function()
		local world = World.new()
		world.walk(World.typed("abcdefghij"))
		local kept = {}
		for index, entry in ipairs(world.ctx.hist) do kept[index] = entry.c end
		helpers.assert_eq(table.concat(kept), "cdefghij")
	end)

	helpers.it("(metrics-walker) takes the newest history entry, a correction before it included", function()
		local world = World.new()
		world.walk({ { "a", 100 }, { "b", 100 }, { BS, 100 }, { BS, 100 } })
		helpers.assert_eq({ world.gram("ngram_chars", "b").e, world.gram("ngram_chars", "a").e }, { 1, 0 })
		helpers.assert_eq({ #world.ctx.hist, world.ctx.hist[2].c }, { 2, BS })
	end)
end

local function correction_word_cases()
	helpers.it("(metrics-walker) erases nothing typed before a long pause", function()
		local world = World.new()
		world.walk(World.typed("ab"))
		world.walk({ { BS, 1000 } })
		helpers.assert_eq({ world.gram("ngram_chars", "b").e, world.ctx.cur_word }, { 0, "" })
		helpers.assert_eq(world.tokens("ngram_bigrams"), { "ab" })
	end)

	helpers.it("(metrics-walker) keeps the admitted text when the key removed nothing recorded", function()
		for _, erase in ipairs({ 0, false }) do
			local world = World.new()
			world.walk(World.typed("ab"))
			world.walk({ { BS, 100, { erase = erase } } })
			helpers.assert_eq({ world.gram("ngram_chars", "b").e, world.ctx.cur_word, world.ctx.word_err }, { 0, "ab", false })
			helpers.assert_eq({ #world.ctx.recent_typing, #world.ctx.hist }, { 2, 2 })
			helpers.assert_eq(world.row("errors").bs_total, 1)
			helpers.assert_eq(world.gram("ngram_chars", BS).c, 1)
		end
	end)

	helpers.it("(metrics-walker) marks the word it corrected", function()
		local world = World.new()
		world.walk({ { "a", 100 }, { "x", 100 }, { BS, 100 }, { "b", 100 }, { " ", 100 }, { "c", 100 }, { " ", 100 } })
		helpers.assert_eq(world.gram("ngram_words", "ab"), { c = 0, td = 0, cd = 0, e = 1, esrc = {} })
		helpers.assert_eq(world.gram("ngram_words", "c"), { c = 1, td = 0, cd = 0, e = 0, esrc = {} })
		helpers.assert_eq(world.gram("ngram_word_bigrams", "ab c"), { c = 1, td = 0, cd = 0, e = 0, esrc = {} })
	end)

	helpers.it("(metrics-walker) counts a run of three backspaces as one cascade and the time to recover", function()
		local world = World.new()
		world.walk({ { BS, 100 }, { BS, 100 }, { "a", 1000 }, { BS, 100 }, { BS, 100 }, { BS, 100 }, { BS, 100 }, { "b", 400 },
			{ BS, 100 }, { BS, 100 }, { BS, 100 }, { "c", 100 } })
		world.walk({ { BS, 100 }, { "d", 1001 } })
		helpers.assert_eq(world.row("errors"), errors_row({ bs_total = 10, cascade_count = 2, cascade_max_len = 4,
			recovery_sum_ms = 1500, recovery_count = 3 }))
		helpers.assert_eq({ world.ctx.bs_run_len, world.ctx.last_was_bs }, { 0, false })
	end)

	helpers.it("(metrics-walker) breaks the finger runs on a backspace and forgets the repeated key", function()
		local world = World.new()
		world.walk({ { "a", 40, { f = "l_idx" } }, { BS, 40 }, { "a", 40, { f = "l_idx" } } })
		helpers.assert_eq({ world.ctx.same_finger_run, world.row("ergo").auto_repeat_count }, { 1, 0 })
		helpers.assert_eq(world.row("ergo").same_finger_streak_max, 1)
	end)
end

--- The input pause rows a generated correction filled.
local function input_rows(world, prefix)
	local out = {}
	for _, row in pairs(world.batch.app_buckets) do
		if row[prefix .. "_in_c"] > 0 then out[row.bucket_ms] = { row[prefix .. "_in_t"], row[prefix .. "_in_c"] } end
	end
	return out
end

local function generated_cases()
	helpers.it("(metrics-walker) takes the erased trigger back from a generated correction", function()
		for source, prefix in pairs({ hotstring = "hs", llm = "llm" }) do
			local world = World.new()
			world.walk({ { "a", 100 }, { "b", 2500 }, { BS, 100, { s = true, st = source } } })
			local day = world.day()
			helpers.assert_eq({ day[prefix .. "_input_chars"], day.chars, #world.ctx.recent_typing }, { 1, 2, 1 }, source)
			local rows = input_rows(world, prefix)
			helpers.assert_nil(rows[2000], source .. ": the trigger keystroke followed a 2500 ms pause")
			helpers.assert_eq({ rows[3000], rows[60000] }, { { 2500, 1 }, { 2500, 1 } }, source)
			helpers.assert_eq({ world.row("hourly", "14").es, world.row("hourly_min5", "14:25").es }, { 1, 1 })
			helpers.assert_eq(world.row("hourly", "14").e, 0)
			helpers.assert_eq(world.row("errors").bs_total, 0)
		end
	end)

	helpers.it("(metrics-walker) records the pause before the trigger keystroke once", function()
		for source, prefix in pairs({ hotstring = "hs", llm = "llm" }) do
			local world = World.new()
			world.walk({ { "a", 100 }, { "b", 2000 }, { BS, 100, { s = true, st = source } } })
			local rows = input_rows(world, prefix)
			helpers.assert_nil(rows[1000], source)
			for _, bucket in ipairs({ 2000, 3000, 60000 }) do
				helpers.assert_eq(rows[bucket], { 2000, 1 }, source .. " " .. bucket)
			end
		end
	end)

	helpers.it("(metrics-walker) opens the pause row of a trigger typed in an earlier batch", function()
		local world = World.new()
		world.walk({ { "a", 60000 } })
		world.batch = require("metrics.engine.aggregator.helpers").new_batch()
		world.walk({ { BS, 100, { s = true, st = "hotstring" } } })
		helpers.assert_eq(world.row("app_buckets", "60000"), { date = World.DATE, app = World.APP, bucket_ms = 60000,
			time_sum = 0, credited = 0, hs_in_t = 60000, hs_in_c = 1, llm_in_t = 0, llm_in_c = 0 })
	end)

	helpers.it("(metrics-walker) flags generated text against the source that erased it", function()
		local world = World.new()
		world.walk({ { "a", 100 }, { BS, 100, { s = true, st = "macro" } } })
		helpers.assert_eq(world.gram("ngram_chars", "a"), { c = 1, td = 100, cd = 1, e = 1, esrc = { macro = 1 } })
		helpers.assert_eq(world.gram("ngram_chars", BS), { c = 1, td = 0, cd = 0, e = 0, esrc = { macro = 1 } })
		local day = world.day()
		helpers.assert_eq({ day.hs_input_chars, day.llm_input_chars, day.chars }, { nil, nil, 1 })
		helpers.assert_eq(next(input_rows(world, "hs")), nil)
	end)

	helpers.it("(metrics-walker) takes no trigger back when the generated key removed nothing", function()
		local world = World.new()
		world.walk({ { "a", 100 }, { BS, 100, { s = true, st = "hotstring", erase = 0 } } })
		helpers.assert_eq({ world.day().hs_input_chars, #world.ctx.recent_typing }, { nil, 1 })
		helpers.assert_eq(world.row("hourly", "14").es, 1)
	end)

	helpers.it("(metrics-walker) counts a generated backspace without a time of day", function()
		local world = World.new()
		world.walk({ { BS, 100, { s = true, st = "hotstring" } }, { BS, 100 } }, nil, function() return nil end)
		helpers.assert_eq(next(world.batch.hourly), nil)
		helpers.assert_eq(world.row("errors").bs_total, 1)
		helpers.assert_eq(world.day().hs_input_chars, 1)
	end)
end

--- A context holding a word, a correction, a burst and a session.
local function open_world()
	local world = World.new()
	world.walk({ { "a", 100 }, { "b", 100 }, { "c", 100 }, { BS, 100 }, { BS, 100 }, { BS, 100 } })
	world.ctx.cur_word, world.ctx.prev_word = "ab", "x"
	return world
end

--- What a settle left open.
local function left(ctx)
	return { ctx.cur_word ~= "", ctx.current_burst ~= nil, ctx.current_session ~= nil, ctx.bs_run_len > 0 }
end

local function settle_cases()
	helpers.it("(metrics-walker) ends each thing a context holds at its own gap", function()
		for _, case in ipairs({
			{ nil, false, { true, true, true, true } },
			{ 499, false, { true, true, true, true } },
			{ 500, false, { true, true, true, true } },
			{ 501, true, { true, false, true, true } },
			{ 999, true, { true, false, true, true } },
			{ 1000, true, { false, false, true, false } },
			{ 5000, true, { false, false, true, false } },
			{ 5001, true, { false, false, false, false } },
		}) do
			local world = open_world()
			local credited = world.walker.settle(world.batch, world.ctx, World.DATE, World.APP, case[1])
			helpers.assert_eq({ credited, left(world.ctx) }, { case[2], case[3] }, tostring(case[1]))
		end
	end)

	helpers.it("(metrics-walker) credits everything at once when forced, to the day given", function()
		local world = open_world()
		helpers.assert_true(world.walker.settle(world.batch, world.ctx, World.DATE, World.APP, nil, true))
		helpers.assert_eq(left(world.ctx), { false, false, false, false })
		helpers.assert_eq(world.row("errors"), errors_row({ bs_total = 3, cascade_count = 1, cascade_max_len = 3 }))
		helpers.assert_eq(world.tokens("ngram_words"), { "ab" })
		helpers.assert_eq(world.tokens("ngram_word_bigrams"), { "x ab" })
		helpers.assert_eq({ world.row("bursts").count_total, world.row("sessions").count_total }, { 1, 1 })
		local ctx = world.ctx
		helpers.assert_eq({ ctx.prev_word, ctx.word_err, ctx.p1, ctx.p2, ctx.p3, ctx.p4, ctx.p5, ctx.p6, #ctx.hist }, { [2] = false, [9] = 0 })
		helpers.assert_eq(world.walker.settle(world.batch, ctx, World.DATE, World.APP, nil, true), false, "nothing left")
	end)

	helpers.it("(metrics-walker) says it credited a lone correction, word, burst or session", function()
		for name, ctx in pairs({
			correction = { last_was_bs = true, bs_run_len = 1 },
			word = { cur_word = "a" },
			burst = { current_burst = { char_count = 1, sum_delays = 0, sum_delays_sq = 0, max_delay = 0 } },
			session = { current_session = { char_count = 1, total_ms = 0 } },
		}) do
			local world = World.new()
			helpers.assert_true(world.walker.settle(world.batch, ctx, World.DATE, World.APP, nil, true), name)
		end
		local world = World.new()
		for _, ctx in ipairs({ {}, { last_was_bs = true }, { last_was_bs = true, bs_run_len = 0 }, { bs_run_len = 4 },
			{ cur_word = "" } }) do
			helpers.assert_eq(world.walker.settle(world.batch, ctx, World.DATE, World.APP, nil, true), false)
		end
		helpers.assert_eq(next(world.batch.errors), nil)
	end)

	helpers.it("(metrics-walker) keeps the longer cascade already recorded", function()
		local world = World.new()
		world.walk({ { BS, 100 }, { BS, 100 }, { BS, 100 }, { BS, 100 }, { "a", 100 } })
		world.walker.settle(world.batch, { last_was_bs = true, bs_run_len = 3 }, World.DATE, World.APP, nil, true)
		helpers.assert_eq({ world.row("errors").cascade_count, world.row("errors").cascade_max_len }, { 2, 4 })
	end)

	helpers.it("(metrics-walker) counts no recovery for a correction already settled", function()
		local world = World.new()
		world.walk({ { BS, 100 } })
		world.walker.settle(world.batch, world.ctx, World.DATE, World.APP, 1000)
		world.walk({ { "a", 100 } })
		helpers.assert_eq(world.row("errors").recovery_count, 0)
	end)

	helpers.it("(metrics-walker) records a short correction without a cascade", function()
		local world = World.new()
		world.walker.settle(world.batch, { last_was_bs = true, bs_run_len = 2 }, World.DATE, World.APP, nil, true)
		helpers.assert_eq(world.row("errors"), errors_row({}))
	end)
end

local function switch_cases()
	helpers.it("(metrics-walker) credits the application left and the switch", function()
		local world = World.new()
		local function switch(fields)
			fields.timestamp = World.STAMP
			world.walker.walk_app_switch(world.batch, fields)
		end
		switch({ prev_app = World.APP, next_app = "Mail", duration_ms = 300 })
		switch({ prev_app = World.APP, next_app = "Mail" })
		switch({ prev_app = World.APP, duration_ms = 5 })
		switch({ next_app = "Mail", duration_ms = 9 })
		helpers.assert_eq(world.batch.app_time, { [World.key()] = { date = World.DATE, app = World.APP, ms = 305 } })
		helpers.assert_eq(world.batch.switches_to,
			{ [World.key("Mail")] = { date = World.DATE, app_from = World.APP, app_to = "Mail", count = 2 } })
	end)

	helpers.it("(metrics-walker) credits the window left, under its application", function()
		local world = World.new()
		local function switch(fields)
			fields.timestamp = World.STAMP
			world.walker.walk_window_switch(world.batch, fields)
		end
		switch({ app = World.APP, prev_title = "Notes", duration_ms = 300 })
		switch({ app = World.APP, prev_title = "Notes" })
		switch({ prev_title = "Lost", duration_ms = 1 })
		switch({ app = World.APP, prev_title = "" })
		switch({ app = World.APP, prev_title = 5 })
		helpers.assert_eq(world.batch.titles, {
			[World.key("Notes")] = { date = World.DATE, app = World.APP, title = "Notes", c = 0, ms = 300 },
			[World.DATE .. "\1Unknown\1Lost"] = { date = World.DATE, app = "Unknown", title = "Lost", c = 0, ms = 1 },
		})
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	helpers.describe("keystats walker, corrections (metrics-walker)", function()
		manual_cases()
		correction_word_cases()
		generated_cases()
		settle_cases()
		switch_cases()
	end)
end

return M
