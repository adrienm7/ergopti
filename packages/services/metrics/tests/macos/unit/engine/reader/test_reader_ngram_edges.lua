--- tests/unit/metrics/engine/reader/test_reader_ngram_edges.lua

--- ==============================================================================
--- MODULE: Typing Counts At Their Edges
--- DESCRIPTION:
--- The typing page counts keys, shortcuts and tokens over the days and the
--- applications chosen. A count never written reads as zero, several days add up,
--- several tokens stay side by side, a sum too large is refused rather than shown,
--- and the log names the table that kept an answer from being complete.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_reader = require("tests.support.metrics.reader_fixture")

local DAY = "2026-11-04"
local WAIT = { pause = function() end }

local function item(c, hs, llm, o) return { c = c, t = 0, e = 0, hs = hs or 0, llm = llm or 0, o = o or 0 } end

--- Reads over the rows of the first pair whose text the statement holds.
--- @param rows table { { text, rows } }
--- @param read function fn(reader, world) -> what the read answers
--- @return table answer, boolean complete, string log
local function read_over(rows, read, refused)
	local lines, world, answer, complete = {}, { refuse = refused }, nil, nil
	with_reader(world, function(_, sql)
		for _, pair in ipairs(rows) do if sql:find(pair[1], 1, true) then return pair[2] end end
		return {}
	end, function(reader)
		package.loaded["core.logger.engine.logger"].error = function(_, message, ...)
			lines[#lines + 1] = string.format(message, ...)
		end
		answer, complete = read(reader, world)
	end)
	return answer, complete, table.concat(lines, "\n")
end

local function history(reader) return reader.read_ngrams("/db") end
local function paced(reader) return reader.read_ngrams("/db", nil, nil, nil, WAIT) end
local function today(reader) return reader.read_today_split("/db", nil, nil, nil, nil, DAY) end

helpers.describe("a count of the typing page that was never written", function()
	local rows = {
		{ "<ngram.tokens:ngram_words>", { { token = "le" }, { token = "la", c = 1, esrc_json = '{"llm":2,"autocorrect":"x"}' } } },
		{ "<ngram.tokens_by_app:ngram_words>", { { app = "Editor", token = "le" }, { app = "Editor", token = "la", c = 1 } } },
		{ "app, token, TOTAL(c) AS c FROM ngram_shortcuts", { { app = "Editor", token = "cmd c" } } },
		{ "app, token, TOTAL(c) AS c FROM ngram_shortcut_bigrams", { { app = "Editor", token = "cmd c cmd v" } } },
		{ "token, TOTAL(c) AS c FROM ngram_shortcuts", { { token = "cmd c" } } },
		{ "SELECT app, keycode, COUNT", { { app = "Editor", keycode = 8 } } },
		{ "SELECT keycode, COUNT", { { keycode = 8 } } },
		{ "SELECT app, keycode, TOTAL", { { app = "Editor", keycode = 8 } } },
	}

	helpers.it("reads as zero in the history, beside the counts that were", function()
		local counts, complete = read_over(rows, history)
		helpers.assert_eq(complete, true)
		helpers.assert_eq(counts.w, { le = item(0), la = item(1, 0, 2, 0) })
		helpers.assert_eq({ counts.sc, counts.kc_physical }, { { ["cmd c"] = item(0) }, { ["8"] = item(0) } })
	end)

	helpers.it("reads as zero today, beside the counts that were", function()
		local apps, complete = read_over(rows, today)
		helpers.assert_eq(complete, true)
		helpers.assert_eq(apps.Editor.w, { le = item(0), la = item(1) })
		helpers.assert_eq({ apps.Editor.sc, apps.Editor.kc, apps.Editor.kc_physical },
			{ { ["cmd c"] = item(0) }, { ["8"] = item(0) }, { ["8"] = item(0) } })
		helpers.assert_eq(apps.Editor.sc_bg, { ["cmd c cmd v"] = item(0) })
	end)

	helpers.it("reads as zero for the studio, which lets go of the cache", function()
		local closed
		local counts, complete = read_over({ { "<ngram.tokens:ngram_chars>", { { token = "a" } } } }, function(reader, world)
			local answer, whole = reader.read_studio_ngrams("/db")
			closed = world.closed
			return answer, whole
		end)
		helpers.assert_eq({ counts.c, complete, closed }, { { a = item(0) }, true, 1 })
	end)
end)

helpers.describe("a history read day by day", function()
	local days = { "SELECT DISTINCT date FROM ngram_chars", { { date = "2026-11-01" }, { date = "9999-12-31" } } }

	helpers.it("adds the shortcuts of every day, up to the last a calendar holds", function()
		local counts, complete = read_over({ days, { "FROM ngram_shortcuts  WHERE", { { token = "cmd c", c = 3.0 } } } }, paced)
		helpers.assert_eq({ counts.sc, complete }, { { ["cmd c"] = item(6.0) }, true })
	end)

	helpers.it("is not complete when the tokens of a day cannot be read", function()
		local _, complete = read_over({ days }, paced, "<ngram.tokens:ngram_words>")
		helpers.assert_eq(complete, false)
	end)

	helpers.it("leaves no day out when the page sends both days empty", function()
		read_over({}, function(reader, world)
			reader.read_ngrams("/db", "", "", nil, WAIT)
			helpers.assert_true(#world.sql > 0)
			for _, sql in ipairs(world.sql) do helpers.assert_nil(sql:find("WHERE", 1, true), sql) end
		end)
	end)
end)

helpers.describe("the typing of today", function()
	helpers.it("is that of the computer's own date, for every application when none is chosen", function()
		read_over({}, function(reader, world)
			local before = os.date("%Y-%m-%d")
			local _, complete = reader.read_today_split("/db", nil, nil, {})
			local after = os.date("%Y-%m-%d")
			helpers.assert_eq(complete, true)
			for _, sql in ipairs(world.sql) do
				helpers.assert_true(sql:find(before, 1, true) ~= nil or sql:find(after, 1, true) ~= nil, sql)
				helpers.assert_nil(sql:find("app IN", 1, true), sql)
			end
		end)
	end)
end)

helpers.describe("a table of the typing page that cannot be read", function()
	for name, case in pairs({
		["ngram_shortcuts"] = { history, "FROM ngram_shortcuts " },
		["ngram_shortcut_bigrams"] = { history, "FROM ngram_shortcut_bigrams " },
		["ngram_keycodes"] = { history, "FROM ngram_keycodes " },
		["events_system(physical_press)"] = { history, "FROM events_system " },
		["ngram_words(bounds)"] = { paced, "SELECT DISTINCT date FROM ngram_words " },
		["ngram_shortcuts(today)"] = { today, "FROM ngram_shortcuts\n" },
		["ngram_shortcut_bigrams(today)"] = { today, "FROM ngram_shortcut_bigrams\n" },
		["ngram_keycodes(today)"] = { today, "FROM ngram_keycodes\n" },
		["events_system(physical_press, today)"] = { today, "SELECT app, keycode, COUNT" },
	}) do
		helpers.it("is named in the log: " .. name, function()
			local _, complete, log = read_over({}, case[1], case[2])
			helpers.assert_eq(complete, false)
			helpers.assert_true(log:find("Query failed (" .. name .. "): ", 1, true) ~= nil, log)
		end)
	end
end)

helpers.describe("a sum of the typing page", function()
	--- @return table|nil sum, string|nil refusal
	local function added(left, right)
		local sum, refusal
		read_over({}, function(reader)
			local into = { c = { a = item(left) } }
			local ok, failure = pcall(reader.merge_ngrams, into, { c = { a = item(right) } })
			sum, refusal = into.c.a.c, not ok and tostring(failure) or nil
		end)
		return sum, refusal
	end

	helpers.it("is exact up to the largest and the smallest number, and past them for a decimal one", function()
		for _, case in ipairs({
			{ math.maxinteger - 1, 1, math.maxinteger }, { math.mininteger + 1, -1, math.mininteger }, { 5, -3, 2 },
			{ 1e19, 1e19, 2e19 }, { 1e19, 5, 1e19 + 5 }, { math.maxinteger, 1.0, math.maxinteger + 1.0 },
		}) do
			helpers.assert_eq({ added(case[1], case[2]) }, { case[3] })
		end
	end)

	helpers.it("is refused, and says why, when no number can hold it", function()
		for _, case in ipairs({ { math.maxinteger, 1, "n-gram integer overflow" }, { math.mininteger, -1, "n-gram integer overflow" },
			{ 1e308, 1e308, "non-finite n-gram aggregate" } }) do
			local kept, refusal = added(case[1], case[2])
			helpers.assert_eq(kept, case[1])
			helpers.assert_true(refusal ~= nil and refusal:find(case[3], 1, true) ~= nil, tostring(refusal))
		end
	end)

	helpers.it("is refused a rest that cannot be taken, naming where a rest comes from", function()
		read_over({}, function(reader)
			for _, pacer in ipairs({ 1, {} }) do
				local ok, failure = pcall(reader.merge_ngrams, {}, {}, pacer)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(failure):find("the pacer must come from core.timing.engine.paced_job", 1, true) ~= nil,
					tostring(failure))
			end
		end)
	end)
end)
