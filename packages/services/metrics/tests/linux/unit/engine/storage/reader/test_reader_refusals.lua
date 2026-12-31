--- tests/unit/metrics/engine/storage/reader/test_reader_refusals.lua

--- ==============================================================================
--- MODULE: What the Reader Refuses and Says (Linux)
--- DESCRIPTION:
--- A store that cannot be read, a sqlite3 that answers half or nonsense, and a
--- process whose end is unknown: the page is given no row and told the answer is
--- partial, and the log names the cause a diagnosis needs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local RealStore = require("tests.support.metrics.engine.storage.real_store")
local Fixture = require("tests.support.metrics.engine.storage.reader_store")

local DAY, DB = "2026-03-10", "/db/metrics.sqlite"
local TAG = " [" .. Fixture.READER .. "]"
local row = Fixture.row

-- The queries of a manifest, then of the Studio's three n-gram families
local READS = 16 + 3

--- Reads through both a dated and an additive projection, neither of which may
--- hold a row, and returns whether the second said it was complete.
local function read_nothing(reader, path)
	helpers.assert_eq(reader.read_manifest(path), {})
	local studio, complete = reader.read_studio_ngrams(path)
	helpers.assert_eq(studio, { c = {}, bg = {}, tg = {} })
	return complete
end

--- The lines a body logs, but those that only inform.
local function complaints(body)
	local kept = {}
	for _, line in ipairs(RealStore.logged(body)) do
		if line:sub(1, 5) ~= "info " then kept[#kept + 1] = line end
	end
	return kept
end

--- Answers the statements that read one table, and no row to the others.
local function answer_for(table_name, output)
	return function(command)
		if command:find("FROM " .. table_name .. "[^%w_]") then return output end
	end
end

--- A sqlite3 process whose end nobody confirmed.
local function lost_process()
	return { read = function() return Fixture.accepted("[]") end, close = function() error("wait failed") end }
end

helpers.describe("a store the reader cannot read", function()
	helpers.it("names the cause and gives no row", function()
		for _, case in ipairs({
			{ name = "a process that cannot be read", said = "SQLite read failed after acknowledged pipe retirement.",
				output = { read = function() error("read failed") end, close = function() return true end } },
			{ name = "a process that says nothing", said = "SQLite read failed after acknowledged pipe retirement.",
				output = { read = function() return nil end, close = function() return true end } },
			{ name = "a process whose end is unknown", said = "SQLite read cleanup failed; result refused.",
				-- The first of the two media queries is never followed by the other
				output = lost_process(), reads = READS - 1 },
			{ name = "a journal the writer must recover", output = "Error: attempt to write a readonly database\nERGOPTI_SQL_EXIT_STATUS=8\n",
				said = "SQLite read refused: SQLite CLI exited with status 8 (hot rollback journal awaiting the writer's recovery)." },
			{ name = "a locked store", output = "Error: database is locked\nERGOPTI_SQL_EXIT_STATUS=5\n",
				said = "SQLite read refused: SQLite CLI exited with status 5 (database is locked)." },
			{ name = "an answer cut short", output = Fixture.accepted("[{"),
				said = "SQLite read returned invalid JSON; dashboard projection skipped." },
		}) do
			local lines = complaints(function()
				Fixture.with_answers(function() return case.output end, function()
					helpers.assert_eq(read_nothing(helpers.fresh_module(Fixture.READER), DB), false, case.name)
				end)
			end)
			local expected = {}
			for index = 1, case.reads or READS do expected[index] = "warn " .. case.said .. TAG end
			helpers.assert_eq(lines, expected, case.name .. ": one line per read")
		end
	end)

	helpers.it("says what sqlite3 itself said about the file", function()
		local dir = RealStore.temp_dir()
		local db = dir .. "/metrics.sqlite"
		local handle = assert(io.open(db, "wb"))
		handle:write(("this is no database. "):rep(100))
		handle:close()
		local lines = complaints(function()
			local reader = helpers.fresh_module(Fixture.READER)
			helpers.assert_eq(read_nothing(reader, db), false)
			helpers.assert_eq(read_nothing(reader, dir .. "/absent.sqlite"), false)
		end)
		RealStore.remove(dir)
		helpers.assert_eq(RealStore.count(lines, "warn", "(SQLite command failed)."), READS)
		helpers.assert_eq(RealStore.count(lines, "warn", "(unable to open database file)."), READS)
	end)

	helpers.it("gives no row when no process can start", function()
		Fixture.with_answers(function() return false end, function(commands)
			helpers.assert_eq(read_nothing(helpers.fresh_module(Fixture.READER), DB), false)
			helpers.assert_eq(#commands, READS)
		end)
		Fixture.with_answers(function() end, function(commands)
			local reader = helpers.fresh_module(Fixture.READER)
			for _, path in ipairs({ "/db/metrics\0.sqlite", "", false }) do
				helpers.assert_eq(read_nothing(reader, path), false)
			end
			helpers.assert_eq(#commands, 0, "a path that names no file starts nothing")
		end)
	end)

	helpers.it("starts no process whose answer it could not decode", function()
		local reader = helpers.load_module_with_dependency(Fixture.READER, "core.text.engine.json", false)
		Fixture.with_answers(function() end, function(commands)
			helpers.assert_eq(read_nothing(reader, DB), false)
			helpers.assert_eq(#commands, 0)
		end)
	end)
end)

helpers.describe("an answer the reader does not trust", function()
	helpers.it("shows no application whose name or category is damaged, and says so", function()
		for _, case in ipairs({
			{ app_json = "{oops", category_json = "null", shown = nil,
				said = "SQLite app text is invalid; dashboard projection skipped." },
			{ app_json = '"editor"', category_json = "{oops", shown = "Unknown",
				said = "SQLite application category is invalid; manifest projection incomplete." },
			{ app_json = '"editor"', category_json = 5, shown = "Unknown",
				said = "SQLite application category is invalid; manifest projection incomplete." },
		}) do
			local answer = Fixture.accepted(Json.encode({ { date = DAY, app_json = case.app_json, category_json = case.category_json } }))
			local lines = complaints(function()
				Fixture.with_answers(answer_for("agg_app_day", answer), function()
					local manifest, complete = helpers.fresh_module(Fixture.READER).read_manifest(DB)
					helpers.assert_eq(complete, false)
					helpers.assert_eq(manifest[DAY] and manifest[DAY].editor.category, case.shown)
				end)
			end)
			helpers.assert_eq(lines, { "warn " .. case.said .. TAG })
		end
	end)

	helpers.it("skips a sequence it cannot name and keeps the next one", function()
		for _, damaged in ipairs({ "{oops", "5", "null" }) do
			local answer = Fixture.accepted(Json.encode({ { token_json = damaged, c = 9 },
				{ token_json = '"a"', c = 2, esrc_json = '{"hotstring":1,"llm":3,"macro":5}' } }))
			local lines = complaints(function()
				Fixture.with_answers(answer_for("ngram_chars", answer), function()
					local studio = helpers.fresh_module(Fixture.READER).read_studio_ngrams(DB)
					helpers.assert_eq(studio.c, { a = { c = 2, t = 0, e = 0, hs = 1, llm = 3, o = 5 } },
						"a row that does not say how many it stands for stands for itself")
				end)
			end)
			helpers.assert_eq(lines, { "warn SQLite n-gram token returned invalid JSON; token projection skipped." .. TAG })
		end
	end)

	helpers.it("refuses every old category when one names no application", function()
		local lines = complaints(function()
			Fixture.with_answers(function() return Fixture.accepted('[{"score_json":"\\"1\\"","category_json":"null"}]') end, function()
				helpers.assert_nil(helpers.fresh_module(Fixture.READER).read_legacy_category_scores(DB, "a"))
			end)
		end)
		helpers.assert_eq(lines, { "warn SQLite category metadata is invalid; dashboard projection refused." .. TAG })
	end)
end)

helpers.describe("the categories an older store kept", function()
	helpers.it("are those this device scored, with the category it gave", function()
		Fixture.with({ rows = {
			row("meta", { "app_score.editor", "-2" }), row("meta", { "app_score.browser", "1.5" }),
			row("meta", { "app-score.other", "3" }), row("meta", { "owner", "someone" }),
			row("agg_app_day", { "a", DAY, "editor", 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, "Work" }),
			row("agg_app_day", { "b", DAY, "editor", 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, "Zoo" }),
			row("agg_app_day", { "b", DAY, "browser", 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, "Zoo" }),
		} }, function(reader, db)
			helpers.assert_eq(reader.read_legacy_category_scores(db, "a"),
				{ editor = { type = "Work", score = -2 }, browser = { type = "Unknown", score = 1.5 } })
		end)
	end)

	helpers.it("are all refused when one has no name or no finite score", function()
		for key, score in pairs({ ["app_score."] = "1", ["app_score.low"] = "-1e999", ["app_score.high"] = "1e999",
			["app_score.none"] = "nan", ["app_score.word"] = "much" }) do
			Fixture.with({ rows = { row("meta", { "app_score.editor", "1" }), row("meta", { key, score }) } }, function(reader, db)
				helpers.assert_nil(reader.read_legacy_category_scores(db, "a"), key .. " = " .. score)
			end)
		end
		-- Every name is one, but the empty name.
		Fixture.with({ rows = { row("meta", { "app_score.mail", "1" }) } }, function(reader, db)
			helpers.assert_eq(reader.read_legacy_category_scores(db, "a"), { mail = { type = "Unknown", score = 1 } })
		end)
	end)
end)

helpers.describe("a read whose process may still be running", function()
	--- Reads the manifest twice, the first time losing the process that reads one
	--- table, and returns the tables of the media keys each read asked for.
	local function media_reads_after_losing(table_name)
		local asked, answers = {}, {}
		Fixture.with_answers(function(command)
			for _, name in ipairs({ "ngram_media_keys", "agg_app_day_media_hold" }) do
				if command:find("FROM " .. name, 1, true) then asked[#asked + 1] = name end
			end
			if #answers == 0 and command:find("FROM " .. table_name .. "[^%w_]") then return lost_process() end
		end, function(commands)
			local reader = helpers.fresh_module(Fixture.READER)
			for _ = 1, 2 do
				local before, from = #commands, #asked + 1
				local _, complete = reader.read_manifest(DB)
				answers[#answers + 1] = { complete = complete, media = table.concat(asked, " ", from), others = #commands - before }
			end
		end)
		return answers
	end

	helpers.it("is never asked for the media keys again, and the page is told they are missing", function()
		local both = "ngram_media_keys agg_app_day_media_hold"
		for _, case in ipairs({
			{ lost = "ngram_media_keys", first = "ngram_media_keys" }, { lost = "agg_app_day_media_hold", first = both },
		}) do
			local answers = media_reads_after_losing(case.lost)
			helpers.assert_eq(answers[1].media, case.first, case.lost)
			helpers.assert_eq(answers[1].complete, false, case.lost)
			helpers.assert_eq(answers[2].media, "", case.lost)
			helpers.assert_eq(answers[2].complete, false, case.lost)
			helpers.assert_true(answers[2].others > 10, "the other totals are still read")
		end
	end)

	helpers.it("does not hold the media keys back when it read something else", function()
		local answers = media_reads_after_losing("agg_app_day")
		helpers.assert_eq(answers[1].complete, false)
		helpers.assert_eq(answers[1].media, "ngram_media_keys agg_app_day_media_hold")
		helpers.assert_eq(answers[2].media, answers[1].media)
		helpers.assert_eq(answers[2].complete, true, "the next read is judged on its own")
	end)
end)
