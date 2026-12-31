--- tests/unit/metrics/engine/journal/test_log_manager_rebuild_ownership.lua

--- ==============================================================================
--- MODULE: Rebuild Ownership Tests
--- DESCRIPTION:
--- Whose typing context, order and certificate a rebuild of the statistics leaves
--- when several computers share one history folder.
---
--- FEATURES & RATIONALE:
--- 1. A context taken from the wrong side joins words nobody typed; a certificate
---    given before the last computer hides the rows that were never counted.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged
local TYPING = "SELECT ts, app, title, layout, events_json"
local CERTIFICATE = "WHERE key='aggregate_cache_revision'"

local function row(id)
	return { id = id, ts = "2026-03-04 10:00:00.000", events_json = "[]", utc_offset_min = 0 }
end

--- Rebuilds this computer's outdated cache.
local function rebuild(before, body)
	World.with(function(world)
		World.known_device(world)
		World.outdated(world)
		before(world)
	end, body)
end

helpers.describe("a rebuild of this computer's rows", function()
	helpers.it("saves the context its own walk ended with", function()
		rebuild(function(world)
			world.ctx = { word = "older" }
			world.stage_rows[TYPING] = { row(1) }
		end, function(_, world)
			helpers.assert_true(world.publications[1].sql:find(
				[[SET value='{"walked":true}' WHERE key='ngram_ctx_json';]], 1, true) ~= nil, world.publications[1].sql)
		end)
	end)


	for _, stored in ipairs({ { "a", "mine", "z" }, { "mine", "z" } }) do
		helpers.it("comes last, once, and alone certifies the cache, stored " .. table.concat(stored, " "), function()
			local rows, expected = {}, {}
			for index, id in ipairs(stored) do
				rows[index] = { device_id = id }
				if id ~= "mine" then expected[#expected + 1] = { "'" .. id .. "'", false } end
			end
			expected[#expected + 1] = { "'mine'", true }
			rebuild(function(world) world.rows["SELECT DISTINCT device_id"] = rows end, function(_, world)
				local published = {}
				for index, publication in ipairs(world.publications) do
					published[index] = { publication.device, publication.sql:find(CERTIFICATE, 1, true) ~= nil }
				end
				helpers.assert_eq(published, expected)
			end)
		end)
	end

	helpers.it("waits for the other computers' files to be imported", function()
		local before
		rebuild(function(world)
			world.sync = function() before = #world.publications return {} end
		end, function(_, world)
			helpers.assert_eq({ before, #world.publications }, { 0, 1 })
		end)
	end)

	helpers.it("names the clearing the database could not undo", function()
		rebuild(function(world)
			world.open = function() return { captured = {}, db = {
				exec = function(_, sql) return (sql == "COMMIT;" or sql == "ROLLBACK;") and 1 or 0 end,
				errmsg = function() return "disk I/O error" end,
				nrows = function() return function() end end,
			} } end
		end, function(_, world)
			helpers.assert_true(logged(world, "error Derived row cleanup rollback failed: disk I/O error.") ~= nil)
			helpers.assert_eq(#world.publications, 0)
		end)
	end)

	helpers.it("names a ledger whose size the system does not tell", function()
		rebuild(function(world)
			world.stage_rows["SELECT MAX(id) AS max_id FROM events_typing WHERE"] = { { max_id = 1 } }
			world.attributes = function(path)
				return path:find("data.sql", 1, true) and { mode = "file" } or { mode = "file", size = 1 }
			end
			world.read = function() return "" end
		end, function(_, world)
			helpers.assert_eq(logged(world, "Aggregate cache recovery failed at"),
				"error Aggregate cache recovery failed at typing rollover facts of the local partition 1 of 1: "
				.. "retained typing has no canonical ledger or complete local outbox; raw events remain durable for retry.")
		end)
	end)
end)

helpers.describe("a rebuild of another computer's rows during a tick", function()
	helpers.it("clears each table at once, since nothing can be typed between two batches", function()
		World.with(World.known_device, function(manager, world)
			world.stage_rows.left_over = setmetatable({}, { __index = function() error("cleared in batches") end })
			world.sync = function(on_applied)
				world.applied = on_applied("other")
				return {}
			end
			manager.ingest_once()
			helpers.assert_eq({ world.applied, #world.publications }, { true, 1 })
		end)
	end)
end)
