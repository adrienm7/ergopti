--- tests/unit/metrics/engine/storage/test_sqlite_reader.lua
--- Regression coverage for the Linux read-only dashboard projection.

local helpers = require("tests.helpers")
local reader = helpers.load_module("metrics.engine.reader.sqlite_reader")

helpers.describe("keystats sqlite_reader", function()
  helpers.it("exports the manifest and split-range projection APIs", function()
    helpers.assert_true(type(reader.read_manifest) == "function")
    helpers.assert_true(type(reader.read_ngrams) == "function")
    helpers.assert_true(type(reader.read_range_split_today) == "function")
  end)

  helpers.it("returns stable empty contracts when SQLite is unavailable", function()
    local manifest = reader.read_manifest("", nil, nil, nil)
    local range = reader.read_range_split_today("", nil, nil, nil)
    helpers.assert_eq(type(manifest), "table")
    helpers.assert_eq(type(range.historical.c), "table")
    helpers.assert_eq(type(range.today), "table")
	helpers.assert_eq(type(range.historical.sc_kb), "table")
  end)

  helpers.it("uses read-only JSON queries and the canonical aggregate tables", function()
    -- modules/keystats/sqlite_reader, selected by a declaration unique to it.
    local src = assert(helpers.read_driver_unit("local function sql_quote("))
    -- The invocation is composed by metrics/engine/journal/sqlite_command.lua now
    -- (the script travels on stdin instead of through a file in /tmp), so the
    -- assertion follows the mechanism: the reader must still ask for JSON, and
    -- must still go through the audited builder to get it.
    helpers.assert_true(src:find("SqliteCommand.build", 1, true) ~= nil,
      "reader must compose its sqlite3 invocation through the audited builder")
    helpers.assert_true(src:find('flags = { "-readonly", "-json" }', 1, true) ~= nil,
      "reader must open readonly while retaining JSON output from sqlite3")
    -- The manifest SQL is the shared catalogue's, rendered by name, so the
    -- aggregate tables are asserted on the statements the reader renders.
    helpers.assert_true(src:find('Queries.render(name, "cli_json"', 1, true) ~= nil,
      "reader must render the manifest from the shared catalogue in the CLI dialect")
    local Queries = require("metrics.engine.queries")
    local app_day = Queries.render("manifest.app_day", "cli_json", { where = "" })
    helpers.assert_true(app_day:find("FROM agg_app_day", 1, true) ~= nil)
    helpers.assert_true(app_day:find("GROUP BY date, app", 1, true) ~= nil)
    -- The single-character table used to be the only one named here, in the
    -- source and in the reader alike. It is now reached through the code→table
    -- map, so the assertion follows the map — and covers all nine families
    -- rather than the one that happened to work.
    for _, table_name in ipairs({
      "ngram_chars", "ngram_bigrams", "ngram_trigrams", "ngram_quadgrams",
      "ngram_pentagrams", "ngram_hexagrams", "ngram_heptagrams",
      "ngram_words", "ngram_word_bigrams",
    }) do
      helpers.assert_true(src:find(table_name, 1, true) ~= nil,
        "reader must name '" .. table_name .. "' — eight of these nine were "
          .. "handed to the dashboard as permanently empty maps")
    end
	helpers.assert_true(src:find("FROM ngram_scancodes", 1, true) ~= nil,
	  "reader must expose persisted hardware scancodes to the heatmap")
	helpers.assert_true(src:find("source_count", 1, true) ~= nil,
	  "reader must retain hotstring/LLM provenance instead of dropping esrc_json")
  end)

  helpers.it("reads how often each word was typed, one day at a time, from a real store", function()
    if not os.execute("command -v sqlite3 > /dev/null 2>&1") then error("the sqlite3 command is needed", 0) end
    local words_reader = require("metrics.engine.reader.word_reader")
    local path = os.tmpname()
    os.remove(path)
    local script = assert(io.popen("sqlite3 '" .. path .. "'", "w"))
    script:write([[
      CREATE TABLE ngram_words (device_id TEXT, date TEXT, app TEXT, token TEXT, c INTEGER);
      INSERT INTO ngram_words VALUES ('a','2026-01-01','x','avant',1),('a','2026-01-02','x','bonjour',2),
        ('b','2026-01-02','y','bonjour',3),('a','2026-01-02','x','été',9),('a','2026-01-02','x','l''été !',1),
        ('a','2026-01-03','x','demain',4),('a','2026-01-03','x','abîmé','4oops');
    ]])
    script:close()
    local days = words_reader.days(path, "2026-01-02")
    local words = {}
    for _, row in ipairs(words_reader.of_day(path, "2026-01-02")) do words[row[1]] = row[2] end
    local last = words_reader.of_day(path, "2026-01-03")
    os.remove(path)
    helpers.assert_eq(table.concat(days, " "), "2026-01-03 2026-01-02")
    helpers.assert_eq(words["bonjour"], 5, "every device and application")
    helpers.assert_eq(words["été"], nil, "too short to be completed")
    helpers.assert_eq(words["l'été !"], 1)
    helpers.assert_eq(#last, 1, "a count that is no number")
    helpers.assert_eq(words_reader.days(path, "2026-01-02"), nil, "no store, no answer")
  end)
end)
