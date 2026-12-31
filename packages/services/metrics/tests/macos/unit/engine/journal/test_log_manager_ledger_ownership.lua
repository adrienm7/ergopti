--- tests/unit/metrics/engine/journal/test_log_manager_ledger_ownership.lua

--- ==============================================================================
--- MODULE: Ledger Ownership Tests
--- DESCRIPTION:
--- Which folder a purge may write to while the metrics are off, and
--- which computer's rows the batch waiting for the history file covers.
---
--- FEATURES & RATIONALE:
--- 1. A purge that finds no folder, or another computer's, leaves the user's text
---    behind; a batch taken for another computer's hides rows its file does not hold.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged
local LEDGER = "/virtual/metrics/by_device/mine/data.sql"
local METRICS, CACHE = "/virtual/metrics", "/virtual/cache"





-- ==============================
-- ==============================
-- ======= 1/ Own Folders =======
-- ==============================
-- ==============================

helpers.describe("the folders of this computer without a writer", function()
	helpers.it("are its own once the writer is closed, and nobody's while it is open", function()
		World.with(World.known_device, function(manager)
			helpers.assert_nil(manager.local_paths(METRICS, CACHE))
			helpers.assert_eq(manager.stop(), true)
			local paths = manager.local_paths(METRICS, CACHE)
			helpers.assert_eq({ paths.metrics_dir, paths.by_device_dir, paths.device_json_path, paths.data_sql_path,
				paths.today_log_path, paths.cache_dir, paths.sqlite_path }, {
				"/virtual/metrics/", "/virtual/metrics/by_device/mine/", "/virtual/metrics/by_device/mine/device.json",
				LEDGER, "/virtual/metrics/by_device/mine/today.log", "/virtual/cache/mine/", "/virtual/cache/mine/db.sqlite",
			})
		end)
	end)

	helpers.it("are not invented for a computer without an identity", function()
		World.with(World.known_device, function(manager, world)
			manager.stop()
			world.devices = {}
			helpers.assert_nil(manager.local_paths(METRICS, CACHE))
			world.devices, world.files["/virtual/metrics/by_device/mine/device.json"] = { "mine" }, "{"
			helpers.assert_nil(manager.local_paths(METRICS, CACHE))
			helpers.assert_eq(#world.created, 0)
		end)
	end)

	helpers.it("are not rewritten while a purge rewrites them", function()
		World.with(World.known_device, function(manager, world)
			local ledger = manager.ledger_for_rewrite()
			helpers.assert_eq({ ledger.path, ledger.is_idle() }, { LEDGER, true })
			world.history_rewrite = "running"
			helpers.assert_eq(ledger.is_idle(), false)
			world.history_rewrite = nil
			manager.stop()
			helpers.assert_eq(ledger.is_idle(), false, "nobody can tell without an open cache")
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Another Computer ========
-- ====================================
-- ====================================

local TYPING = "SELECT ts, app, title, layout, events_json"

--- Ingests once with another computer's rows waiting to be rebuilt.
local function foreign(before, body)
	World.with(World.known_device, function(manager, world)
		world.sync = function(on_applied)
			world.applied = on_applied("other")
			return {}
		end
		before(world)
		manager.ingest_once()
		body(world)
	end)
end

helpers.describe("another computer's rows", function()
	helpers.it("are never covered by this computer's waiting batch", function()
		foreign(function(world)
			world.attributes = function(path)
				if path:find("/other/", 1, true) then return nil end
				return { mode = "file", size = 1 }
			end
			world.stage_rows = {
				["SELECT MAX(id) AS max_id FROM events_typing WHERE"] = { { max_id = 1 } },
				["SELECT id FROM events_typing WHERE"] = { { id = 1 } },
				local_data_sql_outbox = { { value = "BEGIN TRANSACTION;\nINSERT OR IGNORE INTO events_typing "
					.. "(device_id, id, app) VALUES ('other', 1, 'x');\nCOMMIT;\n" } },
			}
		end, function(world)
			helpers.assert_eq({ world.applied, #world.publications }, { false, 0 })
			helpers.assert_true(logged(world, "retained typing has no canonical ledger") ~= nil)
		end)
	end)

	helpers.it("are counted to the last one within a tick, however many they are", function()
		foreign(function(world)
			local rows = {}
			for id = 1, 130 do
				rows[id] = { id = id, ts = "2026-03-04 10:00:00.000", events_json = "[]", utc_offset_min = 0 }
			end
			world.stage_rows = { [TYPING] = rows }
		end, function(world)
			helpers.assert_eq({ world.applied, #world.entries, #world.publications }, { true, 130, 1 })
		end)
	end)
end)
