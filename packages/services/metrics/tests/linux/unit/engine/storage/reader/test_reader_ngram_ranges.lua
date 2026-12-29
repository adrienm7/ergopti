--- tests/unit/metrics/engine/storage/reader/test_reader_ngram_ranges.lua

--- ==============================================================================
--- MODULE: The Sequences a Range Shows (Linux)
--- DESCRIPTION:
--- Which letters, sequences and keys of a real store a page is given for the
--- days and the applications it asked for, each counted once between the past
--- and today, and when the answer is said to be partial.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.metrics.engine.storage.reader_store")

local TODAY = "2026-03-10"
local row = Fixture.row
-- An application identifier stored as bytes: no JSON answer can carry it, so
-- every read that names applications is refused and the others are not.
local UNREADABLE_APP = "x'00ff'"

--- One token row and the key that typed it.
local function typed(date, app, token, scancode)
	return row("ngram_chars", { "a", date, app, token, 1, 0, 0, 0, "{}" })
		.. row("ngram_scancodes", { "a", date, app, scancode, 1 })
end

--- The keys of a dictionary in order, as one text.
local function names(dictionary)
	local list = {}
	for name in pairs(dictionary or {}) do list[#list + 1] = name end
	table.sort(list)
	return table.concat(list, " ")
end

helpers.describe("the sequences of a range", function()
	helpers.it("tells a range that runs past today", function()
		local reader = helpers.fresh_module(Fixture.READER)
		for _, case in ipairs({
			{ nil, nil, false }, { nil, TODAY, false }, { nil, "2026-03-11", true }, { nil, "2026-03-09", false },
			{ TODAY, nil, false }, { "2026-03-11", nil, true }, { "2026-03-09", nil, false },
			{ "2026-03-11", "2026-03-09", false }, { "2026-03-11", "tomorrow", true }, { "2026-03-09", "2026-03-11", true },
		}) do
			helpers.assert_eq(reader.includes_future(case[1], case[2], TODAY) == true, case[3],
				tostring(case[1]) .. " to " .. tostring(case[2]))
		end
	end)

	helpers.it("names a current day that is no day", function()
		local reader = helpers.fresh_module(Fixture.READER)
		local ok, reason = pcall(reader.split_bounds, nil, nil, "someday")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "Invalid current calendar day")
	end)

	helpers.it("gives every family a page knows, filled or not", function()
		Fixture.with({ rows = {} }, function(reader, db)
			local empty = { c = {}, bg = {}, tg = {}, qg = {}, pg = {}, hx = {}, hp = {}, w = {}, sc = {}, sc_bg = {},
				w_bg = {}, kc = {}, sc_kb = {} }
			local ngrams, complete = reader.read_ngrams(db)
			helpers.assert_eq(ngrams, empty)
			helpers.assert_eq(complete, true)
		end)
	end)
end)

helpers.describe("the days and applications of a range", function()
	helpers.it("shows each day once, in the past or as today", function()
		local rows = {}
		for day = 8, 12 do rows[#rows + 1] = typed(("2026-03-%02d"):format(day), "editor", ("%02d"):format(day), day) end
		Fixture.with({ rows = rows }, function(reader, db)
			for _, case in ipairs({
				{ nil, nil, "08 09", "10" }, { nil, "2026-03-11", "08 09 11", "10" }, { nil, "2026-03-09", "08 09", "" },
				{ "2026-03-09", TODAY, "09", "10" }, { "2026-03-11", nil, "11 12", "" },
			}) do
				local range, complete = reader.read_range_split_today(db, case[1], case[2], nil, TODAY)
				local label = tostring(case[1]) .. " to " .. tostring(case[2])
				local keys = case[3]:gsub("0(%d)", "%1")
				helpers.assert_eq(complete, true, label)
				helpers.assert_eq(names(range.historical.c), case[3], label .. ", the past")
				helpers.assert_eq(#names(range.historical.sc_kb), #keys, label .. ", the keys of the past")
				local today = range.today.editor or { c = {}, sc_kb = {} }
				helpers.assert_eq(names(today.c), case[4], label .. ", today")
				helpers.assert_eq(names(today.sc_kb), case[4], label .. ", the keys of today")
			end
			helpers.assert_eq(names((reader.read_ngrams(db, nil, nil, nil, "2026-03-09")).c), "08 10 11 12",
				"the day left out is the only one missing")
		end)
	end)

	helpers.it("keeps what was typed in no known application beside the chosen ones", function()
		Fixture.with({ rows = {
			typed(TODAY, "editor", "e", 1), typed(TODAY, "browser", "b", 2), typed(TODAY, "Unknown", "u", 3),
			typed(TODAY, "", "n", 4), typed(TODAY, "5", "5", 5), typed(TODAY, "mail", "m", 6),
			row("events_hotstring", { "a", 1, TODAY, TODAY, "editor", "fired", "btw", "x", "user", 2, 0 }),
			row("events_hotstring", { "a", 2, TODAY, TODAY, "Unknown", "fired", "btw", "x", "user", 2, 0 }),
			row("events_hotstring", { "a", 3, TODAY, TODAY, "browser", "fired", "btw", "x", "user", 2, 0 }),
		} }, function(reader, db)
			local cipher = { decrypt = function(text) return text end, vault_state = function() return "open" end }
			for _, case in ipairs({
				{ {}, "5 b e m n u", "1 2 3 4 5 6", 3 }, { { "mail" }, "m u", "3 6", 1 },
				{ { "", 5, "editor" }, "e u", "1 3", 2 }, { { "" }, "5 b e m n u", "1 2 3 4 5 6", 3 },
			}) do
				local label = "chosen: " .. table.concat(case[1], ",")
				local ngrams, complete = reader.read_ngrams(db, nil, nil, case[1])
				helpers.assert_eq(complete, true, label)
				helpers.assert_eq(names(ngrams.c), case[2], label)
				helpers.assert_eq(names(ngrams.sc_kb), case[3], label)
				local today, letters, keys = reader.read_range_split_today(db, nil, nil, case[1], TODAY).today, {}, {}
				for _, slice in pairs(today) do
					for letter in pairs(slice.c) do letters[letter] = true end
					for key in pairs(slice.sc_kb) do keys[key] = true end
				end
				helpers.assert_eq(names(letters), case[2], label .. ", today")
				helpers.assert_eq(names(keys), case[3], label .. ", the keys of today")
				local usage = reader.open_hotstring_usage(db, nil, nil, case[1], cipher)
				helpers.assert_eq(usage.step(), false)
				helpers.assert_eq(usage.usage().rows[1].uses, case[4], label .. ", the hotstrings")
			end
		end)
	end)
end)

helpers.describe("the sequences a range can show", function()
	helpers.it("shows the keys of an application that typed no letter today", function()
		Fixture.with({ rows = { row("ngram_scancodes", { "a", TODAY, "game", 17, 40 }) } }, function(reader, db)
			local range = reader.read_range_split_today(db, nil, nil, nil, TODAY)
			helpers.assert_eq(range.today.game.sc_kb["17"].c, 40)
			helpers.assert_eq(range.today.game.c, {})
		end)
	end)

	helpers.it("counts the sources and the cost of a letter, and zero for what is no number", function()
		local sources = '{"hotstring":1,"llm":2,"macro":3}'
		Fixture.with({ rows = {
			row("ngram_chars", { "a", TODAY, "editor", "a", 2, 30, 1, 4, sources }),
			row("ngram_chars", { "b", TODAY, "editor", "a", 5, 70, 1, 6, sources }),
			row("ngram_chars", { "a", TODAY, "editor", "b", "some", "slow", 0, "few", "{}" }),
			row("ngram_chars", { "a", TODAY, "editor", "c", 1, 0, 0, 0, "" }),
			row("ngram_chars", { "a", TODAY, "editor", "d", 1, 0, 0, 0, '{"not a hotstring":5,"llm":4' }),
			row("ngram_chars", { "a", TODAY, "editor", "", 9, 9, 9, 9, "{}" }),
			row("ngram_chars", { "a", TODAY, "editor", "z", 1, 0, 0, 0, "damaged" }),
		} }, function(reader, db)
			local expected = {
				a = { c = 7, t = 100, e = 10, hs = 2, llm = 4, o = 6 },
				b = { c = 0, t = 0, e = 0, hs = 0, llm = 0, o = 0 },
				c = { c = 1, t = 0, e = 0, hs = 0, llm = 0, o = 0 },
				d = { c = 1, t = 0, e = 0, hs = 0, llm = 4, o = 0 },
				z = { c = 1, t = 0, e = 0, hs = 0, llm = 0, o = 0 },
			}
			helpers.assert_eq((reader.read_ngrams(db)).c, expected)
			helpers.assert_eq(reader.read_range_split_today(db, nil, nil, nil, TODAY).today.editor.c, expected)
			local studio, complete = reader.read_studio_ngrams(db)
			helpers.assert_eq(studio, { c = expected, bg = {}, tg = {} })
			helpers.assert_eq(complete, true)
		end)
	end)

	helpers.it("says a range is partial when one family cannot be read, and shows the others", function()
		for _, case in ipairs({
			{ table = "ngram_bigrams", studio = false }, { table = "ngram_word_bigrams", studio = true },
			{ table = "ngram_scancodes", studio = true },
		}) do
			Fixture.with({ rows = { typed("2026-03-09", "editor", "a", 30), "DROP TABLE " .. case.table .. ";" } }, function(reader, db)
				local ngrams, complete = reader.read_ngrams(db)
				helpers.assert_eq(complete, false, case.table)
				helpers.assert_eq(names(ngrams.c), "a", case.table)
				local studio, studio_complete = reader.read_studio_ngrams(db)
				helpers.assert_eq(studio_complete, case.studio, case.table .. ", for the Studio")
				helpers.assert_eq(names(studio.c), "a")
			end)
		end
	end)

	helpers.it("says a range is partial when only today cannot be read", function()
		for name, unreadable in pairs({
			letters = row("ngram_chars", { "a", TODAY, UNREADABLE_APP, "z", 1, 0, 0, 0, "{}" }),
			keys = row("ngram_scancodes", { "a", TODAY, UNREADABLE_APP, 44, 1 }),
		}) do
			Fixture.with({ rows = { typed("2026-03-09", "editor", "a", 30), unreadable } }, function(reader, db)
				local range, complete = reader.read_range_split_today(db, nil, nil, nil, TODAY)
				helpers.assert_eq(complete, false, name)
				helpers.assert_eq(names(range.historical.c), "a", name)
				local _, studio_complete = reader.read_studio_ngrams(db)
				helpers.assert_eq(studio_complete, true, "the Studio sums the letters without naming their application")
			end)
		end
	end)
end)
