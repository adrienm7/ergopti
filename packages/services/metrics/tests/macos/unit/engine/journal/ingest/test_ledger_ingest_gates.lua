--- tests/unit/metrics/engine/journal/ingest/test_ledger_ingest_gates.lua

--- ==============================================================================
--- MODULE: Ingest Admission Gates Tests
--- DESCRIPTION:
--- What a tick does while a day rotation or a ledger replay is still owed, and
--- how often a failing import of another computer's ledger is reported.
---
--- FEATURES & RATIONALE:
--- 1. A tick that passes a gate counts rows twice; one that never retries a
---    rotation stops counting for the rest of the session.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")
local Recovery = require("tests.support.metrics.log_manager_recovery_world")

helpers.describe("ingest while a day rotation is owed", function()
	helpers.it("finishes the rotation, then counts the new rows", function()
		World.with(nil, function(manager, world)
			world.rollover_accepts = false
			helpers.assert_eq(manager.day_rollover(), false)
			world.rollover_accepts = true
			world.turns = { World.turn(30, "eof", { type = "shortcut" }) }
			manager.ingest_once()
			helpers.assert_eq({ #world.rollovers, world.offset }, { 2, 30 })
		end)
	end)
end)

--- A cache whose ledger replay failed at start, so no recovery is running.
local function after_failed_replay(body)
	World.with(function(world)
		Recovery.replaying(world, 0)
		world.steps = { function() return "failed", "torn batch" end }
	end, function(manager, world, state)
		helpers.assert_eq(manager.is_recovering(), false)
		body(manager, world, state)
	end)
end

helpers.describe("ingest while a ledger replay is owed", function()
	helpers.it("resumes the replay rather than reading new rows", function()
		after_failed_replay(function(manager, world)
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_eq(world.reads, 0)
			World.says(world, "success Replayed 0 durable local-ledger byte(s)")
		end)
	end)

	helpers.it("starts nothing when the resume point is gone", function()
		after_failed_replay(function(manager, world)
			world.rows.local_ledger_replay = nil
			helpers.assert_eq(manager.ingest_once(), false)
			helpers.assert_eq({ world.reads, #world.publications, manager.is_recovering() }, { 0, 0, false })
		end)
	end)

	helpers.it("answers false once the cache is closed", function()
		after_failed_replay(function(manager, world)
			world.closed = true
			local ok, answer = pcall(manager.ingest_once)
			helpers.assert_eq({ ok, answer }, { true, false })
		end)
	end)
end)

--- Ticks with a foreign import answering each entry of `turns` in order.
local function imports(turns, body)
	World.with(nil, function(manager, world)
		world.sync = function()
			local failure = table.remove(turns, 1)
			if failure == "ok" then return {} end
			if failure == "raise" then error("torn file", 0) end
			return nil, failure
		end
		for _ = 1, #turns do manager.ingest_once() end
		body(world)
	end)
end

helpers.describe("a failing import of another computer's ledger", function()
	helpers.it("is reported once while it stays the same", function()
		imports({ "locked", "locked", "locked" }, function(world)
			helpers.assert_eq(World.count(world, "error Foreign data.sql sync did not commit: locked."), 1)
		end)
	end)

	helpers.it("is reported again after a success", function()
		imports({ "locked", "ok", "locked" }, function(world)
			helpers.assert_eq(World.count(world, "error Foreign data.sql sync did not commit: locked."), 2)
		end)
	end)

	helpers.it("says when the import raised", function()
		imports({ "raise" }, function(world)
			World.says(world, "error Foreign data.sql sync raised: torn file")
		end)
	end)
end)
