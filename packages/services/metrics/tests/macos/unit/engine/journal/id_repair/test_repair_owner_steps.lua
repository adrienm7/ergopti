--- tests/unit/metrics/engine/journal/id_repair/test_repair_owner_steps.lua

--- ==============================================================================
--- MODULE: The Repair Of The History File, Step By Step
--- DESCRIPTION:
--- The history file is replaced once, by a copy that was read back. Before that the
--- next row's number must be above every number of the copy, or a row typed after a
--- stop hides an older one; and the next start must count from the new file.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.metrics.id_repair_ports")

local LEDGER, KEPT, STAGE = Ports.LEDGER, Ports.LEDGER .. ".before-repair", Ports.LEDGER .. ".ids"
local CHECKED, BUILT_FROM = "ledger_ids_checked", "ledger_before_id_repair"
local PUBLISH = { publish = { 10, 9, 7 } }

helpers.describe("a history file with one number per row", function()
	helpers.it("is read once, then recorded for the next starts", function()
		Ports.with(function(repair, world)
			world.steps = { { "more" }, { "healthy" } }
			helpers.assert_eq({ world.advance(), repair.is_running() }, { "running", true })
			world.fire()
			helpers.assert_eq({ repair.is_running(), world.db.meta[CHECKED], #world.logs }, { false, "1:1", 0 })
			helpers.assert_eq({ world.advance(), world.passes }, { "done", 1 })
			repair.sweep(LEDGER)
			helpers.assert_eq({ world.advance(), world.passes }, { "done", 1 }, "after another start")
		end)
	end)

	helpers.it("is read again when another file took its place", function()
		Ports.with(function(repair, world)
			world.db.meta[CHECKED] = "1:0"
			world.steps = { { "healthy" }, { "healthy" } }
			helpers.assert_eq({ world.advance(), world.passes }, { "done", 1 })
			world.files[LEDGER] = "1:3"
			helpers.assert_eq({ world.advance(), world.passes, repair.is_running() }, { "done", 2, false })
		end)
	end)

	helpers.it("lets the former file go, which a stop had left", function()
		Ports.with(function(_, world)
			world.files[KEPT], world.steps = "1:0", { { "healthy" } }
			world.advance()
			helpers.assert_eq(world.files, { [LEDGER] = "1:1" })
		end)
	end)

	helpers.it("needs nothing when there is none", function()
		Ports.with(function(repair, world)
			world.files[LEDGER] = nil
			helpers.assert_eq({ world.advance(), world.passes, repair.is_running() }, { "done", 0, false })
		end)
	end)
end)

helpers.describe("a history file that is written again", function()
	helpers.it("gives the pass what it needs of this device", function()
		Ports.with(function(_, world)
			world.advance()
			local pass = world.pass
			world.now_ns, world.busy = 3000000, true
			helpers.assert_eq({ pass.device_id, pass.now_ms(), pass.is_idle(), pass.cipher.decrypt("x"), pass.cipher.is_locked() },
				{ Ports.DEVICE, 3, false, "open x", false })
			world.vault = "locked"
			helpers.assert_eq(pass.cipher.is_locked(), true)
			helpers.assert_eq({ pass.files.read(0, 1), pass.files.read_stage(0, 1), world.stage }, { "ledger", "stage", STAGE })
			helpers.assert_eq(pass.budget_ms, require("metrics.engine.privacy.vault_data").migration.slice_budget_ms)
		end)
	end)

	helpers.it("has the number, the cache and the former file ready before the replacement", function()
		Ports.with(function(_, world)
			world.steps, world.published = { PUBLISH }, { { "wait" } }
			world.advance()
			helpers.assert_eq({ world.next_id, world.db.meta.next_event_id, world.db.meta[BUILT_FROM] }, { 8, "8", "1:1" })
			helpers.assert_eq(world.db.meta.ledger_vault_rewrite, "", "the vault pass cannot resume in another file")
			helpers.assert_eq({ world.files[LEDGER], world.files[KEPT] }, { "1:1", "1:1" })
			helpers.assert_eq({ world.count("keep " .. KEPT), world.count("publish 10 9") }, { 1, 1 })
		end)
	end)

	helpers.it("never lowers the next number", function()
		Ports.with(function(_, world)
			world.next_id, world.steps, world.published = 50, { PUBLISH }, { { "wait" } }
			world.advance()
			helpers.assert_eq(world.db.meta.next_event_id, "50")
		end)
	end)

	helpers.it("is read back from the disk before the former file goes", function()
		Ports.with(function(repair, world)
			world.is_damaged, world.steps = true, { { "more" }, PUBLISH, { "more" }, { "healthy" } }
			world.advance()
			helpers.assert_eq(world.logs, { "start keystats.id_repair: Repairing the history file: its row numbers restarted…" })
			helpers.assert_eq(world.advance(), "running")
			helpers.assert_eq({ world.files[LEDGER], world.files[KEPT], world.passes, repair.is_running() }, { "1:2", "1:1", 2, true })
			helpers.assert_eq(world.count("forget rewrite"), 1)
			world.is_damaged = false
			world.advance()
			helpers.assert_eq(world.files[KEPT], "1:1", "not before its end")
			world.advance()
			helpers.assert_eq({ world.files, world.db.meta[CHECKED] }, { { [LEDGER] = "1:2" }, "1:2" })
			helpers.assert_eq({ table.unpack(world.logs, 2) }, {
				"success keystats.id_repair: The history file has one number per row again: 4 row(s) renumbered, 2 row(s) counted twice removed.",
				"info keystats.id_repair: The next start counts the statistics again from it." })
		end)
	end)

	helpers.it("needs no vault pass to be loaded", function()
		Ports.with(function(_, world)
			package.loaded["metrics.engine.privacy.text_migration"] = nil
			world.steps = { PUBLISH }
			helpers.assert_eq({ world.advance(), world.files[LEDGER] }, { "running", "1:2" })
		end)
	end)

	helpers.it("ends there when the new file is gone at once", function()
		Ports.with(function(repair, world)
			world.steps = { PUBLISH }
			world.after_publish = function() world.files[LEDGER] = nil end
			helpers.assert_eq({ world.advance(), repair.is_running(), world.passes }, { "running", false, 1 })
		end)
	end)
end)

helpers.describe("the statistics counted before a repair", function()
	helpers.it("are counted again at the next start, also when a later file is given the number of the former one", function()
		Ports.with(function(repair, world)
			world.steps = { PUBLISH, { "healthy" } }
			world.advance()
			world.advance()
			world.files[LEDGER] = "1:1"
			local former = world.db
			helpers.assert_eq({ repair.renewed_cache(former, Ports.PATHS) ~= former, world.count("open") }, { true, 1 })
		end)
	end)

	helpers.it("are said to stay unmarked when the cache refuses it", function()
		Ports.with(function(_, world)
			world.steps = { PUBLISH }
			world.after_publish = function() world.refuse_sql = "ledger_before_id_repair" end
			helpers.assert_eq({ world.advance(), world.db.meta[BUILT_FROM] }, { "running", "1:1" })
			helpers.assert_eq(world.logs[1],
				"warn keystats.id_repair: The statistics could not be marked as older than the history file.")
		end)
	end)


end)

helpers.describe("the slices of the repair", function()
	helpers.it("follow each other by timers, further apart while the file is busy", function()
		Ports.with(function(_, world)
			world.steps = { { "more" }, { "wait" }, { "more" } }
			world.advance()
			world.fire()
			world.fire()
			helpers.assert_eq({ world.timers[1].delay, world.timers[2].delay, world.timers[3].delay }, { 0.05, 1, 0.05 })
		end)
	end)

	helpers.it("have one timer at a time, also when an ingest runs one", function()
		Ports.with(function(_, world)
			for _ = 1, 3 do world.advance() end
			helpers.assert_eq(#world.timers, 1)
			world.fire()
			helpers.assert_eq(#world.timers, 2)
		end)
	end)

	helpers.it("go on at the next ingest when a timer is refused", function()
		Ports.with(function(repair, world)
			world.refuse_timer = true
			world.steps = { { "more" }, { "more" }, { "healthy" } }
			world.advance()
			helpers.assert_eq(world.timers[1].canceled, true)
			world.refuse_timer, world.no_timer = false, true
			world.advance()
			helpers.assert_eq({ world.advance(), repair.is_running(), world.passes }, { "done", false, 1 })
		end)
	end)

	helpers.it("start again from the first byte when another pass replaced the file", function()
		Ports.with(function(repair, world)
			world.advance()
			world.files[LEDGER] = "1:5"
			helpers.assert_eq({ world.advance(), repair.is_running(), world.files[STAGE] }, { "running", false })
			world.steps = { { "healthy" } }
			helpers.assert_eq({ world.advance(), world.passes, world.db.meta[CHECKED] }, { "done", 2, "1:5" })
		end)
	end)
end)

helpers.describe("a repair that is dropped", function()
	helpers.it("leaves the ledger alone, no timer, no stage and no second name", function()
		Ports.with(function(repair, world)
			world.steps, world.published = { PUBLISH }, { { "wait" } }
			world.advance()
			world.files[STAGE] = "9:9"
			repair.cancel()
			helpers.assert_eq({ world.files, world.timers[1].canceled, repair.is_running() }, { { [LEDGER] = "1:1" }, true, false })
			world.fire()
			helpers.assert_eq(#world.timers, 1, "a late timer does nothing")
			repair.cancel()
		end)
	end)

	helpers.it("is dropped without a timer too", function()
		Ports.with(function(repair, world)
			world.no_timer = true
			world.advance()
			repair.cancel()
			helpers.assert_eq(repair.is_running(), false)
		end)
	end)

	helpers.it("leaves nothing for the next start, which had no part in it", function()
		Ports.with(function(repair, world)
			world.files[STAGE], world.files[KEPT] = "9:9", "1:1"
			repair.sweep(LEDGER)
			helpers.assert_eq(world.files, { [LEDGER] = "1:1" })
			world.files[STAGE] = "9:9"
			world.advance()
			helpers.assert_eq(world.files, { [LEDGER] = "1:1" }, "a repair starts without the stage of another")
		end)
	end)

	helpers.it("is taken up by the next start, which removes what a kill left", function()
		Ports.with(function(repair, world)
			world.advance()
			world.files[STAGE], world.files[KEPT] = "9:9", "1:1"
			repair.sweep(LEDGER)
			helpers.assert_eq({ world.files, repair.is_running() }, { { [LEDGER] = "1:1" }, false })
			world.files[KEPT] = "1:0"
			repair.sweep(LEDGER)
			helpers.assert_eq(world.files[KEPT], "1:0", "a former file the new one was not compared with stays")
			world.advance()
			helpers.assert_eq(world.passes, 2)
		end)
	end)
end)
