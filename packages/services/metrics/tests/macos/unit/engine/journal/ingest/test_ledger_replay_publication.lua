--- tests/unit/metrics/engine/journal/ingest/test_ledger_replay_publication.lua

--- ==============================================================================
--- MODULE: Replay Publication Tests
--- DESCRIPTION:
--- What a finished replay of the local ledger publishes, and what stays as it
--- was when the cache refuses one step of that publication.
---
--- FEATURES & RATIONALE:
--- 1. A replay marked done without its cursor or its next id counts rows twice
---    or drops the new ones as duplicates.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")
local Recovery = require("tests.support.metrics.log_manager_recovery_world")

local OFFSET = "UPDATE meta SET value='%s' WHERE key='today_log_offset';"
local DATE = "UPDATE meta SET value='%s' WHERE key='today_log_date';"
local FINISHED = "DELETE FROM meta WHERE key='local_ledger_replay';"

--- Starts over a fresh cache whose replay answers `cursor`.
local function replay(cursor, before, body)
	World.with(function(world)
		Recovery.replaying(world, 0)
		world.cursor = cursor
		if before then before(world) end
	end, body)
end

local function next_id()
	return package.loaded["metrics.engine.journal.sqlite_writer"].get_next_event_id()
end

--- Fails the replay at start and lets the next tick finish it, so the case can
--- read the statements of the publication.
local function published(cursor, before, body)
	World.with(function(world)
		Recovery.replaying(world, 0)
		world.cursor = cursor
		world.steps = { function() return "failed", "locked" end }
		if before then before(world) end
	end, function(manager, world)
		world.db.sql = {}
		manager.ingest_once()
		body(world, manager)
	end)
end

helpers.describe("a finished replay", function()
	helpers.it("publishes the cursor, the date and the context of the ledger", function()
		published({ offset = 90, date = "2026-03-05" }, function(world) world.ctx = { kept = true } end,
			function(world, manager)
				for _, statement in ipairs({ OFFSET:format("90"), DATE:format("2026-03-05"),
					"UPDATE meta SET value='{\"kept\":true}' WHERE key='ngram_ctx_json';", FINISHED }) do
					helpers.assert_true(World.sent(world, statement), statement .. " in " .. World.sql(world))
				end
				helpers.assert_eq({ world.offset, manager.ledger_for_rewrite().is_idle() }, { 90, true })
			end)
	end)

	helpers.it("publishes the start of an empty day when the ledger has no cursor", function()
		published({}, nil, function(world)
			helpers.assert_true(World.sent(world, OFFSET:format("0")), World.sql(world))
			helpers.assert_true(World.sent(world, DATE:format("")), World.sql(world))
			helpers.assert_eq(world.offset, 0)
		end)
	end)

	for _, case in ipairs({ { "no row", {} }, { "a row without an id", { {} } } }) do
		helpers.it("numbers the first event 1 when the ledger holds " .. case[1], function()
			replay({}, function(world) world.rows["SELECT MAX(id) AS max_id FROM ("] = case[2] end,
				function() helpers.assert_eq(next_id(), 1) end)
		end)
	end

	helpers.it("says when it cannot be marked finished, and stays owed", function()
		replay({ offset = 5 }, function(world) world.refuse = FINISHED end, function(manager, world)
			World.says(world, "error The finished ledger replay could not be marked")
			helpers.assert_eq(manager.ledger_for_rewrite().is_idle(), false)
		end)
	end)
end)

--- A publication refused by what `before` arranges keeps the replay owed.
local function kept(before, cause)
	published({ offset = 90 }, before, function(world, manager)
		World.says(world, "error Replay metadata publication refused: ")
		World.says(world, cause)
		helpers.assert_eq(World.sent(world, FINISHED), false)
		helpers.assert_eq({ world.offset, next_id() }, { 0, 10 })
		helpers.assert_true(World.sent(world, "ROLLBACK;"), World.sql(world))
	end)
end

helpers.describe("a refused replay publication", function()
	for _, case in ipairs({
		{ "today_log_offset", "cannot publish the replayed cursor" },
		{ "today_log_date", "cannot publish the replayed date" },
		{ "ngram_ctx_json';", "cannot publish the replayed context" },
		{ "COMMIT;", "cannot commit replay publication" },
		{ "BEGIN TRANSACTION;", "cannot begin replay publication" },
	}) do
		helpers.it("keeps the replay owed: " .. case[2], function()
			kept(function(world) world.refuse = case[1] end, case[2])
		end)
	end

	helpers.it("keeps the replay owed when the next id cannot be stored", function()
		kept(function(world) world.counter_refused = true end, "cannot publish the replayed event id")
	end)

	for _, refused in ipairs({ false, true }) do
		helpers.it((refused and "says" or "does not say") .. " that the rollback is pending", function()
			published({ offset = 90 }, function(world)
				World.refuse(world, { "today_log_date", refused and "ROLLBACK;" or "today_log_date" })
			end, function(world)
				helpers.assert_eq(World.count(world, "error Replay publication rollback remains pending."),
					refused and 1 or 0)
			end)
		end)
	end

	helpers.it("publishes nothing when the typing context cannot be encoded", function()
		published({ offset = 90 }, function(world)
			local cyclic = {}
			cyclic.self = cyclic
			world.ctx = cyclic
		end, function(world)
			World.says(world, "error Cannot encode the replayed typing context")
			helpers.assert_eq(World.sent(world, FINISHED), false)
			helpers.assert_eq({ world.offset, next_id() }, { 0, 10 })
		end)
	end)
end)
