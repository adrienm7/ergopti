--- tests/unit/metrics/engine/storage/ledger/test_device_import.lua

--- ==============================================================================
--- MODULE: Device Ledger Import and Purge Tests (Linux)
--- DESCRIPTION:
--- Ticks the reading of the other devices' ledgers over scripted collaborators:
--- its pace, what it waits for, what it rereads once a vault opened, the day's
--- copy, and the removal of saved copies after a purge.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolated = require("tests.support.metrics.mutation.isolated")
local World = require("tests.support.metrics.mutation.device_world")

local IDENTITY = { device_id = "linux-pump", name = "pump" }

--- A started device ledger whose first export is over.
local function caught_up(body, options)
	World.with(options, function(Ledger, world, lines)
		Ledger.reset(world.store, world.on_purge)
		Ledger.start(IDENTITY, "/metrics")
		Ledger.pump()
		body(Ledger, world, lines)
	end)
end

helpers.describe("device ledger: the other devices", function()
	helpers.it("reads them once this device is exported, then at the scan interval, at once while behind", function()
		caught_up(function(Ledger, world, lines)
			helpers.assert_eq(Isolated.count(lines, "info", "Foreign metrics import ready."), 1)
			helpers.assert_eq(world.imports, 0, "not during the export")
			world.import_status = "more"
			Ledger.pump()
			Ledger.pump()
			helpers.assert_eq(world.imports, 2)
			world.import_status = "idle"
			Ledger.pump()
			world.now = world.now + World.INTERVAL - 1
			Ledger.pump()
			helpers.assert_eq(world.imports, 3)
			world.now = world.now + 1
			Ledger.pump()
			helpers.assert_eq(world.imports, 4)
		end)
	end)

	helpers.it("reads them at once after a start, even right after an earlier scan", function()
		caught_up(function(Ledger, world)
			Ledger.pump()
			Ledger.reset(world.store, world.on_purge)
			Ledger.start(IDENTITY, "/metrics")
			Ledger.pump()
			Ledger.pump()
			helpers.assert_eq(world.imports, 2)
		end)
	end)

	helpers.it("waits while a sealed row waits for the key store", function()
		caught_up(function(Ledger, world)
			world.waiting = true
			Ledger.pump()
			helpers.assert_eq(world.imports, 0)
		end)
	end)

	helpers.it("reads again at once, once, after a vault opened, and waits for a reread it cannot do yet", function()
		caught_up(function(Ledger, world)
			Ledger.pump()
			Ledger.vault_opened()
			world.can_reread = false
			Ledger.pump()
			helpers.assert_eq(world.imports, 1)
			world.can_reread = true
			Ledger.pump()
			helpers.assert_eq(world.imports, 2)
			Ledger.pump()
			helpers.assert_eq(world.rereads, 2)
		end)
	end)
end)

helpers.describe("device ledger: how the other devices are read", function()
	helpers.it("hands the importer this device, the schema and the store", function()
		caught_up(function(_, world)
			local given = world.given
			helpers.assert_eq(given.local_device_id, "linux-pump")
			helpers.assert_eq(given.metrics_dir, "/metrics")
			helpers.assert_eq(given.schema, "schema text")
			helpers.assert_eq(given.store.query_rows, world.store.query_rows)
			helpers.assert_eq(given.store.exec_sql, world.store.exec_sql)
			helpers.assert_true(given.now_ts():match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d%.000$") ~= nil)
			local render = given.rebuild("other")
			helpers.assert_eq(render.device_id, "other")
			helpers.assert_eq(render.statement, world.store.derived_statement)
			helpers.assert_eq(render.schema, "schema text")
			helpers.assert_eq(given.media_rebuild("other"),
				require("metrics.engine.media.store").rebuild_sql("other", World.TAP_MS))
		end)
	end)

	for _, missing in ipairs({ { "no_schema", "schema.sql is unreadable" }, { "no_digest", "no streaming SHA-256" } }) do
		helpers.it("shows no other device and says why: " .. missing[2], function()
			caught_up(function(Ledger, world, lines)
				Ledger.pump()
				helpers.assert_eq(world.importers, 0)
				helpers.assert_eq(Isolated.count(lines, "error", missing[2]), 1)
			end, { [missing[1]] = true })
		end)
	end

	helpers.it("makes the day's copy only once the vault pass is settled", function()
		caught_up(function(Ledger, world)
			Ledger.pump()
			helpers.assert_eq(world.daily, 0)
			world.settled = true
			Ledger.pump()
			helpers.assert_eq(world.daily, 1)
		end)
	end)
end)

helpers.describe("device ledger: saved copies after a purge", function()
	helpers.it("removes them once per purge, again while one refuses to go", function()
		caught_up(function(Ledger, world)
			world.purges = 2
			world.purge_answer = false
			Ledger.pump()
			helpers.assert_eq(world.purged, 1)
			helpers.assert_eq(world.meta.purges_swept, nil)
			-- The next turn rewrites this device's own file, once
			Ledger.pump()
			helpers.assert_eq(world.rebuilds, 1)
			world.purge_answer = true
			world.now = world.now + World.INTERVAL
			Ledger.pump()
			helpers.assert_eq(world.purged, 2)
			helpers.assert_eq(world.meta.purges_swept, "2")
			helpers.assert_eq(world.executed[#world.executed], "PRAGMA wal_checkpoint(TRUNCATE);")
			world.now = world.now + World.INTERVAL
			Ledger.pump()
			helpers.assert_eq(world.purged, 2)
			helpers.assert_eq(world.rebuilds, 1, "one rewrite for those purges")
		end)
	end)

	for label, purges in pairs({ ["no purge"] = 0, ["an unreadable store"] = false }) do
		helpers.it("removes nothing with " .. label, function()
			caught_up(function(Ledger, world)
				world.purges = purges or nil
				Ledger.pump()
				helpers.assert_eq(world.purged, 0)
				Ledger.purge_swept()
				helpers.assert_eq(world.meta.purges_swept, purges == 0 and "0" or nil)
			end)
		end)
	end

	helpers.it("records nothing while the write-ahead log cannot be truncated", function()
		caught_up(function(Ledger, world)
			world.refuse_exec = true
			Ledger.purge_swept(3)
			helpers.assert_eq(world.meta.purges_swept, nil)
			world.refuse_exec = false
			Ledger.purge_swept(3)
			helpers.assert_eq(world.meta.purges_swept, "3")
		end)
	end)

	helpers.it("asks the store nothing when no copies are kept", function()
		World.with(nil, function(Ledger, world)
			world.purges = 2
			Ledger.reset(world.store)
			Ledger.start(IDENTITY, "/metrics")
			Ledger.pump()
			Ledger.pump()
			helpers.assert_eq(world.queries, 0)
		end)
	end)
end)
