--- tests/unit/metrics/engine/journal/test_log_manager_ingest.lua

--- ==============================================================================
--- MODULE: Ingest And Day Rotation Outcome Tests
--- DESCRIPTION:
--- What an ingest tick commits, publishes and forgets for each journal read and
--- each refusal, and when the day rotation may retire today.log.
---
--- FEATURES & RATIONALE:
--- 1. The outcome is read at the ports: statements, offset, ledger and listeners.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_manager = require("tests.unit.metrics.engine.journal.manager_fixture")

local function turn(offset, status, ...)
	local items = {}
	for index, entry in ipairs({ ... }) do items[index] = { entry = entry, raw = "row" } end
	return { items, offset, status or "eof" }
end

local function joined(world) return table.concat(world.db.sql, "\n") end

local function listening(manager)
	local heard = { count = 0 }
	manager.on_ingest_done(function() heard.count = heard.count + 1 end)
	return heard
end





-- ===============================
-- ===============================
-- ======= 1/ Ingest Tick ========
-- ===============================
-- ===============================

helpers.describe("ingest tick: a committed batch", function()
	helpers.it("stores, totals and publishes the rows once, then tells the listeners", function()
		with_manager(function(manager, world)
			local heard = listening(manager)
			world.turns = { turn(30, "eof", { type = "typing" }, { type = "app_switch" },
				{ type = "window_switch" }, { type = "system_event" }, { type = "shortcut" }) }
			manager.ingest_once()
			helpers.assert_eq(world.walked, { "walk_typing:typing", "walk_app_switch:app_switch",
				"walk_window_switch:window_switch", "walk_system_event:system_event" })
			helpers.assert_eq(world.offset, 30)
			local sql = joined(world)
			for _, fragment in ipairs({ "BEGIN TRANSACTION;\nINSERT typing 11\n", "INSERT shortcut 15",
				"SET value='30' WHERE key='today_log_offset'", "SET value='2026-03-04' WHERE key='today_log_date'",
				"WHERE key='ngram_ctx_json'", "COMMIT;" }) do
				helpers.assert_true(sql:find(fragment, 1, true) ~= nil, fragment)
			end
			helpers.assert_eq(#world.published, 1)
			helpers.assert_true(world.published[1]:find("(offset 0 -> 30, 5 entry(ies)) ===\nBEGIN TRANSACTION;\n"
				.. "INSERT typing 11\nINSERT app_switch 12\n", 1, true) ~= nil, world.published[1])
			helpers.assert_eq(world.published[1]:sub(-8), "COMMIT;\n")
			helpers.assert_eq({ world.order[1], world.order[2] }, { "commit", "ledger" }, "the ledger follows the commit")
			helpers.assert_eq(heard.count, 1)
		end)
	end)

	helpers.it("advances past rows that store nothing without opening a transaction", function()
		with_manager(function(manager, world)
			world.turns = { turn(8, "eof", { type = "typing", mute = true }) }
			manager.ingest_once()
			helpers.assert_eq({ world.offset, #world.db.sql, #world.published }, { 8, 0, 0 })
		end)
	end)

	helpers.it("announces imported devices even when this device has nothing new", function()
		for _, pending in ipairs({ {}, { turn(8, "eof", { type = "typing", mute = true }) } }) do
			with_manager(function(manager, world)
				local heard = listening(manager)
				world.turns, world.foreign = pending, { "other" }
				manager.ingest_once()
				helpers.assert_eq(heard.count, 1)
			end)
		end
	end)
end)

helpers.describe("ingest tick: refusals", function()
	for _, case in ipairs({
		{ "the transaction cannot begin", "BEGIN TRANSACTION;" }, { "an event is refused", "INSERT shortcut" },
		{ "the offset is refused", "today_log_offset" }, { "the date is refused", "today_log_date" },
		{ "the context is refused", "ngram_ctx_json" }, { "the outbox is refused", "local_data_sql_outbox'" },
		{ "the commit is refused", "COMMIT;" }, { "an aggregate stays pending", false, "aggregate_pending" },
		{ "the event counter is refused", false, "counter_refused" },
	}) do
		helpers.it("keeps the journal, the ids and the context when " .. case[1], function()
			with_manager(function(manager, world)
				local heard = listening(manager)
				world.ctx = { before = true }
				world.turns = { turn(30, "eof", { type = "shortcut" }, { type = "typing" }) }
				world.refuse = case[2] or nil
				if case[3] then world[case[3]] = true end
				manager.ingest_once()
				helpers.assert_eq({ world.offset, #world.published, heard.count }, { 0, 0, 0 })
				helpers.assert_eq(world.db.sql[#world.db.sql], "ROLLBACK;")
				helpers.assert_eq(world.ctx, { before = true })
				helpers.assert_eq(world.batch_resets, 1)
				world.refuse, world.aggregate_pending, world.counter_refused = nil, nil, nil
				world.turns = { turn(30, "eof", { type = "shortcut" }) }
				manager.ingest_once()
				helpers.assert_true(world.published[1]:find("INSERT shortcut 11", 1, true) ~= nil,
					"the retry reuses the ids")
			end)
		end)
	end

	helpers.it("keeps the journal and the ids when a row cannot be built", function()
		with_manager(function(manager, world)
			world.turns = { turn(30, "eof", { type = "shortcut" }, { type = "typing", poison = true }) }
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_eq({ world.offset, #world.db.sql }, { 0, 0 })
			world.turns = { turn(30, "eof", { type = "shortcut" }) }
			manager.ingest_once()
			helpers.assert_true(world.published[1]:find("INSERT shortcut 11", 1, true) ~= nil)
		end)
	end)

	helpers.it("stores nothing from a journal read that failed", function()
		with_manager(function(manager, world)
			world.turns = { turn(30, "failed", { type = "shortcut" }) }
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_eq({ world.offset, #world.db.sql }, { 0, 0 })
		end)
	end)

	helpers.it("reads no new row while an earlier batch is not in the ledger", function()
		with_manager(function(manager, world)
			local heard = listening(manager)
			world.rows.local_data_sql_outbox = { { value = "older batch" } }
			world.ledger_refused, world.foreign = true, { "other" }
			manager.ingest_once()
			helpers.assert_eq({ world.reads, heard.count }, { 0, 1 })
			world.ledger_refused, world.foreign = false, {}
			manager.ingest_once()
			helpers.assert_eq({ world.reads, world.published[1] }, { 1, "older batch" })
		end)
	end)

	helpers.it("commits but keeps the listeners quiet while the ledger refuses the batch", function()
		with_manager(function(manager, world)
			local heard = listening(manager)
			world.turns = { turn(30, "eof", { type = "shortcut" }) }
			world.ledger_refused = true
			manager.ingest_once()
			helpers.assert_eq({ world.offset, heard.count, #world.published }, { 30, 0, 0 })
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Day Rotation ========
-- ================================
-- ================================

helpers.describe("day rotation admission", function()
	helpers.it("rotates once every waiting row is committed", function()
		with_manager(function(manager, world)
			local batch = turn(30, "batch", { type = "shortcut" })
			world.turns = { batch, batch, turn(30, "eof") }
			helpers.assert_eq(manager.day_rollover(), true)
			helpers.assert_eq({ world.offset, world.rollovers, world.ctx_resets }, { 30, { "eof" }, 1 })
		end)
	end)

	for _, case in ipairs({
		{ "a read fails", function(world) world.turns = { turn(0, "failed") } end },
		{ "an empty read is not the end", function(world) world.turns = { turn(0, "batch") } end },
		{ "the ingest stops advancing", function(world)
			local batch = turn(30, "batch", { type = "shortcut" })
			world.turns, world.refuse = { batch, batch, turn(30, "eof") }, "COMMIT;"
		end },
		{ "the ledger refuses the last batch", function(world)
			world.rows.local_data_sql_outbox = { { value = "older" } }
			world.ledger_refused = true
		end },
	}) do
		helpers.it("keeps today.log when " .. case[1], function()
			with_manager(function(manager, world)
				case[2](world)
				helpers.assert_eq(manager.day_rollover(), false)
				helpers.assert_eq({ #world.rollovers, world.ctx_resets }, { 0, 0 })
			end)
		end)
	end

	helpers.it("drains at most twenty batches in one attempt", function()
		with_manager(function(manager, world)
			for index = 1, 50 do world.turns[index] = turn(math.ceil(index / 2), "batch", { type = "shortcut" }) end
			helpers.assert_eq(manager.day_rollover(), false)
			helpers.assert_eq({ world.offset, #world.rollovers }, { 20, 0 })
		end)
	end)

	helpers.it("resumes a refused rotation before reading anything else", function()
		with_manager(function(manager, world)
			world.rollover_accepts = false
			helpers.assert_eq(manager.day_rollover(), false)
			local reads = world.reads
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_eq({ world.reads, world.ctx_resets }, { reads, 0 })
			world.rollover_accepts = true
			helpers.assert_eq(manager.day_rollover(), true)
			helpers.assert_eq({ world.reads, world.ctx_resets, world.rollovers[#world.rollovers] },
				{ reads, 1, "resume" })
		end)
	end)
end)
