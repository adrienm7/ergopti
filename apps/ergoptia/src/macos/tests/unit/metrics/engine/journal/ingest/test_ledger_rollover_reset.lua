--- tests/unit/metrics/engine/journal/ingest/test_ledger_rollover_reset.lua

--- ==============================================================================
--- MODULE: Rollover Cache Reset Tests
--- DESCRIPTION:
--- What the cache reset of a day rotation stores, and what a refused one leaves.
---
--- FEATURES & RATIONALE:
--- 1. A half reset cursor reads the new day from the old offset and loses keys.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")

local RECEIPT = { path = "/p", resolved = "/p", dev = 1, ino = 2, offset = 40, batch = "b" }
local PENDING = "error Rollover cache reset remains pending: "

--- Hands the manager's own reset to the case, as the journal does.
local function reset(before, body)
	World.with(nil, function(manager, world)
		helpers.assert_eq(manager.day_rollover(), true)
		world.db.sql = {}
		world.ctx = { live = true }
		world.rows["key='ngram_ctx_json'"] = { { value = '{"stored":true}' } }
		local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
		aggregator.settle_contexts = function()
			world.settled_ctx = world.ctx
			return not world.settle_refused
		end
		if before then before(world) end
		local resets = world.batch_resets
		body(world.reset("2026-03-05", RECEIPT), world, manager, world.batch_resets - resets)
	end)
end

helpers.describe("a committed rollover reset", function()
	helpers.it("settles the stored context when memory holds none, as after a restart", function()
		reset(function(world) world.ctx = {} end, function(done, world)
			helpers.assert_eq({ done, world.settled_ctx }, { true, { stored = true } })
		end)
	end)

	helpers.it("settles the words in memory and records which rotation it was", function()
		reset(nil, function(done, world, manager, batch_resets)
			helpers.assert_eq({ done, batch_resets }, { true, 1 })
			helpers.assert_eq(world.settled_ctx, { live = true })
			local statement = world.db.sql
			local receipt
			for _, sql in ipairs(statement) do
				if sql:find("rollover_settlement_receipt", 1, true) and sql:find("INSERT", 1, true) then receipt = sql end
			end
			helpers.assert_true(receipt:match("^INSERT OR REPLACE INTO meta%(key,value%) VALUES%("
				.. "'rollover_settlement_receipt','%[.*%]'%);$") ~= nil, receipt)
			helpers.assert_eq(manager.ledger_for_rewrite().is_idle(), true)
		end)
	end)
end)

--- A refused reset names its cause and keeps the live context.
local function refused(cause, before, body)
	reset(before, function(done, world, manager, batch_resets)
		helpers.assert_eq(done, false)
		World.says(world, PENDING .. cause)
		helpers.assert_eq({ world.ctx, batch_resets }, { { live = true }, 1 })
		if body then body(world, manager) end
	end)
end

local function refusing(fragment)
	return function(world) World.refuse(world, { fragment }, "no space") end
end

helpers.describe("a refused rollover reset", function()
	for _, case in ipairs({
		{ "BEGIN TRANSACTION;", "cannot begin rollover reset: no space" },
		{ "rollover_settlement_receipt',", "cannot record rollover identity: no space" },
		{ "today_log_offset", "cannot reset rollover offset: no space" },
		{ "today_log_date", "cannot reset rollover date: no space" },
		{ "SET value='{}'", "cannot reset rollover context: no space" },
		{ "COMMIT;", "cannot commit rollover reset: no space" },
	}) do
		helpers.it("says which step was refused: " .. case[2], function()
			refused(case[2], refusing(case[1]))
		end)
	end

	helpers.it("says when the revision cannot move", function()
		local rev = require("metrics.engine.queries").render("meta.rev_bump", "native")
		refused("cannot increment metrics revision: no space", refusing(rev))
	end)

	helpers.it("refuses a receipt it cannot record the identity of", function()
		reset(function()
			local json = require("hs.json")
			local encode = json.encode
			json.encode = function(value, ...)
				if value[6] == RECEIPT.batch then error("cannot encode", 0) end
				return encode(value, ...)
			end
		end, function(done, world)
			helpers.assert_eq({ done, #world.db.sql }, { false, 0 })
		end)
	end)

	helpers.it("rolls nothing back when nothing began", function()
		refused("cannot begin rollover reset", refusing("BEGIN TRANSACTION;"), function(world)
			helpers.assert_eq(World.sent(world, "ROLLBACK;"), false)
		end)
	end)

	helpers.it("waits for the SQL outbox to be empty", function()
		refused("rollover reset requires an empty SQL outbox.", function(world)
			world.rows.local_data_sql_outbox = { { value = "batch" } }
		end)
	end)
end)

helpers.describe("a rollover reset that keeps the old day", function()
	helpers.it("refuses a stored context that is not a table", function()
		refused("", function(world) world.rows["key='ngram_ctx_json'"] = { { value = "5" } } end,
			function(world)
				World.says(world, "cannot restore rollover context")
				helpers.assert_nil(world.settled_ctx)
			end)
	end)

	for _, case in ipairs({
		{ "cannot settle rollover context", function(world) world.settle_refused = true end },
		{ "cannot flush rollover context", function(world) world.aggregate_pending = true end },
	}) do
		helpers.it("keeps the old day when it " .. case[1], function()
			refused("", case[2], function(world) World.says(world, case[1]) end)
		end)
	end

	helpers.it("quarantines the cache it cannot roll back", function()
		local quarantined = 0
		refused("cannot reset rollover offset", function(world)
			World.refuse(world, { "today_log_offset", "ROLLBACK;" }, "no space")
			package.loaded["metrics.engine.journal.sqlite_writer"].quarantine_db = function()
				quarantined = quarantined + 1
			end
		end, function(world)
			World.says(world, "error Rollover reset rollback failed: no space.")
			helpers.assert_eq(quarantined, 1)
		end)
	end)

	helpers.it("refuses to schedule a replay the cache will not remember", function()
		refused("", function(world)
			world.rows.aggregate_cache_revision = { { value = "5" } }
			World.refuse(world, { "local_ledger_replay" })
		end, function(world) World.says(world, "cannot schedule complete ledger replay") end)
	end)
end)
