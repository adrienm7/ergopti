--- tests/unit/metrics/engine/journal/test_log_manager_publication_edges.lua

--- ==============================================================================
--- MODULE: Rebuild Fence And Publication Edge Tests
--- DESCRIPTION:
--- What the fence before a rebuild does to the cache handle, what a published
--- partition says and certifies, and how a rebuild that raised is ended.
---
--- FEATURES & RATIONALE:
--- 1. A quarantined handle stops every later ingest, so only doubt may cause it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.log_manager_recovery_world")

local logged = World.logged

local function rebuild(before, body)
	World.with(function(world)
		World.known_device(world)
		World.outdated(world)
		if before then before(world) end
	end, body)
end

--- Makes the cache answer chosen statements with a refusal.
local function refusing(world, refused)
	local exec = world.db.exec
	function world.db:exec(sql)
		if refused[sql] then
			self.sql[#self.sql + 1] = sql
			return 1
		end
		return exec(self, sql)
	end
end





-- ============================
-- ============================
-- ======= 1/ The Fence =======
-- ============================
-- ============================

helpers.describe("the fence in front of a rebuild", function()
	helpers.it("leaves the handle alone when the fence never opened", function()
		rebuild(function(world) refusing(world, { ["BEGIN IMMEDIATE;"] = true, ["ROLLBACK;"] = true }) end,
			function(_, world)
				helpers.assert_true(logged(world, "failed at rebuild fence:") ~= nil)
				helpers.assert_nil(world.quarantines)
			end)
	end)

	helpers.it("leaves the handle alone when a refused fence was rolled back", function()
		rebuild(function(world) refusing(world, { ["COMMIT;"] = true }) end, function(_, world)
			helpers.assert_true(logged(world, "cannot commit rebuild fence") ~= nil)
			helpers.assert_nil(world.quarantines)
		end)
	end)

	helpers.it("compares the copy with the source as the fence left it", function()
		rebuild(function(world)
			local port = package.loaded["metrics.engine.reader.rebuild_snapshot"]
			local function seen()
				local writes = 0
				for _, sql in ipairs(world.db.sql) do
					if sql:find("^INSERT") then writes = writes + 1 end
				end
				return { writes = writes }
			end
			port.witness = seen
			port.same = function(a, b) return a.writes == b.writes end
			world.open = function() return { captured = seen(), db = {
				exec = function() return 0 end, errmsg = function() return "" end,
				nrows = function() return function() end end,
			} } end
		end, function(_, world)
			helpers.assert_nil(logged(world, "source changed"))
			helpers.assert_eq(#world.publications, 1)
		end)
	end)

	helpers.it("does not claim success when the stored devices cannot be listed", function()
		rebuild(function(world)
			local nrows = world.db.nrows
			function world.db:nrows(sql)
				if sql:find("SELECT DISTINCT device_id", 1, true) then error("database is locked") end
				return nrows(self, sql)
			end
		end, function(_, world)
			helpers.assert_true(logged(world, "failed at cannot enumerate raw devices:") ~= nil)
			helpers.assert_nil(logged(world, "success Rebuilt aggregate cache"))
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Publication =======
-- ==============================
-- ==============================

helpers.describe("a published rebuild", function()
	helpers.it("forgets the resume point of an earlier rebuild", function()
		rebuild(nil, function(_, world)
			helpers.assert_true(world.publications[1].sql:find(
				"DELETE FROM meta WHERE key='aggregate_recovery_progress';", 1, true) ~= nil)
		end)
	end)

	helpers.it("reports the days it published and its longest transaction", function()
		rebuild(function(world)
			world.publish = function() return true, {}, false, { days = 3, longest_ns = 2000000 } end
		end, function(_, world)
			helpers.assert_true(logged(world, ": 3 day(s) over 0 ms, longest transaction 2 ms.") ~= nil,
				tostring(logged(world, "Published the rebuilt")))
		end)
	end)

	helpers.it("ends a rebuild that raised once its private copy is cleaned", function()
		local cleaned = 0
		rebuild(function(world)
			world.open = function(register)
				register(function() cleaned = cleaned + 1; return true end)
				return { captured = {}, db = {
					exec = function() return 0 end, errmsg = function() return "" end,
					nrows = function() return function() end end,
				} }
			end
			package.loaded["metrics.engine.reader.rebuild_snapshot"].close = function() error("copy stuck") end
		end, function(manager, world)
			helpers.assert_true(logged(world, "error Aggregate cache recovery raised:") ~= nil)
			helpers.assert_eq({ cleaned, manager.is_recovering() }, { 1, false })
		end)
	end)
end)
