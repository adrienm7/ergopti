--- tests/unit/metrics/engine/storage/test_unfinished_cache_start.lua

--- ==============================================================================
--- MODULE: Regression - a cache left unfinished still gets the whole history back
--- DESCRIPTION:
--- Only an absent cache file was replayed from data.sql. One left empty, or
--- stopped between its tables and the record of its replay, was taken for a full
--- one: the earlier days left the statistics, and the rows of today.log were
--- written a second time to data.sql.
---
--- FEATURES & RATIONALE:
--- 1. Real files and SQLite; a start ends at the statement a case names.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.purge_ledger_world")

local FIRST, SECOND, THIRD = "firstdayword", "seconddayword", "thirdword"
local REPLAYING = "Replaying the local ledger"

local function cache_path(world) return world.temporary .. "/cache-a/" .. world.ids.a .. "/db.sqlite" end

--- Rewrites the cache file.
local function write_cache(world, bytes)
	local file = assert(io.open(cache_path(world), "wb"))
	assert(file:write(bytes))
	assert(file:close())
end

--- A device with one row of an earlier day and one still in today.log.
local function with_history(body)
	World.with(function(world)
		world.run({ steps = { { "type", rows = { World.row(World.LATER, FIRST) } }, { "rollover" },
			{ "type", rows = { World.row(World.LATER, SECOND) } } } })
		body(world)
	end)
end

--- How often data.sql holds each word as a typed text.
local function stored(world, ...)
	local counts = {}
	for index, word in ipairs({ ... }) do
		local _, count = world.ledger():gsub("'" .. word .. "'", "")
		counts[index] = count
	end
	return counts
end

local function replayed(outcome) return table.concat(outcome.logs, "\n"):find(REPLAYING, 1, true) ~= nil end

--- Checks that two starts and one more row leave each row once, everywhere.
local function assert_whole(world)
	helpers.assert_eq(world.run({}).rows, { FIRST, SECOND }, "the rows of the store")
	helpers.assert_eq(stored(world, FIRST, SECOND), { 1, 1 }, "the rows of data.sql")
	local typed = world.run({ steps = { { "type", rows = { World.row(World.LATER, THIRD) } } } })
	helpers.assert_eq({ typed.rows, replayed(typed) }, { { FIRST, SECOND, THIRD }, false })
	helpers.assert_eq(world.run({}).rows, { FIRST, SECOND, THIRD })
	helpers.assert_eq(stored(world, FIRST, SECOND, THIRD), { 1, 1, 1 })
end

helpers.describe("a start over an unfinished cache", function()
	helpers.it("replays the history into an empty file", function()
		with_history(function(world)
			write_cache(world, "")
			assert_whole(world)
		end)
	end)

	for name, stop in pairs({
		["before its first table"] = { stop_before = "CREATE TABLE IF NOT EXISTS meta" },
		["in the middle of its tables"] = { cut_before = "CREATE TABLE IF NOT EXISTS ngram_scancodes" },
		["before the end of its tables is marked"] = { cut_before = "INSERT OR IGNORE INTO meta (key, value) VALUES ('schema_version'" },
		["once its tables exist"] = { stop_after = "CREATE TABLE IF NOT EXISTS ngram_scancodes" },
		["before its replay is recorded"] = { stop_before = "local_ledger_replay" },
		["once its replay is recorded"] = { stop_after = "VALUES('local_ledger_replay'" },
		["during its replay"] = { stop_after = FIRST },
		["before the position of its replay is recorded"] = { stop_before = " WHERE key='today_log_offset'" },
		["before the end of its replay is recorded"] = { stop_before = "DELETE FROM meta WHERE key='local_ledger_replay'" },
	}) do
		helpers.it("gets the history back after a start stopped " .. name, function()
			with_history(function(world)
				world.lose_cache()
				helpers.assert_eq(world.run(stop).stopped, true, "the start is stopped there")
				assert_whole(world)
			end)
		end)
	end

	helpers.it("gets the history back when the file went while the metrics were off", function()
		with_history(function(world)
			local outcome = world.run({ steps = { { "lose_cache_while_off" } } })
			helpers.assert_eq({ outcome.rows, stored(world, FIRST, SECOND) }, { { FIRST, SECOND }, { 1, 1 } })
			assert_whole(world)
		end)
	end)
end)

helpers.describe("a start over a full cache", function()
	helpers.it("replays nothing and writes nothing twice", function()
		with_history(function(world)
			local before = world.ledger()
			for _ = 1, 2 do
				local outcome = world.run({})
				helpers.assert_eq({ outcome.rows, replayed(outcome) }, { { FIRST, SECOND }, false })
			end
			helpers.assert_eq(world.ledger(), before)
		end)
	end)
end)
