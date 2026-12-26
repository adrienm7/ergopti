--- tests/unit/metrics/engine/journal/ingest/test_ledger_cycle_writes.lua

--- ==============================================================================
--- MODULE: Ingest Cycle Cache Writes Tests
--- DESCRIPTION:
--- What one committed tick leaves in the cache, which refusal the log names when
--- it does not commit, and when the dashboards are told that counts changed.
---
--- FEATURES & RATIONALE:
--- 1. A missing row or revision shows as a count the dashboard never gets.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")

local turn = World.turn

--- Ingests one batch with what `before` arranges.
local function ingest(before, body)
	World.with(nil, function(manager, world)
		local heard = World.listening(manager)
		world.turns = { turn(30, "eof", { type = "shortcut" }, { type = "typing" }) }
		if before then before(world) end
		manager.ingest_once()
		body(world, heard, manager)
	end)
end

local function cyclic()
	local value = {}
	value.self = value
	return value
end

helpers.describe("ingest cycle: what a commit stores", function()
	helpers.it("stores each event, the walked context and a new revision", function()
		ingest(nil, function(world)
			local rev = require("metrics.engine.queries").render("meta.rev_bump", "native")
			for _, fragment in ipairs({ "INSERT shortcut 11", "INSERT typing 12", rev,
				"UPDATE meta SET value='{\"walked\":true}' WHERE key='ngram_ctx_json';" }) do
				helpers.assert_true(World.sent(world, fragment), fragment)
			end
			World.says(world, "debug Ingest cycle: 2 entry(ies), offset now 30.")
		end)
	end)

	helpers.it("stores an empty date when the journal has none", function()
		ingest(function()
			package.loaded["metrics.engine.journal.rotation"].get_date = function() return nil end
		end, function(world)
			helpers.assert_true(World.sent(world, "UPDATE meta SET value='' WHERE key='today_log_date';"))
		end)
	end)
end)

helpers.describe("ingest cycle: why a batch is rolled back", function()
	for _, case in ipairs({
		{ "BEGIN TRANSACTION;", "cannot begin ingest transaction: no space" },
		{ "INSERT shortcut", "cannot persist ingest event: no space" },
		{ "today_log_offset", "cannot persist today.log offset: no space" },
		{ "today_log_date", "cannot persist today.log date: no space" },
		{ "meta_rev", "cannot increment metrics revision: no space" },
		{ "ngram_ctx_json", "cannot persist n-gram context: no space" },
	}) do
		helpers.it("names the refused step: " .. case[2], function()
			ingest(function(world)
				local fragment = case[1]
				if fragment == "meta_rev" then
					fragment = require("metrics.engine.queries").render("meta.rev_bump", "native")
				end
				World.refuse(world, { fragment }, "no space")
			end, function(world)
				World.says(world, "error Ingest batch rolled back: " .. case[2] .. ".")
			end)
		end)
	end

	helpers.it("names the totals that stayed pending", function()
		ingest(function(world) world.aggregate_pending = true end, function(world)
			World.says(world, "Ingest batch rolled back: ")
			World.says(world, "aggregate flush left pending rows")
		end)
	end)

	helpers.it("rolls back and says so when the typing context cannot be encoded", function()
		ingest(function()
			local aggregator = package.loaded["metrics.engine.aggregator.aggregator"]
			local walk = aggregator.walk_typing
			aggregator.walk_typing = function(entry)
				walk(entry)
				aggregator.set_ngram_ctx(cyclic())
			end
		end, function(world, heard)
			World.says(world, "error Ingest batch rolled back: cannot encode n-gram context: ")
			helpers.assert_eq({ world.offset, heard.count }, { 0, 0 })
		end)
	end)

	helpers.it("drops an unencodable context instead of carrying half a batch", function()
		ingest(function(world)
			world.ctx = cyclic()
			World.refuse(world, { "COMMIT;" })
		end, function(world)
			helpers.assert_eq(world.ctx, {})
			helpers.assert_eq(world.ctx_resets, 1)
		end)
	end)

	helpers.it("says the log stays pending when a row cannot be built", function()
		ingest(function(world)
			world.turns = { turn(30, "eof", { type = "typing", poison = true }) }
		end, function(world)
			World.says(world, "error Cannot build the ingest batch; the log remains pending for retry.")
		end)
	end)
end)

helpers.describe("ingest cycle: who is told", function()
	for _, case in ipairs({
		{ "an empty journal", {} },
		{ "rows that store nothing", { turn(8, "eof", { type = "typing", mute = true }) } },
	}) do
		helpers.it("tells no dashboard about " .. case[1], function()
			World.with(nil, function(manager, world)
				local heard = World.listening(manager)
				world.turns = case[2]
				manager.ingest_once()
				helpers.assert_eq(heard.count, 0)
			end)
		end)
	end

	helpers.it("warns that a journal read did not commit", function()
		ingest(function(world) world.turns = { turn(30, "failed") } end, function(world)
			World.says(world, "warn Ingest skipped because today.log tail read did not commit.")
		end)
	end)

	helpers.it("warns that the ledger still waits for the committed batch", function()
		ingest(function(world) world.ledger_refused = true end, function(world, heard)
			World.says(world, "warn Ingest committed but data.sql append is pending retry.")
			helpers.assert_eq({ world.offset, heard.count }, { 30, 0 })
		end)
	end)
end)

helpers.describe("ingest cycle: an outbox that cannot be cleared", function()
	local CLEAR = "UPDATE meta SET value='' WHERE key='local_data_sql_outbox';"

	--- Publishes an older batch whose clearing the cache refuses.
	local function refused(fragments, body)
		ingest(function(world)
			world.rows.local_data_sql_outbox = { { value = "older batch" } }
			World.refuse(world, fragments, "no space")
		end, body)
	end

	for _, case in ipairs({
		{ "BEGIN TRANSACTION;", "cannot begin data.sql outbox clear: no space" },
		{ CLEAR, "cannot clear data.sql outbox: no space" },
		{ "COMMIT;", "cannot commit data.sql outbox clear: no space" },
	}) do
		helpers.it("reads nothing new and says why: " .. case[2], function()
			refused({ case[1] }, function(world)
				World.says(world, "error Cannot clear committed data.sql outbox: " .. case[2] .. ".")
				helpers.assert_eq(world.reads, 0)
			end)
		end)
	end

	helpers.it("names the clearing whose rollback was refused too", function()
		refused({ CLEAR, "ROLLBACK;" }, function(world)
			World.says(world, "error Data.sql outbox clear rollback failed: no space.")
		end)
	end)
end)
