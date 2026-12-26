--- tests/unit/metrics/engine/storage/ledger/test_device_pump.lua

--- ==============================================================================
--- MODULE: Device Ledger Pump Tests (Linux)
--- DESCRIPTION:
--- Ticks the owner of this device's data.sql over scripted exporter, importer,
--- migration and store: when rows are exported, when a refusal is reported and
--- tried again, when the file is regenerated, when the other devices' ledgers
--- are read and when saved copies of purged statistics are removed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local World = require("tests.support.metrics.mutation.device_world")

local IDENTITY = { device_id = "linux-pump", name = "pump" }

--- A started device ledger whose first export is over.
local function started(body, options)
	World.with(options, function(Ledger, world, lines)
		Ledger.reset(world.store, world.on_purge)
		Ledger.start(IDENTITY, "/metrics")
		body(Ledger, world, lines)
	end)
end

helpers.describe("device ledger: exporting", function()
	helpers.it("rewrites nothing for rows an earlier run converted", function()
		started(function(Ledger, world)
			world.converted = 4
			Ledger.pump()
			helpers.assert_eq(world.rebuilds, 0)
		end)
	end)

	for _, case in ipairs({ { "the metrics folder given", "/metrics", "/metrics" },
		{ "the configuration's metrics folder by default", nil, "/config/metrics" } }) do
		helpers.it("publishes into " .. case[1] .. ", stamped with the current time", function()
			World.with(nil, function(Ledger, world)
				Ledger.reset(world.store)
				Ledger.start(IDENTITY, case[2])
				helpers.assert_eq(world.exporter_given.metrics_dir, case[3])
				helpers.assert_eq(world.given.metrics_dir, case[3], "the other devices are read from the same folder")
				helpers.assert_eq(world.exporter_given.identity, IDENTITY)
				local stamp = world.exporter_given.now_ts()
				helpers.assert_true(stamp:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d%.000$") ~= nil, stamp)
				helpers.assert_eq(world.exporter_given.store.query_rows, world.store.query_rows)
				helpers.assert_eq(world.exporter_given.store.exec_sql, world.store.exec_sql)
				helpers.assert_eq(world.exporter_given.store.get_meta, world.store.get_meta)
			end)
		end)
	end

	helpers.it("exports after a start and after each request, and asks nothing otherwise", function()
		started(function(Ledger, world, lines)
			helpers.assert_eq(Isolated.count(lines, "info", "Metrics ledger ready: /metrics/data.sql. [metrics.engine.journal.device_ledger]"), 1)
			world.statuses = { "more", "idle" }
			Ledger.pump()
			Ledger.pump()
			helpers.assert_eq(world.steps, 2)
			helpers.assert_eq(world.written, 1, "the pass learns the file is up to date")
			Ledger.pump()
			helpers.assert_eq(world.steps, 2, "no query without committed rows")
			Ledger.request_export()
			Ledger.pump()
			helpers.assert_eq(world.steps, 3)
			helpers.assert_eq(world.written, 2)
			helpers.assert_eq(Ledger.status("linux-pump").available, true)
		end)
	end)
end)

helpers.describe("device ledger: when the file is written again", function()
	helpers.it("waits for a quiet keyboard and for the migration to end", function()
		started(function(Ledger, world)
			world.quiet = false
			Ledger.pump()
			world.quiet, world.migrating = true, true
			Ledger.pump()
			helpers.assert_eq(world.steps, 0)
		end)
	end)

	helpers.it("regenerates the file after a migration that rewrote rows, once", function()
		started(function(Ledger, world)
			Ledger.pump()
			world.migrating = true
			Ledger.pump()
			world.migrating, world.converted, world.quiet = false, 1, false
			Ledger.pump()
			helpers.assert_eq(world.rebuilds, 0, "keys are still arriving")
			world.quiet = true
			Ledger.pump()
			Ledger.pump()
			helpers.assert_eq(world.rebuilds, 1)
			helpers.assert_eq(world.steps, 2, "the regeneration is stepped")
		end)
	end)

	helpers.it("leaves the file alone after a migration that converted nothing", function()
		started(function(Ledger, world)
			Ledger.pump()
			world.migrating = true
			Ledger.pump()
			world.migrating, world.converted = false, 0
			Ledger.pump()
			world.converted = 3
			Ledger.pump()
			helpers.assert_eq(world.rebuilds, 0, "no migration ran since the last tick")
		end)
	end)

	helpers.it("regenerates when the vault pass asks for it", function()
		started(function(Ledger, world)
			Ledger.pump()
			world.take_rebuild, world.completed = true, true
			Ledger.pump()
			helpers.assert_eq(world.rebuilds, 1)
			helpers.assert_eq(world.seen_completed, true)
		end)
	end)

	helpers.it("has nothing to pump or report before a start", function()
		World.with(nil, function(Ledger, world)
			Ledger.reset(world.store, world.on_purge)
			world.settled = true
			Ledger.pump()
			helpers.assert_eq(world.daily, 0, "no day's copy of a ledger that does not exist")
			helpers.assert_eq(Ledger.status("d"), { available = false, device_id = "d" })
			helpers.assert_eq(world.resets, 1)
		end)
	end)
end)

helpers.describe("device ledger: a refused export", function()
	helpers.it("is reported once, and tried again only after the scan interval", function()
		started(function(Ledger, world, lines)
			world.statuses = { "failed" }
			world.reason = "disk full"
			Ledger.pump()
			world.now = world.now + 1
			Ledger.pump()
			helpers.assert_eq(Isolated.count(lines, "error", "export failed: disk full"), 1)
			helpers.assert_eq(world.retries, 0)
			helpers.assert_eq(Ledger.status("linux-pump").refusal, "disk full")
			world.now = world.now + World.INTERVAL - 2
			Ledger.pump()
			helpers.assert_eq(world.retries, 0)
			world.now = world.now + 1
			Ledger.pump()
			helpers.assert_eq(world.retries, 1)
			world.now = world.now + 1
			Ledger.pump()
			helpers.assert_eq(world.retries, 1, "the next try waits a whole interval again")
			world.statuses = { "idle" }
			Ledger.pump()
			helpers.assert_eq(Ledger.status("linux-pump").refusal, nil)
			world.now = world.now + 2 * World.INTERVAL
			Ledger.request_export()
			Ledger.pump()
			helpers.assert_eq(world.retries, 1, "an export that went through is not tried again")
		end)
	end)

	helpers.it("names a second, different refusal too", function()
		started(function(Ledger, world, lines)
			world.statuses, world.reason = { "failed" }, "first"
			Ledger.pump()
			world.reason = "second"
			Ledger.pump()
			helpers.assert_eq(Isolated.count(lines, "error", "second"), 1)
		end)
	end)

	helpers.it("that was still going on when the store is reopened is forgotten", function()
		started(function(Ledger, world)
			world.statuses, world.reason = { "failed" }, "disk full"
			Ledger.pump()
			Ledger.reset(world.store, world.on_purge)
			helpers.assert_eq(Ledger.status("d"), { available = false, device_id = "d" })
			Ledger.start(IDENTITY, "/metrics")
			world.now = world.now + 2 * World.INTERVAL
			Ledger.pump()
			helpers.assert_eq(world.retries, 0)
		end)
	end)

	helpers.it("at the start keeps the device out and says why", function()
		World.with({ prepare = { false, "data.sql is unreadable" } }, function(Ledger, world, lines)
			Ledger.reset(world.store, world.on_purge)
			Ledger.start(IDENTITY, "/metrics")
			Ledger.pump()
			helpers.assert_eq(world.steps, 0)
			helpers.assert_eq(Ledger.status("d"), { available = false, device_id = "d", refusal = "data.sql is unreadable" })
			helpers.assert_eq(Isolated.count(lines, "error", "data.sql is unreadable"), 1)
			helpers.assert_eq(world.importers, 0)
		end)
	end)
end)
