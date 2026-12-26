--- tests/unit/metrics/engine/journal/ingest/test_ledger_rebuild_steps.lua

--- ==============================================================================
--- MODULE: Rebuild Step Refusals Tests
--- DESCRIPTION:
--- What each way of breaking a rebuild says, and what happens to the private
--- copy it works on.
---
--- FEATURES & RATIONALE:
--- 1. The log line is the only evidence from a ledger on the user's Mac.
--- 2. A copy left behind holds the whole typing history.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.ledger_b_world")
local Recovery = require("tests.support.metrics.log_manager_recovery_world")

local FAILED = "error Aggregate cache recovery failed at "

--- Starts an outdated cache, so init rebuilds it.
local function rebuild(before, body)
	World.with(function(world)
		Recovery.known_device(world)
		Recovery.outdated(world)
		before(world)
	end, body)
end

local function port()
	return package.loaded["metrics.engine.reader.rebuild_snapshot"]
end

--- Ingests once with another computer's rows waiting to be rebuilt.
local function foreign(before, body)
	World.with(Recovery.known_device, function(manager, world)
		world.sync = function(on_applied)
			world.answered, world.applied = pcall(on_applied, "other")
			return {}
		end
		before(world)
		manager.ingest_once()
		body(world, manager)
	end)
end

helpers.describe("a rebuild that raises", function()
	helpers.it("names the partition whose walk raised", function()
		rebuild(function(world)
			world.open = function()
				return { captured = {}, db = { exec = function() error("database image is malformed", 0) end,
					nrows = function() return function() end end } }
			end
		end, function(_, world)
			World.says(world, FAILED .. "walk of the local partition 1 of 1 raised: database image is malformed")
			helpers.assert_eq(#world.publications, 0)
		end)
	end)

	helpers.it("names an error raised by the publication itself", function()
		rebuild(function(world)
			world.publish = function() error("no such table", 0) end
		end, function(manager, world)
			World.says(world, FAILED .. "reconstruction raised: no such table")
			helpers.assert_nil(World.logged(world, "success Rebuilt aggregate cache"))
			helpers.assert_eq(manager.is_recovering(), false)
		end)
	end)
end)

helpers.describe("the private copy of a rebuild", function()
	helpers.it("is not closed again once the rebuild closed it", function()
		local late = 0
		rebuild(function(world)
			world.open = function(register)
				register(function() late = late + 1; return false end)
				return { captured = {}, db = { exec = function() return 0 end,
					nrows = function() return function() end end } }
			end
		end, function(manager)
			helpers.assert_eq({ late, manager.is_recovering() }, { 0, false })
		end)
	end)

	helpers.it("is forgotten when the copy was refused", function()
		local late = 0
		rebuild(function(world)
			world.open = function(register)
				register(function() late = late + 1; return false end)
				return nil, "no space", false
			end
		end, function(manager, world)
			World.says(world, "error Cannot create aggregate reconstruction snapshot: no space.")
			World.says(world, FAILED .. "reconstruction snapshot: no space")
			helpers.assert_eq({ late, manager.is_recovering(), world.quarantines }, { 0, false, nil })
		end)
	end)

	helpers.it("is taken outside a recovery without a cleanup owner", function()
		foreign(function(world)
			port().open = function(_, _, _, _, _, _, register)
				register(function() return true end)
				return nil, "no space", false
			end
		end, function(world)
			helpers.assert_eq({ world.answered, world.applied }, { true, false })
			World.says(world, "warn Foreign partition rebuild failed at reconstruction snapshot: no space.")
		end)
	end)
end)

helpers.describe("a published rebuild", function()
	helpers.it("certifies the cache with every statement it needs", function()
		rebuild(function() end, function(_, world)
			local sql = world.publications[1].sql
			local rev = require("metrics.engine.queries").render("meta.rev_bump", "native")
			for _, fragment in ipairs({ "WHERE key='ngram_ctx_json';", "WHERE key='aggregate_cache_revision';",
				"DELETE FROM meta WHERE key='aggregate_recovery_progress';", rev }) do
				helpers.assert_true(sql:find(fragment, 1, true) ~= nil, fragment .. " in " .. sql)
			end
		end)
	end)

	helpers.it("publishes the next partition against the state the last one left", function()
		local seen = {}
		rebuild(function(world)
			world.rows["SELECT DISTINCT device_id"] = { { device_id = "other" } }
			port().publish = function(snapshot)
				seen[#seen + 1] = snapshot.captured.generation or "first"
				return true, { generation = "after " .. #seen }, false, {}
			end
		end, function()
			helpers.assert_eq(seen, { "first", "after 1" })
		end)
	end)

	for _, case in ipairs({
		{ "with its figures", { days = 3, longest_ns = 10 ^ 13 },
			"3 day(s) over 10000000 ms, longest transaction 10000000 ms." },
		{ "without figures", {}, "0 day(s) over 10000000 ms, longest transaction 0 ms." },
	}) do
		helpers.it("reports the publication " .. case[1], function()
			rebuild(function(world)
				world.publish = function()
					world.clock = world.clock + 10 ^ 13
					return true, {}, false, case[2]
				end
			end, function(_, world)
				World.says(world, "info Published the rebuilt aggregates of the local partition 1 of 1: " .. case[3])
			end)
		end)
	end
end)
