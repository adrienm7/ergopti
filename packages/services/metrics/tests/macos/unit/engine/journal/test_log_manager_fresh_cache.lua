--- tests/unit/metrics/engine/journal/test_log_manager_fresh_cache.lua

--- ==============================================================================
--- MODULE: Fresh Cache Tests
--- DESCRIPTION:
--- What a start requires of an empty statistics cache, and how a long read of the
--- history file into it is reported.
---
--- FEATURES & RATIONALE:
--- 1. An empty cache taken for a full one shows the user no history, and gives
---    their next keys the numbers of old ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged
local MB = 1024 * 1024
local PENDING = "VALUES('local_ledger_replay'"

--- Makes the cache file one that was just created.
local function fresh(world)
	World.known_device(world)
	world.attributes = function(path)
		if path:find("db.sqlite", 1, true) then return nil end
		return { mode = "file", size = 1 }
	end
end

local function written(world, fragment)
	return table.concat(world.start_sql, "\n"):find(fragment, 1, true) ~= nil
end

--- Keeps the statements of the start, which the fixture clears after it.
local function recording(world)
	world.start_sql = {}
	local exec = world.db.exec
	function world.db:exec(sql)
		world.start_sql[#world.start_sql + 1] = sql
		return exec(self, sql)
	end
end





-- ===========================
-- ===========================
-- ======= 1/ Promises =======
-- ===========================
-- ===========================

helpers.describe("a cache that holds no row yet", function()
	helpers.it("records that the history must be read before reading it", function()
		World.with(function(world)
			fresh(world)
			recording(world)
			world.steps = { function()
				world.recorded_first = written(world, PENDING)
				return "done", { offset = 0 }
			end }
		end, function(_, world)
			helpers.assert_eq({ world.initialised, world.recorded_first }, { true, true })
		end)
	end)

	helpers.it("removes the saved Studio read of the older one, and only then", function()
		for _, case in ipairs({ { fresh, 1 }, { World.known_device, 0 } }) do
			local retired = {}
			World.with(function(world)
				case[1](world)
				package.loaded["metrics.engine.studio_snapshot"].retire = function(path)
					retired[#retired + 1] = path
					return true
				end
			end, function(_, world)
				helpers.assert_eq(#retired, case[2])
				if case[2] == 1 then helpers.assert_eq(retired[1], "/virtual/cache/mine/db.sqlite") end
				helpers.assert_nil(logged(world, "Studio read"))
			end)
		end
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Progress =======
-- ===========================
-- ===========================

helpers.describe("the progress of a long read", function()
	for _, case in ipairs({ { 32 * MB, nil }, { 32 * MB + 1, 32 } }) do
		helpers.it("is reported each 32 MB from where it resumed: " .. case[1], function()
			World.with(function(world)
				world.rows.local_ledger_replay = { { value = '{"version":1,"offset":1}' } }
				world.attributes = function() return { mode = "file", size = 90 * MB } end
				world.steps = { function(options)
					options.state.offset = case[1]
					return "more"
				end }
			end, function(_, world)
				helpers.assert_eq(logged(world, "info Local ledger replay:"),
					case[2] and "info Local ledger replay: " .. case[2] .. " of 90 MB." or nil)
			end)
		end)
	end
end)
