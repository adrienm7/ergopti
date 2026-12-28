--- tests/unit/metrics/engine/aggregation/test_flush_values.lua

--- ==============================================================================
--- MODULE: Aggregate Flush Values
--- DESCRIPTION:
--- The values each statement of a flush is given for a row that lacks a figure,
--- a distribution that cannot be encoded, and the identity of a counted token.
--- What a statement does with them is the shared query catalogue's matter.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_aggregator = require("tests.support.metrics.aggregator_fixture")

local DAY, APP = "2026-11-04", "Editor"

--- Flushes one row and answers the values of the statements by query name.
--- @param prepare function Receives the empty batch.
--- @param answer integer|nil What the database answers; success by default.
--- @return table values { [query] = { values, … } }, table world, any result
local function flushed(prepare, answer)
	local values, kept, result = {}, nil, nil
	with_aggregator({}, function(aggregator, world)
		world.core.reset_batch()
		prepare(world.state.agg_batch)
		local Queries = require("metrics.engine.queries")
		local render = Queries.render
		Queries.render = function(name, dialect, given)
			values[name] = values[name] or {}
			table.insert(values[name], given)
			return render(name, dialect, given)
		end
		local db = { exec = function() return answer or 0 end, errmsg = function() return "disk full" end }
		local ok, outcome = pcall(aggregator.flush, db)
		Queries.render = render
		kept, result = world, { ok, outcome }
	end)
	return values, kept, result
end

--- The figures of a statement, without what names its row.
local function figures(given)
	local copy = {}
	for name, value in pairs(given) do copy[name] = value end
	for _, name in ipairs({ "device_id", "date", "app", "category" }) do copy[name] = nil end
	return copy
end

local COUNTED = { "chars", "pauses", "time_ms", "think_time_ms", "hs_chars", "llm_chars", "hs_triggers", "llm_triggers",
	"hs_suggested", "llm_suggested", "hs_input_chars", "llm_input_chars" }

helpers.describe("aggregate flush figures", function()
	helpers.it("adds typing without application time, and application time without typing", function()
		local values = flushed(function(batch)
			batch.app_day.row = { date = DAY, app = APP, chars = 7 }
			batch.app_time.row = { date = DAY, app = APP, ms = 900 }
		end)
		local typed, timed = figures(values["agg.app_day"][1]), figures(values["agg.app_day"][2])
		if typed.app_time_ms ~= 0 then typed, timed = timed, typed end
		local expected = { app_time_ms = 0 }
		for _, name in ipairs(COUNTED) do expected[name] = 0 end
		expected.app_time_ms = 900
		helpers.assert_eq(timed, expected)
		expected.app_time_ms, expected.chars = 0, 7
		helpers.assert_eq(typed, expected)
	end)

	helpers.it("gives a burst without a record speed zero, and keeps a decimal one", function()
		for given, expected in pairs({ [false] = 0, [412.5] = 412.5 }) do
			local values = flushed(function(batch)
				batch.bursts.row = { date = DAY, app = APP, max_cpm = given or nil }
			end)
			helpers.assert_eq(values["agg.burst"][1].max_cpm, expected)
		end
	end)

	helpers.it("names the first and last typed minute only when they are known", function()
		for given, expected in pairs({ [false] = "none", ["09:05"] = "09:05" }) do
			local values = flushed(function(batch)
				batch.chars_class.row = { date = DAY, app = APP, first_typed_min = given or nil, last_typed_min = given or nil }
			end)
			local row = values["agg.chars_class"][1]
			helpers.assert_eq({ row.first_typed_min or "none", row.last_typed_min or "none" }, { expected, expected })
		end
	end)
end)

helpers.describe("aggregate flush distributions", function()
	local function hourly(distribution)
		return function(batch) batch.hourly.row = { date = DAY, app = APP, hour = "09", c = 1, e_buckets = distribution } end
	end

	helpers.it("stores an absent distribution as an empty one, and a present one as it is", function()
		helpers.assert_eq(flushed(hourly(nil))["agg.hourly"][1].e_buckets_json, "{}")
		helpers.assert_eq(flushed(hourly({ ["500"] = 2 }))["agg.hourly"][1].e_buckets_json, '{"500":2}')
	end)

	helpers.it("stops the transaction on one it cannot encode, and keeps the row", function()
		helpers.with_stub_scope({ "hs.json" }, function()
			for _, encode in ipairs({ function() error("native refusal") end, function() return "" end,
				function() return nil end, function() return 5 end }) do
				with_aggregator({}, function(aggregator, world)
					world.core.reset_batch()
					hourly({ ["500"] = 2 })(world.state.agg_batch)
					local json = require("hs.json")
					local real = json.encode
					json.encode = encode
					local statements = 0
					local result = { pcall(aggregator.flush, { exec = function() statements = statements + 1; return 0 end }) }
					json.encode = real
					helpers.assert_eq(result, { false, "Cannot encode aggregate distribution" })
					helpers.assert_eq(statements, 0)
					helpers.assert_true(world.state.agg_batch.hourly.row ~= nil)
				end)
			end
		end)
	end)
end)

helpers.describe("aggregate flush tokens and refusals", function()
	helpers.it("reads a token's row from its identity, else from its key", function()
		local counted = { c = 3 }
		local values = flushed(function(batch)
			batch.ngram.ngram_words[DAY .. "\1" .. APP .. "\1word"] = counted
		end)
		local keyed = values["agg.ngram"][1]
		helpers.assert_eq({ keyed.table, keyed.date, keyed.app, keyed.token, keyed.c, keyed.td },
			{ "ngram_words", DAY, APP, "word", 3, 0 })
		values = flushed(function(batch)
			batch.ngram.ngram_words["1999-01-01\1Other\1other"] =
				{ c = 3, identity = { date = DAY, app = "A\1B", token = "to\1ken" } }
		end)
		local named = values["agg.ngram"][1]
		helpers.assert_eq({ named.date, named.app, named.token }, { DAY, "A\1B", "to\1ken" })
	end)

	helpers.it("keeps a refused token and shortcut, and hands on the database's words", function()
		local _, world, result = flushed(function(batch)
			batch.ngram.ngram_words[DAY .. "\1" .. APP .. "\1word"] = { c = 3 }
			batch.sc_ngram.ngram_shortcuts.row = { date = DAY, app = APP, token = "cmd+c", count = 1 }
		end, 1)
		helpers.assert_eq(result, { true, false })
		helpers.assert_true(next(world.state.agg_batch.ngram.ngram_words) ~= nil)
		helpers.assert_true(world.state.agg_batch.sc_ngram.ngram_shortcuts.row ~= nil)
		helpers.assert_eq(#world.logs, 2)
		for _, line in ipairs(world.logs) do helpers.assert_contains(line.text, ": disk full.") end
	end)

	helpers.it("names itself when called before the start", function()
		with_aggregator({ uninitialised = true }, function(aggregator, world)
			aggregator.flush({ exec = function() error("nothing may be written") end })
			helpers.assert_contains(world.logs[1].text, "'flush'")
		end)
	end)

	helpers.it("logs a refusal under the aggregator's name", function()
		with_aggregator({}, function(aggregator, world)
			local tag
			package.loaded["core.logger.engine.logger"].error = function(name) tag = name end
			world.core.reset_batch()
			world.state.agg_batch.kc_ngram.row = { date = DAY, app = APP, keycode = 1, count = 1 }
			aggregator.flush({ exec = function() return 1 end, errmsg = function() end })
			helpers.assert_eq(tag, "keystats.aggregator")
		end)
	end)
end)
