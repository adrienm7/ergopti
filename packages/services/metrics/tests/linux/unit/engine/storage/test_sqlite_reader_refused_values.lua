--- tests/unit/metrics/engine/storage/test_sqlite_reader_refused_values.lua

--- ==============================================================================
--- MODULE: What The Dashboard Reads From A Damaged Or Interrupted Store
--- DESCRIPTION:
--- A store the writer left in the middle of a transaction is refused with the
--- reason the user can act on, a damaged n-gram is left out alone, and the error
--- buckets of several devices add up.
--- ==============================================================================

package.loaded["tests.support.metrics.engine.storage.sqlite_reader_projection_fixture"] = nil
local Fixture = require("tests.support.metrics.engine.storage.sqlite_reader_projection_fixture")
local Store = require("tests.support.metrics.engine.storage.real_store")
local helpers, Json, with_stubbed_sqlite = Fixture.helpers, Fixture.Json, Fixture.with_stubbed_sqlite

local DB = "/db/metrics.sqlite"

helpers.describe("dashboard reader: a store it cannot read whole", function()
	helpers.it("names an interrupted write, which only the next start of the writer repairs", function()
		for _, case in ipairs({
			{ "Error: attempt to write a readonly database", "hot rollback journal awaiting the writer's recovery" },
			{ "Error: database is locked", "database is locked" },
		}) do
			local answer
			local lines = Store.logged(function()
				with_stubbed_sqlite(function() return { body = case[1], status = 1 } end, function(reader)
					answer = reader.read_legacy_category_scores(DB, "local")
				end)
			end)
			helpers.assert_nil(answer)
			helpers.assert_eq(Store.count(lines, "warn", "(" .. case[2] .. ")"), 1, case[1])
		end
	end)

	helpers.it("leaves out an n-gram whose text is damaged and keeps its neighbors", function()
		local ngrams
		local lines = Store.logged(function()
			with_stubbed_sqlite(function(sql)
				if not sql:find("FROM ngram_chars", 1, true) then return "[]" end
				local rows = {}
				for _, token in ipairs({ "{not json", "7", Json.encode("kept") }) do
					rows[#rows + 1] = { token_json = token, c = 4, td = 9, e = 1, esrc_json = "{}", source_rows = 1 }
				end
				return Json.encode(rows)
			end, function(reader) ngrams = reader.read_ngrams(DB) end)
		end)
		local tokens = {}
		for token in pairs(ngrams.c) do tokens[#tokens + 1] = token end
		helpers.assert_eq(tokens, { "kept" })
		helpers.assert_true(Store.count(lines, "warn", "invalid JSON; token projection skipped") >= 2)
	end)

	helpers.it("adds the error buckets of an hour once for each device that sent them", function()
		with_stubbed_sqlite(function(sql)
			if not sql:find("e_buckets", 1, true) or sql:find("min5", 1, true) then return "[]" end
			return Json.encode({
				{ date = "2026-01-02", app = "editor", hour = 9, c = 10, e = 3, em = 0, es = 0,
					e_buckets_json = '{"typo":2,"swap":"1"}', source_rows = 2 },
				{ date = "2026-01-02", app = "editor", hour = 9, c = 1, e = 1, em = 0, es = 0,
					e_buckets_json = '{"typo":1,"odd":"x"}', source_rows = 1 },
			})
		end, function(reader)
			local hours = reader.read_manifest(DB)["2026-01-02"].editor.hourly
			local bucket = hours[9] or hours["9"]
			helpers.assert_eq(bucket.e_buckets, { typo = 5, swap = 2, odd = 0 })
			helpers.assert_eq({ bucket.c, bucket.e }, { 11, 4 })
		end)
	end)
end)
