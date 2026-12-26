--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_counters.lua

--- ==============================================================================
--- MODULE: Daily Counters, N-grams And The Machine's Day
--- DESCRIPTION:
--- The application-day counters, the n-gram and scancode counts and the
--- machine's own day, written to a real database: which fields count, what a
--- row that counts nothing does, and how the day is read back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")
local Json = require("core.text.engine.json")

local DEVICE = Store.DEVICE
local DAY = "2026-10-15"

local function with_writer(body)
	Store.with({ mode = Store.MODES[#Store.MODES] }, body)
end

local APP_DAY_FIELDS = { "chars", "time_ms", "app_time_ms", "hs_chars", "hs_triggers", "hs_input_chars",
	"llm_chars", "llm_triggers", "llm_input_chars", "hs_suggested", "llm_suggested" }

local function app_day(db, field)
	return Store.value(db, "SELECT " .. field .. " FROM agg_app_day;")
end

helpers.describe("metrics writer: the application-day counters", function()
	for _, field in ipairs(APP_DAY_FIELDS) do
		helpers.it("adds " .. field .. " and no other counter", function()
			with_writer(function(writer, db)
				helpers.assert_eq(writer.upsert_app_day(DEVICE, DAY, "kate", { [field] = 3.9 }), true)
				helpers.assert_eq(writer.upsert_app_day(DEVICE, DAY, "kate", { [field] = 2 }), true)
				for _, other in ipairs(APP_DAY_FIELDS) do
					helpers.assert_eq(app_day(db, other), other == field and "5" or "0", other)
				end
				helpers.assert_eq(Store.value(db, "SELECT device_id || date || app || pauses || think_time_ms FROM agg_app_day;"),
					DEVICE .. DAY .. "kate00")
			end)
		end)
	end

	helpers.it("writes no row for fields that count nothing", function()
		with_writer(function(writer, db)
			for _, fields in ipairs({ {}, { chars = 0 }, { chars = -3 }, { chars = "4" }, { unknown = 7 },
				{ pauses = 4 } }) do
				helpers.assert_nil(writer.upsert_app_day(DEVICE, DAY, "kate", fields))
			end
			helpers.assert_nil(writer.upsert_app_day(DEVICE, DAY, "kate", nil))
			helpers.assert_nil(writer.upsert_app_day(DEVICE, DAY, "kate", "chars"))
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM agg_app_day;"), "0")
			writer.close_db()
			helpers.assert_nil(writer.upsert_app_day(DEVICE, DAY, "kate", { chars = 1 }))
		end)
	end)
end)

helpers.describe("metrics writer: n-grams and scancodes", function()
	helpers.it("adds the counts, delays, errors and sources of each token in its own table", function()
		with_writer(function(writer, db)
			local group = { th = { c = 4.9, td = 300, cd = 3, e = 1, sources = { manual = 3, hotstring = 1.9, none = 0 } },
				he = 2 }
			helpers.assert_eq(writer.upsert_ngrams(DEVICE, DAY, "kate", group, "ngram_bigrams"), true)
			helpers.assert_eq(writer.upsert_ngrams(DEVICE, DAY, "kate", group, "ngram_bigrams"), true)
			helpers.assert_eq(Store.sql(db, "SELECT token, c, td, cd, e FROM ngram_bigrams ORDER BY token;"),
				"he|4|0|0|0\nth|8|600|6|2\n")
			helpers.assert_eq(Json.decode(Store.value(db, "SELECT esrc_json FROM ngram_bigrams WHERE token='th';")),
				{ manual = 6, hotstring = 2 })
			helpers.assert_eq(Store.value(db, "SELECT esrc_json FROM ngram_bigrams WHERE token='he';"), "{}")
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM ngram_chars;"), "0")
			helpers.assert_eq(writer.upsert_ngrams(DEVICE, DAY, "kate", { a = 1 }), true)
			helpers.assert_eq(Store.value(db, "SELECT token || ':' || c FROM ngram_chars;"), "a:1", "the default table")
		end)
	end)

	helpers.it("writes each of the nine families and names no other table", function()
		with_writer(function(writer, db)
			local names = {}
			for name in pairs(writer.NGRAM_TABLES) do names[#names + 1] = name end
			table.sort(names)
			helpers.assert_eq(#names, 9)
			for _, name in ipairs(names) do
				helpers.assert_eq(writer.upsert_ngrams(DEVICE, DAY, "kate", { x = 1 }, name), true, name)
				helpers.assert_eq(Store.value(db, "SELECT c FROM " .. name .. ";"), "1", name)
			end
			local lines = Store.logged(function()
				helpers.assert_nil(writer.upsert_ngrams(DEVICE, DAY, "kate", { x = 1 }, "meta"))
				helpers.assert_nil(writer.upsert_ngrams(DEVICE, DAY, "kate", { x = 1 }, "ngram_scancodes"))
			end)
			helpers.assert_eq(Store.count(lines, "error", "is not an n-gram table"), 2)
		end)
	end)

end)

helpers.describe("metrics writer: n-grams that count nothing, and physical keys", function()
	helpers.it("writes nothing for a group that counts nothing", function()
		with_writer(function(writer, db)
			for _, group in ipairs({ {}, { a = 0 }, { a = -1 }, { a = "2" }, { a = { c = 0 } } }) do
				helpers.assert_nil(writer.upsert_ngrams(DEVICE, DAY, "kate", group))
			end
			helpers.assert_nil(writer.upsert_ngrams(DEVICE, DAY, "kate", "th"))
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM ngram_chars;"), "0")
			writer.close_db()
			helpers.assert_nil(writer.upsert_ngrams(DEVICE, DAY, "kate", { a = 1 }))
		end)
	end)

	helpers.it("composes a no-op, never a refusal, for a structurally sound empty group", function()
		with_writer(function(writer)
			local function statement(group)
				return writer.derived_statement("ngrams", DEVICE, DAY, "kate", group, "ngram_chars")
			end
			helpers.assert_eq(statement({}), "")
			helpers.assert_eq(statement({ a = 0 }), "")
			helpers.assert_eq(statement({ a = { c = 0, td = 0, cd = 0, e = 1, sources = { manual = 0 } } }), "")
			helpers.assert_eq(statement({ a = { c = 0, e = 1.5 } }), "")
			-- What could not have come from a walk is refused, not silently dropped.
			local broken = { { [1] = 0 }, { a = -1 }, { a = "0" }, { a = { c = 0, sources = "manual" } },
				{ a = { c = 0, td = -1 } }, { a = { c = 0, cd = "x" } }, { a = { c = 0, e = 0 / 0 } },
				{ a = { c = 0, e = math.huge } }, { a = { c = 0, sources = { [2] = 1 } } },
				{ a = { c = 0, sources = { manual = -1 } } }, { a = { c = 0, sources = { manual = "1" } } } }
			for index, group in ipairs(broken) do helpers.assert_nil(statement(group), "group " .. index) end
			helpers.assert_nil(writer.derived_statement("app_day", DEVICE, DAY, "kate", { chars = 0 }))
			helpers.assert_true(type(writer.derived_statement("app_day", DEVICE, DAY, "kate", { chars = 1 })) == "string")
			helpers.assert_throws(function() writer.derived_statement("nope", DEVICE, {}) end)
		end)
	end)

	helpers.it("keeps a single delay-free source and the first key code", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_ngrams(DEVICE, DAY, "kate", { a = { c = 1, sources = { manual = 1 } } }), true)
			helpers.assert_eq(Store.value(db, "SELECT esrc_json FROM ngram_chars;"), '{"manual":1}')
			helpers.assert_eq(writer.upsert_scancodes(DEVICE, DAY, "kate", { [1] = 1 }), true)
			helpers.assert_eq(Store.sql(db, "SELECT scancode, c FROM ngram_scancodes;"), "1|1\n")
		end)
	end)

	helpers.it("adds the presses of each physical key code", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_scancodes(DEVICE, DAY, "kate", { [30] = 2, ["58"] = 1 }), true)
			helpers.assert_eq(writer.upsert_scancodes(DEVICE, DAY, "kate", { [30] = 3 }), true)
			helpers.assert_eq(Store.sql(db, "SELECT scancode, c FROM ngram_scancodes ORDER BY scancode;"), "30|5\n58|1\n")
		end)
	end)

	helpers.it("answers success without a row for a map that names no pressed key", function()
		with_writer(function(writer, db)
			for _, map in ipairs({ {}, { [0] = 3 }, { [-1] = 3 }, { a = 3 }, { [30] = 0 }, { [30] = "3" } }) do
				helpers.assert_eq(writer.upsert_scancodes(DEVICE, DAY, "kate", map), true)
			end
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM ngram_scancodes;"), "0")
			helpers.assert_nil(writer.upsert_scancodes(DEVICE, DAY, "kate", nil))
			writer.close_db()
			helpers.assert_nil(writer.upsert_scancodes(DEVICE, DAY, "kate", { [30] = 1 }))
		end)
	end)
end)

local FIELDS = { "wifi_changes", "space_switches", "battery_sum", "battery_count", "battery_min", "battery_max",
	"audio_muted_ms", "locked_ms", "sleep_ms", "awake_ms", "passive_count", "night_wake_count" }

local function day(scale)
	local out = { date = DAY }
	for index, field in ipairs(FIELDS) do out[field] = index * scale end
	return out
end

helpers.describe("metrics writer: the machine's own day", function()
	helpers.it("replaces the day with the running total and reads it back", function()
		with_writer(function(writer)
			helpers.assert_eq(writer.upsert_system_day(DEVICE, day(1)), true)
			helpers.assert_eq(writer.upsert_system_day(DEVICE, day(10)), true)
			local read, accepted = writer.read_system_day(DEVICE, DAY)
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(read, day(10))
		end)
	end)

	helpers.it("reads an unsampled battery as no bounds and no samples", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.upsert_system_day(DEVICE, { date = DAY, locked_ms = 5.9 }), true)
			helpers.assert_eq(Store.value(db, "SELECT coalesce(battery_sum,'N') || coalesce(battery_count,'N')"
				.. " || coalesce(battery_min,'N') || coalesce(battery_max,'N') FROM agg_system_day;"), "NNNN")
			local read, accepted = writer.read_system_day(DEVICE, DAY)
			helpers.assert_eq(accepted, true)
			local expected = { date = DAY }
			for _, field in ipairs(FIELDS) do expected[field] = 0 end
			expected.locked_ms, expected.battery_min, expected.battery_max = 5, nil, nil
			helpers.assert_eq(read, expected)
		end)
	end)

	helpers.it("answers absent for a day or a device that has no row", function()
		with_writer(function(writer)
			helpers.assert_eq(writer.upsert_system_day(DEVICE, day(1)), true)
			for _, key in ipairs({ { DEVICE, "2026-10-16" }, { "other", DAY }, { DEVICE .. "' OR '1'='1", DAY },
				{ DEVICE, DAY .. "' OR '1'='1" } }) do
				local read, accepted = writer.read_system_day(key[1], key[2])
				helpers.assert_nil(read)
				helpers.assert_eq(accepted, true)
			end
		end)
	end)

end)

helpers.describe("metrics writer: a day that cannot be written or read", function()
	helpers.it("refuses an unnamed day or device, and a closed store", function()
		with_writer(function(writer, db)
			for _, key in ipairs({ { "", DAY }, { DEVICE, "" }, { 7, DAY }, { DEVICE, 7 }, { nil, DAY }, { DEVICE } }) do
				local read, accepted = writer.read_system_day(key[1], key[2])
				helpers.assert_nil(read)
				helpers.assert_eq(accepted, false)
			end
			helpers.assert_nil(writer.upsert_system_day(DEVICE, { date = "" }))
			helpers.assert_nil(writer.upsert_system_day(DEVICE, {}))
			helpers.assert_nil(writer.upsert_system_day(DEVICE, { date = 20261015 }))
			helpers.assert_nil(writer.upsert_system_day(DEVICE, "day"))
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM agg_system_day;"), "0")
			writer.close_db()
			helpers.assert_nil(writer.upsert_system_day(DEVICE, day(1)))
			helpers.assert_eq({ writer.read_system_day(DEVICE, DAY) }, { nil, false })
		end)
	end)

	helpers.it("replaces every duration and count a row leaves out with zero", function()
		with_writer(function(writer)
			helpers.assert_eq(writer.upsert_system_day(DEVICE, day(3)), true)
			helpers.assert_eq(writer.upsert_system_day(DEVICE, { date = DAY }), true)
			local read, accepted = writer.read_system_day(DEVICE, DAY)
			local expected = { date = DAY }
			for _, field in ipairs(FIELDS) do expected[field] = 0 end
			expected.battery_min, expected.battery_max = nil, nil
			helpers.assert_eq({ read, accepted }, { expected, true })
		end)
	end)

	for _, damage in ipairs({ "locked_ms = 'twelve'", "battery_min = 'low'", "awake_ms = X'00'",
		"sleep_ms = CAST(X'FF22' AS TEXT)" }) do
		helpers.it("refuses a stored day holding " .. damage .. " rather than inventing a value", function()
			with_writer(function(writer, db)
				helpers.assert_eq(writer.upsert_system_day(DEVICE, day(1)), true)
				Store.sql(db, "UPDATE agg_system_day SET " .. damage .. ";")
				local read, accepted = writer.read_system_day(DEVICE, DAY)
				helpers.assert_nil(read)
				helpers.assert_eq(accepted, false)
			end)
		end)
	end
end)
