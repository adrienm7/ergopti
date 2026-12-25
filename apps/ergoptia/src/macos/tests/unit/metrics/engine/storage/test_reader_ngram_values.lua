--- tests/unit/metrics/engine/storage/test_reader_ngram_values.lua

--- ==============================================================================
--- MODULE: N-gram Totals, Today's Slice And Fingerprint
--- DESCRIPTION:
--- States the counts the typing dashboard receives: each family's totals and
--- source shares, the per-app slice of today, the merge of two histories and
--- the fingerprint that decides whether a cached history is still current.
--- ==============================================================================

local helpers = require("tests.helpers")

local DAY = "2026-11-04"

--- Loads the reader over rows chosen by a fragment of the statement.
--- @param world table { rows = { { fragment, rows } }, refuse = fragment|nil }
--- @param body function Receives the reader.
local function with_reader(world, body)
	world.sql, world.closed = {}, 0
	helpers.with_fresh_modules({ "metrics.engine.reader.sqlite_reader", "metrics.engine.queries",
		"core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["metrics.engine.queries"] = { render = function(name, _, params)
			params = params or {}
			return "<" .. name .. ":" .. (params.table or "") .. ">" .. (params.where or "")
		end }
		body(helpers.load_with_stubs("metrics.engine.reader.sqlite_reader", { sqlite3 = {
			OPEN_READONLY = 1,
			open = function()
				return {
					exec = function() return 0 end,
					close = function() world.closed = world.closed + 1 end,
					nrows = function(_, sql)
						table.insert(world.sql, sql)
						if world.refuse and sql:find(world.refuse, 1, true) then error("refused") end
						local rows = {}
						for _, entry in ipairs(world.rows) do
							if sql:find(entry[1], 1, true) then rows = entry[2] break end
						end
						local index = 0
						return function() index = index + 1 return rows[index] end
					end,
				}
			end,
		} }))
	end)
end

local function item(c, t, e, hs, llm, o)
	return { c = c, t = t or 0, e = e or 0, hs = hs or 0, llm = llm or 0, o = o or 0 }
end

local TOKEN_ROWS = {
	{ token = "a", c = 2, td = 10, e = 1, source_rows = 3,
		esrc_json = '{"hotstring":1,"llm":2,"autocorrect":4,"manual":9}' },
	{ token = "a", c = 5, td = 20, e = 2 },
}

local function typed_rows(app)
	local rows = {}
	for _, row in ipairs(TOKEN_ROWS) do
		local copy = { app = app }
		for key, value in pairs(row) do copy[key] = value end
		rows[#rows + 1] = copy
	end
	return rows
end

helpers.describe("n-gram totals", function()
	helpers.it("adds counts, delays, errors and each source share times its copies", function()
		local world = { rows = {
			{ "<ngram.tokens:ngram_chars>", TOKEN_ROWS },
			{ "FROM ngram_shortcuts", { { token = "cmd c", c = 3.0 } } },
			{ "FROM ngram_shortcut_bigrams", { { token = "x y", c = 4.0 } } },
			{ "FROM ngram_keycodes", { { keycode = 8, c = 6.0 } } },
			{ "events_system", { { keycode = 8, c = 2 }, { keycode = 0, c = 1 }, { keycode = -1, c = 9 },
				{ keycode = 1.5, c = 9 } } },
		} }
		with_reader(world, function(Reader)
			local out, complete = Reader.read_ngrams("db")
			helpers.assert_eq(complete, true)
			local expected = item(7, 30, 3, 3, 6)
			helpers.assert_eq(out.c.a.c, expected.c)
			helpers.assert_eq({ out.c.a.t, out.c.a.e, out.c.a.hs, out.c.a.llm }, { 30, 3, 3, 6 })
			helpers.assert_eq(out.sc["cmd c"].c, 3)
			helpers.assert_eq(out.sc_bg["x y"].c, 4)
			helpers.assert_eq(out.kc["8"].c, 6)
			helpers.assert_eq(out.kc_physical["8"].c, 2)
			helpers.assert_eq(out.kc_physical["0"].c, 1)
			helpers.assert_nil(out.kc_physical["-1"])
			helpers.assert_nil(out.kc_physical["1.5"])
			helpers.assert_eq(world.closed, 1)
		end)
	end)

	helpers.it("filters the range and applications, always keeping the unknown bucket", function()
		local world = { rows = {} }
		with_reader(world, function(Reader)
			Reader.read_ngrams("db", "2026-11-01", "2026-11-02", { "Editor" })
			local where = " WHERE date >= '2026-11-01' AND date <= '2026-11-02' AND app IN ('Editor','Unknown')"
			local shortcuts, physical
			for _, sql in ipairs(world.sql) do
				if sql:find("FROM ngram_shortcuts ", 1, true) then shortcuts = sql end
				if sql:find("events_system", 1, true) then physical = sql end
			end
			helpers.assert_true(shortcuts:find(where, 1, true) ~= nil, shortcuts)
			helpers.assert_true(physical:find("action = 'physical_press' AND date >= '2026-11-01' AND date <= "
				.. "'2026-11-02'", 1, true) ~= nil, physical)
			helpers.assert_true(physical:find("WHERE app IN ('Editor','Unknown')", 1, true) ~= nil)
		end)
	end)

	helpers.it("says incomplete when one family is refused", function()
		for _, refused in ipairs({ "ngram_words>", "FROM ngram_shortcuts", "FROM ngram_shortcut_bigrams",
			"FROM ngram_keycodes", "events_system" }) do
			with_reader({ rows = {}, refuse = refused }, function(Reader)
				local _, complete = Reader.read_ngrams("db")
				helpers.assert_eq(complete, false, refused)
				local _, today = Reader.read_today_split("db", nil, nil, nil, nil, DAY)
				helpers.assert_eq(today, false, refused)
			end)
		end
	end)

	helpers.it("answers the three studio families", function()
		with_reader({ rows = { { "<ngram.tokens:ngram_bigrams>", TOKEN_ROWS } } }, function(Reader)
			local out, complete = Reader.read_studio_ngrams("db")
			helpers.assert_eq(complete, true)
			helpers.assert_eq(out.bg.a.c, 7)
			helpers.assert_eq(next(out.c), nil)
			helpers.assert_eq(next(out.tg), nil)
		end)
		with_reader({ rows = {}, refuse = "ngram_trigrams" }, function(Reader)
			local _, complete = Reader.read_studio_ngrams("db")
			helpers.assert_eq(complete, false)
		end)
	end)
end)

helpers.describe("today's slice", function()
	helpers.it("answers every family per application", function()
		local world = { rows = {
			{ "<ngram.tokens_by_app:ngram_chars>", typed_rows("Editor") },
			{ "FROM ngram_shortcut_bigrams", { { app = "Editor", token = "x y", c = 4 } } },
			{ "FROM ngram_shortcuts", { { app = "Term", token = "cmd c", c = 3 } } },
			{ "FROM ngram_keycodes", { { app = "Editor", keycode = 8, c = 6 } } },
			{ "events_system", { { app = "Editor", keycode = 8, c = 2 }, { app = "", keycode = 8, c = 9 },
				{ keycode = 8, c = 9 }, { app = "Editor", keycode = -1, c = 9 } } },
		} }
		with_reader(world, function(Reader)
			local out, complete = Reader.read_today_split("db", nil, nil, { "Editor", "Term" }, nil, DAY)
			helpers.assert_eq(complete, true)
			helpers.assert_eq({ out.Editor.c.a.c, out.Editor.c.a.hs }, { 7, 3 })
			helpers.assert_eq(out.Editor.sc_bg["x y"], item(4))
			helpers.assert_eq(out.Term.sc["cmd c"], item(3))
			helpers.assert_eq(out.Editor.kc, { ["8"] = item(6) })
			helpers.assert_eq(out.Editor.kc_physical, { ["8"] = item(2) })
			helpers.assert_nil(out[""])
			local where = "WHERE date = '" .. DAY .. "'  AND app IN ('Editor','Term','Unknown')"
			local found = false
			for _, sql in ipairs(world.sql) do
				if sql:find("FROM ngram_keycodes", 1, true) then found = sql:find(where, 1, true) ~= nil end
			end
			helpers.assert_true(found)
			helpers.assert_eq(world.closed, 1)
		end)
	end)

	helpers.it("answers nothing, completely, for a range without today", function()
		local world = { rows = {} }
		with_reader(world, function(Reader)
			local out, complete = Reader.read_today_split("db", nil, "2026-11-01", nil, nil, DAY)
			helpers.assert_eq({ out, complete }, { {}, true })
			helpers.assert_eq(#world.sql, 0)
		end)
	end)
end)

helpers.describe("merging two histories", function()
	helpers.it("adds every field, creates what is missing and pauses per token", function()
		with_reader({ rows = {} }, function(Reader)
			local into = { c = { a = item(1, 2, 3, 4, 5, 6) } }
			local paces = 0
			local result = Reader.merge_ngrams(into, { c = { a = item(10, 20, 30, 40, 50, 60) },
				bg = { ab = item(1, 1, 1, 1, 1, 1) } }, { pause = function() paces = paces + 1 end })
			helpers.assert_eq(result, into)
			helpers.assert_eq(into.c.a, item(11, 22, 33, 44, 55, 66))
			helpers.assert_eq(into.bg.ab, item(1, 1, 1, 1, 1, 1))
			helpers.assert_eq(paces, 2)
		end)
	end)

	helpers.it("refuses an overflow without changing the token, and a foreign pacer", function()
		with_reader({ rows = {} }, function(Reader)
			local into = { c = { a = item(1, math.maxinteger) } }
			helpers.assert_eq(pcall(Reader.merge_ngrams, into, { c = { a = item(1, 1) } }), false)
			helpers.assert_eq(into.c.a, item(1, math.maxinteger))
			local low = { c = { a = item(math.mininteger) } }
			helpers.assert_eq(pcall(Reader.merge_ngrams, low, { c = { a = item(-1) } }), false)
			helpers.assert_eq(pcall(Reader.merge_ngrams, {}, {}, {}), false)
			helpers.assert_eq(pcall(Reader.merge_ngrams, {}, {}, 1), false)
		end)
	end)
end)

helpers.describe("past-data fingerprint", function()
	local function print_of(rows, refuse, pacer)
		local answer, why, world
		world = { rows = rows, refuse = refuse }
		with_reader(world, function(Reader) answer, why = Reader.fingerprint("db", DAY, pacer) end)
		return answer, why, world
	end

	helpers.it("summarizes every source up to the day, and moves with any total", function()
		local paces = 0
		local rows = { { "FROM ngram_chars WHERE", { { n = 2, s2 = 3, s3 = 4, s4 = 5, s5 = 6 } } },
			{ "", { { n = 0 } } } }
		local first, why, world = print_of(rows, nil, { pause = function() paces = paces + 1 end })
		helpers.assert_nil(why)
		helpers.assert_true(first:find("ngram_chars=2:3:4:5:6|", 1, true) == 1, first)
		helpers.assert_true(first:find("|ngram_words=0:0|", 1, true) ~= nil)
		helpers.assert_eq(paces, #world.sql)
		helpers.assert_eq(select(2, first:gsub("=", "=")), #world.sql)
		helpers.assert_eq(world.sql[1], "SELECT COUNT(*) AS n, TOTAL(c) AS s2, TOTAL(td) AS s3, TOTAL(e) AS s4, "
			.. "TOTAL(length(esrc_json)) AS s5 FROM ngram_chars WHERE date <= '" .. DAY .. "'")
		rows[1][2][1].s5 = 7
		helpers.assert_true(print_of(rows) ~= first)
	end)

	helpers.it("answers no fingerprint and names the first unreadable source", function()
		local answer, why = print_of({}, "FROM ngram_")
		helpers.assert_nil(answer)
		helpers.assert_true(why:find("^ngram_chars: ") ~= nil, why)
	end)
end)
