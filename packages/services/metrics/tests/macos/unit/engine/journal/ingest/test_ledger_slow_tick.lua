--- tests/unit/metrics/engine/journal/ingest/test_ledger_slow_tick.lua

--- ==============================================================================
--- MODULE: Slow Ingest Tick Report Tests
--- DESCRIPTION:
--- Which phase a slow tick's log line blames. The clock moves only inside the
--- port that stands for that phase, so each phase has its own known duration.
---
--- FEATURES & RATIONALE:
--- 1. A wrong phase name sends a field diagnosis to the wrong subsystem.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")

local MS = 1000000

--- Makes `port[name]` take the given milliseconds.
local function slow(world, port, name, milliseconds)
	local original = port[name]
	port[name] = function(...)
		world.clock = world.clock + milliseconds * MS
		return original(...)
	end
end

--- Gives each phase of one tick its own duration.
local function slow_phases(world)
	local loaded = package.loaded
	slow(world, loaded["metrics.engine.journal.sqlite_writer"], "get_db", 101)
	slow(world, loaded["metrics.engine.reader.export"], "sync_foreign_data_sql", 202)
	slow(world, loaded["metrics.engine.journal.rotation"], "read_new_entries", 404)
	slow(world, loaded["metrics.engine.journal.sqlite_writer"], "build_inserts", 505)
	slow(world, loaded["metrics.engine.aggregator.aggregator"], "flush", 606)
	local exec = world.db.exec
	function world.db:exec(sql)
		if sql == "COMMIT;" then world.clock = world.clock + 707 * MS end
		return exec(self, sql)
	end
end

local function slow_tick(before, body)
	World.with(nil, function(manager, world)
		world.turns = { World.turn(30, "eof", { type = "typing" }) }
		slow_phases(world)
		if before then before(world) end
		manager.ingest_once()
		body(World.logged(world, "warn Slow ingest tick") or "")
	end)
end

helpers.describe("the report of a slow ingest tick", function()
	helpers.it("charges the time to the phase that spent it", function()
		slow_tick(nil, function(line)
			for _, part in ipairs({ "drain=101", "foreign=202", "read=404", "build=505", "apply=606", "commit=707" }) do
				helpers.assert_true(line:find(part, 1, true) ~= nil, part .. " in " .. line)
			end
			helpers.assert_true(line:find("append=", 1, true) ~= nil, line)
		end)
	end)

	helpers.it("charges the older batch's publication to the outbox", function()
		slow_tick(function(world)
			slow(world, package.loaded["core.fs.adapters.ledger_append"], "flush", 303)
		end, function(line)
			-- The outbox phase also asks for the writer again, hence its 101.
			helpers.assert_true(line:find("outbox=404", 1, true) ~= nil, line)
		end)
	end)

	helpers.it("charges and details the publication of the new batch", function()
		slow_tick(function(world)
			local ledger = package.loaded["core.fs.adapters.ledger_append"]
			local flush = ledger.flush
			ledger.flush = function(path, batch, clear, origin, stage)
				if batch ~= "" then
					world.clock = world.clock + 808 * MS
					stage("lock")
				end
				return flush(path, batch, clear, origin, stage)
			end
		end, function(line)
			helpers.assert_true(line:find("append=1515", 1, true) ~= nil, line)
			helpers.assert_true(line:find("append: lock=808", 1, true) ~= nil, line)
		end)
	end)

	helpers.it("names the append phase when the ledger refuses the batch", function()
		slow_tick(function(world)
			local ledger = package.loaded["core.fs.adapters.ledger_append"]
			local flush = ledger.flush
			ledger.flush = function(path, batch, ...)
				if batch == "" then return flush(path, batch, ...) end
				world.clock = world.clock + 909 * MS
				return false
			end
		end, function(line)
			helpers.assert_true(line:find("append=909", 1, true) ~= nil, line)
		end)
	end)
end)
