--- tests/unit/metrics/engine/journal/ingest/test_ledger_day_rollover.lua

--- ==============================================================================
--- MODULE: Day Rotation Drain Tests
--- DESCRIPTION:
--- When midnight may retire today.log, and what the log says when it may not.
---
--- FEATURES & RATIONALE:
--- 1. A rotation over unread rows erases the keys typed last that day.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")
local Recovery = require("tests.support.metrics.log_manager_recovery_world")

local function batch(offset)
	return World.turn(offset, "batch", { type = "shortcut" })
end

--- Runs one midnight and asks what it answered.
local function midnight(before, body)
	World.with(nil, function(manager, world)
		before(world)
		local answer, reason = manager.day_rollover()
		body(world, answer, reason)
	end)
end

helpers.describe("a midnight that keeps today.log", function()
	helpers.it("warns when the journal stops short of its end", function()
		midnight(function(world) world.turns = { World.turn(0, "batch") } end, function(world, answer)
			World.says(world, "warn day_rollover: tail read did not commit EOF")
			World.says(world, "warn day_rollover: today.log not fully drained")
			helpers.assert_eq({ answer, #world.rollovers }, { false, 0 })
		end)
	end)

	helpers.it("stops at the first ingest that raises", function()
		midnight(function(world)
			world.turns = { batch(30), batch(30) }
			local ledger = package.loaded["core.fs.adapters.ledger_append"]
			local flush = ledger.flush
			ledger.flush = function(path, sql, ...)
				if sql == "" then return flush(path, sql, ...) end
				ledger.flush = flush
				error("disk detached", 0)
			end
		end, function(world, answer)
			helpers.assert_eq({ answer, #world.rollovers }, { false, 0 })
		end)
	end)

	helpers.it("gives up as soon as the offset stops moving after progress", function()
		midnight(function(world)
			world.turns = {}
			for index = 1, 12 do world.turns[index] = batch(30) end
		end, function(world, answer)
			World.says(world, "warn day_rollover: ingest stalled at offset 30")
			helpers.assert_eq({ answer, #world.turns }, { false, 8 })
		end)
	end)

	helpers.it("warns that the journal writer stays fenced", function()
		midnight(function(world) world.rollover_accepts = false end, function(world, answer)
			World.says(world, "warn day_rollover: durable rollover remains pending; journal writer fenced.")
			helpers.assert_eq(answer, false)
		end)
	end)

	helpers.it("waits while a replay is owed", function()
		World.with(function(world)
			Recovery.replaying(world, 0)
			world.steps = { function() return "failed", "torn batch" end }
		end, function(manager, world)
			local answer, reason = manager.day_rollover()
			helpers.assert_eq({ answer, reason, manager.ROLLOVER_WAITS_FOR_RECOVERY, world.reads },
				{ false, "recovering", "recovering", 0 })
		end)
	end)
end)
